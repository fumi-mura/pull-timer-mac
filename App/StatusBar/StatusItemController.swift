import AppKit
import SwiftUI
import os

/// メニューバーの丸。
/// 押したまま引っ張るとタイマーを設定、クリックか右クリックでメニュー(キャンセル・調整パネル・終了)。
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: TimerStore
    private let drag: DragController
    private let tuning = Tuning.shared
    private var tuningWindow: NSWindow?
    /// 今メニューバーに出しているもの(nil なら待機中のまん丸)
    private var running: StatusIcon.Running?
    private var shownTimerCount = 0

    /// 水面の揺れ。始めたときに大きく揺れて収まり、残り 1 分では小さく揺れ続ける
    private var sloshStart: Date?
    private var animationTimer: Timer?
    private var appearanceObservation: NSKeyValueObservation?

    private var mouseDownLocation: NSPoint = .zero
    private var isDragging = false
    private var trackingTimer: Timer?
    private var loggedFirstTick = false
    private var isIconHidden = false

    init(store: TimerStore) {
        self.store = store
        self.drag = DragController(store: store)
        super.init()
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.title = ""
            let catcher = MouseCatcherView(frame: button.bounds)
            catcher.autoresizingMask = [.width, .height]
            catcher.delegate = self
            button.addSubview(catcher)
            // 壁紙などでメニューバーの明暗が変わったら、水の色を描き直す
            appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
                DispatchQueue.main.async { self?.render() }
            }
        }
        drag.onSettled = { [weak self] in self?.showButton() }
        store.onChange = { [weak self] in self?.refresh() }
        refresh()
        observeTuning()
    }

    private var isDarkMenuBar: Bool {
        statusItem.button?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private var reduceMotion: Bool {
        !tuning.waterMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// タイマーの状態から表示を決める。見た目が変わるときだけ描き直す。
    private func refresh() {
        let sorted = store.timers.sorted { $0.endDate < $1.endDate }
        if sorted.count > shownTimerCount { startSlosh() }
        shownTimerCount = sorted.count

        guard let first = sorted.first else {
            let changed = running != nil
            running = nil
            statusItem.button?.setAccessibilityLabel("Pull Timer")
            statusItem.button?.toolTip = nil
            if changed || statusItem.button?.image == nil { render() }
            updateAnimation()
            return
        }
        let next = StatusIcon.Running(
            text: MenuBarTime.text(store.remaining(first), style: tuning.secondsStyle),
            levels: sorted.map { timer in
                guard timer.duration > 0 else { return 0 }
                // 水位は 1/100 単位で十分(メニューバーの高さは 14pt ほど)
                let ratio = CGFloat(store.remaining(timer)) / CGFloat(timer.duration)
                return (ratio * 100).rounded() / 100
            }
        )
        let changed = next != running
        running = next
        let names = sorted.map { "\($0.name) \(TimeFormat.duration(store.remaining($0)))" }
        statusItem.button?.setAccessibilityLabel(names.joined(separator: ", "))
        statusItem.button?.toolTip = names.joined(separator: "\n")
        if changed && animationTimer == nil { render() }
        updateAnimation()
    }

    /// 今の状態と水面の揺れで、メニューバーの画像を作る。
    private func render() {
        guard let button = statusItem.button, !isIconHidden else { return }
        let diameter = tuning.iconDiameter
        guard let running else {
            button.image = StatusIcon.idle(diameter: diameter, dark: isDarkMenuBar)
            return
        }
        button.image = StatusIcon.running(
            running,
            style: tuning.multiStyle,
            wave: currentWave(),
            diameter: diameter,
            fontSize: tuning.menuBarFontSize,
            dark: isDarkMenuBar
        )
    }

    private func startSlosh() {
        guard !reduceMotion else { return }
        sloshStart = Date()
    }

    private func currentWave() -> StatusIcon.Wave {
        guard !reduceMotion else { return .still }
        let now = Date()
        var wave = StatusIcon.Wave.still
        if let sloshStart {
            let t = CGFloat(now.timeIntervalSince(sloshStart))
            wave.amplitude = 1.6 * exp(-t / 0.45)
            wave.phase = t * 9
        }
        if isLastMinute {
            let t = CGFloat(now.timeIntervalSinceReferenceDate)
            wave.amplitude = max(wave.amplitude, 0.55)
            wave.phase = t * 3.2
        }
        return wave
    }

    private var isLastMinute: Bool {
        guard let first = store.soonest else { return false }
        return store.remaining(first) <= 60
    }

    /// 揺れている間だけ、画像を 30 コマ/秒で描き直す。揺れていないときは何も動かさない。
    private func updateAnimation() {
        if let start = sloshStart, Date().timeIntervalSince(start) > 1.8 { sloshStart = nil }
        let shouldAnimate = running != nil && !reduceMotion && (sloshStart != nil || isLastMinute)
        if shouldAnimate, animationTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.render()
                self.updateAnimation()
            }
            RunLoop.main.add(timer, forMode: .common)
            animationTimer = timer
        } else if !shouldAnimate, let timer = animationTimer {
            timer.invalidate()
            animationTimer = nil
            render()
        }
    }

    /// 調整パネルで大きさや表示の仕方を変えたら、すぐに描き直す。
    private func observeTuning() {
        withObservationTracking {
            _ = tuning.iconDiameter
            _ = tuning.menuBarFontSize
            _ = tuning.secondsUnderHour
            _ = tuning.multiStyle
            _ = tuning.waterMotion
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = nil
                self.refresh()
                self.render()
                self.observeTuning()
            }
        }
    }

    /// アイコンの画面上の位置と、それがある画面。
    /// メニューバーのウインドウが screen を返さないことがあるので、そのときは位置から探す。
    private var anchor: (rect: NSRect, screen: NSScreen)? {
        guard let button = statusItem.button, let window = button.window else {
            Log.drag.error("anchor: no button window")
            return nil
        }
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let screen = window.screen
            ?? NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(center) }
            ?? NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(mouseDownLocation) }
            ?? NSScreen.main
        guard let screen else {
            Log.drag.error("anchor: no screen for \(rect.debugDescription, privacy: .public)")
            return nil
        }
        return (rect, screen)
    }

    /// 引っ張り始める丸の中心(画面座標)。待機中はまん丸の中心、動いている間はカプセルの左端の半円の中心。
    private func rootCenter(in rect: NSRect) -> NSPoint {
        let diameter = tuning.iconDiameter
        guard running != nil, let image = statusItem.button?.image else {
            return NSPoint(x: rect.midX, y: rect.midY)
        }
        return NSPoint(x: rect.midX - image.size.width / 2 + diameter / 2, y: rect.midY)
    }

    /// 押している間は本物のアイコンを隠す。macOS 27 では alphaValue を戻しても見えないままになることがあるので、
    /// 透明度は使わず、同じ大きさの空の画像に差し替える。
    private func hideButton() {
        guard let button = statusItem.button else { return }
        let size = button.image?.size ?? NSSize(width: tuning.iconDiameter, height: tuning.iconDiameter)
        button.image = NSImage(size: size)
        isIconHidden = true
        Log.drag.debug("icon hidden")
    }

    private func showButton() {
        guard isIconHidden else { return }
        isIconHidden = false
        refresh()
        render()
        Log.drag.debug("icon shown")
    }

    @objc private func showTuningPanel() {
        let window = tuningWindow ?? {
            let panel = TuningPanelView(tuning: .shared) { [weak self] seconds in
                self?.store.start(seconds: seconds)
            }
            let w = NSWindow(contentViewController: NSHostingController(rootView: panel))
            w.title = "調整"
            w.styleMask = [.titled, .closable]
            w.level = .floating
            w.isReleasedWhenClosed = false
            w.center()
            return w
        }()
        tuningWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func showMenu() {
        let menu = NSMenu()
        for timer in store.timers.sorted(by: { $0.endDate < $1.endDate }) {
            let title = "\(timer.name)  \(TimeFormat.duration(store.remaining(timer)))  をキャンセル"
            let item = NSMenuItem(title: title, action: #selector(cancelTimer(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = timer.id
            menu.addItem(item)
        }
        if !store.timers.isEmpty { menu.addItem(.separator()) }
        let tuningItem = NSMenuItem(title: "調整パネル…", action: #selector(showTuningPanel), keyEquivalent: "")
        tuningItem.target = self
        menu.addItem(tuningItem)
        let quit = NSMenuItem(title: "終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        // ステータス項目の標準の出し方(アイコンの真下に出る)
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func cancelTimer(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { store.cancel(id) }
    }
}

extension StatusItemController: MouseCatcherDelegate {
    func catcherMouseDown(_ event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showMenu()
            return
        }
        Log.drag.debug("mouseDown")
        mouseDownLocation = NSEvent.mouseLocation
        isDragging = false
        statusItem.button?.highlight(true)
        startTracking()
    }

    func catcherMouseDragged(_ event: NSEvent) {
        trackMouse()
    }

    /// macOS 27 ではボタンを押したままでも mouseDown の直後に mouseUp が届くので、
    /// これでは終わらせず、ボタンの実際の状態(startTracking の監視)で判断する。
    func catcherMouseUp(_ event: NSEvent) {
        Log.drag.debug("mouseUp event (pressed buttons: \(NSEvent.pressedMouseButtons, privacy: .public))")
    }

    func catcherRightMouseDown(_ event: NSEvent) {
        showMenu()
    }

    /// ドラッグのイベントがメニューバーのウインドウに届かない環境があるため、
    /// 押している間はマウスの位置とボタンの状態を毎フレーム読みに行く。
    private func startTracking() {
        trackingTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            if NSEvent.pressedMouseButtons & 1 == 0 {
                self.finishTracking()
            } else {
                self.trackMouse()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        trackingTimer = timer
        loggedFirstTick = false
    }

    private func trackMouse() {
        guard trackingTimer != nil else { return }
        let location = NSEvent.mouseLocation
        if !loggedFirstTick {
            loggedFirstTick = true
            Log.drag.debug("tracking: first tick at \(location.debugDescription, privacy: .public), down at \(self.mouseDownLocation.debugDescription, privacy: .public), pressed buttons: \(NSEvent.pressedMouseButtons, privacy: .public)")
        }
        if !isDragging,
           hypot(location.x - mouseDownLocation.x, location.y - mouseDownLocation.y) > 4,
           let anchor {
            isDragging = true
            Log.drag.debug("begin drag at \(anchor.rect.debugDescription, privacy: .public) on \(anchor.screen.frame.debugDescription, privacy: .public)")
            drag.begin(
                root: rootCenter(in: anchor.rect),
                radius: tuning.iconDiameter / 2,
                colors: Water.colors(0, dark: isDarkMenuBar),
                screen: anchor.screen
            )
            // 待機中はまん丸そのものを引っ張るので、本物のアイコンは隠して描いた丸に任せる
            if running == nil { hideButton() }
        }
        if isDragging { drag.update(mouse: location) }
    }

    /// ボタンが離されたのを監視で見つけたときに一度だけ呼ばれる。
    private func finishTracking() {
        guard trackingTimer != nil else { return }
        trackMouse()
        trackingTimer?.invalidate()
        trackingTimer = nil
        statusItem.button?.highlight(false)
        if isDragging {
            isDragging = false
            Log.drag.debug("end drag")
            drag.end()
        } else {
            Log.drag.debug("click (moved less than 4pt)")
            showMenu()
        }
    }
}

protocol MouseCatcherDelegate: AnyObject {
    func catcherMouseDown(_ event: NSEvent)
    func catcherMouseDragged(_ event: NSEvent)
    func catcherMouseUp(_ event: NSEvent)
    func catcherRightMouseDown(_ event: NSEvent)
}

/// ステータスボタンの上に重ねる透明なビュー。マウスを直接受け取り、
/// ボタン標準のクリック処理(独自のイベントループ)に入らないようにする。
/// こうするとドラッグ中も通常のランループが回り、水玉のアニメーションが止まらない。
final class MouseCatcherView: NSView {
    weak var delegate: MouseCatcherDelegate?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { delegate?.catcherMouseDown(event) }
    override func mouseDragged(with event: NSEvent) { delegate?.catcherMouseDragged(event) }
    override func mouseUp(with event: NSEvent) { delegate?.catcherMouseUp(event) }
    override func rightMouseDown(with event: NSEvent) { delegate?.catcherRightMouseDown(event) }
}
