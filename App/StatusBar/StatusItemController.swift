import AppKit
import SwiftUI
import os

/// メニューバーの丸。
/// 押したまま引っ張るとタイマーを設定、クリックか右クリックでメニュー(キャンセル・調整パネル・終了)。
/// タイマーが複数あるとき、カーソルを当てた所のタイマーが手前に出る。
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: TimerStore
    private let drag: DragController
    private let tuning = Tuning.shared
    private var tuningWindow: NSWindow?
    /// 今メニューバーに出しているもの(nil なら待機中のまん丸)
    private var running: StatusIcon.Running?
    private var shownTimerCount = 0
    /// カーソルを当てているタイマー(終わるのが早い順の番号)
    private var hoverIndex: Int?

    /// 水面の揺れ。きっかけごとに強さと始まった時刻を持ち、時間とともに収まる
    private var sloshes: [(start: Date, strength: CGFloat)] = []
    /// 新しいタイマーの波が注がれ始めた時刻
    private var pourStart: Date?
    private var lastMinutePulse: Date?
    private var animationTimer: Timer?
    private var appearanceObservation: NSKeyValueObservation?

    private var mouseDownLocation: NSPoint = .zero
    private var isDragging = false
    private var trackingTimer: Timer?
    private var loggedFirstTick = false
    private var isIconHidden = false
    /// 引っ張り始めたときのタイマーの数。離したあとアイコンを戻すとき、増えていたら注いで揺らす
    private var timerCountAtDragStart = 0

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

    private var sortedTimers: [RunningTimer] {
        store.timers.sorted { $0.endDate < $1.endDate }
    }

    /// タイマーの状態から表示を決める。見た目が変わるときだけ描き直す。
    private func refresh() {
        let sorted = sortedTimers
        if sorted.count > shownTimerCount {
            startSlosh(strength: 1)
            if !reduceMotion { pourStart = Date() }
        }
        shownTimerCount = sorted.count
        if let index = hoverIndex, index >= sorted.count { hoverIndex = nil }

        let front = sorted.isEmpty ? nil : sorted[min(hoverIndex ?? 0, sorted.count - 1)]
        guard let front else {
            let changed = running != nil
            running = nil
            statusItem.button?.setAccessibilityLabel("Pull Timer")
            statusItem.button?.toolTip = nil
            if changed || statusItem.button?.image == nil { render() }
            updateAnimation()
            return
        }
        let remaining = store.remaining(front)
        let ratio = front.duration > 0 ? CGFloat(remaining) / CGFloat(front.duration) : 0
        let next = StatusIcon.Running(
            text: MenuBarTime.text(remaining, style: tuning.secondsStyle),
            // 水位は 1/100 単位で十分(メニューバーの高さは 14pt ほど)
            level: (ratio * 100).rounded() / 100,
            layers: sorted.count
        )
        let changed = next != running
        running = next
        let names = sorted.map { "\($0.name) \(TimeFormat.duration(store.remaining($0)))" }
        statusItem.button?.setAccessibilityLabel(names.joined(separator: ", "))
        statusItem.button?.toolTip = names.joined(separator: "\n")
        if changed && animationTimer == nil { render() }
        updateAnimation()
    }

    /// 今の状態と水面の動きで、メニューバーの画像を作る。
    private func render() {
        guard let button = statusItem.button, !isIconHidden else { return }
        let diameter = tuning.iconDiameter
        guard let running else {
            button.image = StatusIcon.idle(diameter: diameter, dark: isDarkMenuBar)
            return
        }
        button.image = StatusIcon.running(
            running,
            wave: currentWave(),
            diameter: diameter,
            fontSize: tuning.menuBarFontSize,
            dark: isDarkMenuBar
        )
    }

    private func startSlosh(strength: CGFloat) {
        guard !reduceMotion else { return }
        sloshes.append((Date(), strength))
        updateAnimation()
    }

    /// 揺れの大きさと速さ。傾きはシーソーのように左右に振れて、約 2 秒で収まる。
    private static let sloshDuration: TimeInterval = 2.6
    private static let pourDuration: TimeInterval = 1.0

    private func currentWave() -> StatusIcon.Wave {
        guard !reduceMotion else { return .still }
        let now = Date()
        let strength = tuning.waveStrength
        var wave = StatusIcon.Wave.still
        for slosh in sloshes {
            let t = CGFloat(now.timeIntervalSince(slosh.start))
            let decay = exp(-t / 0.9) * slosh.strength * strength
            wave.tilt += 3.2 * decay * cos(t * 5.5)
            wave.amplitude += 1.4 * decay
        }
        wave.phase = CGFloat(now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)) * 7
        // 残り 10 秒は揺れ続ける
        if let seconds = frontRemaining, seconds <= 10 {
            wave.amplitude = max(wave.amplitude, 1.0 * strength)
        }
        if let pourStart {
            // 下から注がれて、少し行き過ぎてから落ち着く
            let t = CGFloat(now.timeIntervalSince(pourStart))
            wave.pour = max(0, 1 - exp(-t / 0.16) * cos(t * 7))
        }
        return wave
    }

    private var frontRemaining: Int? {
        store.soonest.map { store.remaining($0) }
    }

    /// 動いている間だけ、画像を 30 コマ/秒で描き直す。動きがないときは何もしない。
    private func updateAnimation() {
        let now = Date()
        sloshes.removeAll { now.timeIntervalSince($0.start) > Self.sloshDuration }
        if let start = pourStart, now.timeIntervalSince(start) > Self.pourDuration { pourStart = nil }

        // 残り 1 分は 10 秒ごとに大きく一揺れ
        if let seconds = frontRemaining, seconds <= 60, !reduceMotion {
            if lastMinutePulse.map({ now.timeIntervalSince($0) >= 10 }) ?? true {
                lastMinutePulse = now
                sloshes.append((now, 0.8))
            }
        } else {
            lastMinutePulse = nil
        }

        let lastSeconds = (frontRemaining ?? 99) <= 10
        let shouldAnimate = running != nil && !reduceMotion
            && (!sloshes.isEmpty || pourStart != nil || lastSeconds)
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

    /// カーソルの横位置から、手前に出すタイマーを決める。カプセルをタイマーの数で等分する。
    fileprivate func hover(at fraction: CGFloat?) {
        guard !isDragging, trackingTimer == nil else { return }
        let count = store.timers.count
        let index: Int? = fraction.flatMap { f in
            count > 1 ? min(max(Int(f * CGFloat(count)), 0), count - 1) : nil
        }
        if fraction != nil, hoverIndex == nil, running != nil {
            // 触れると軽く揺れる
            startSlosh(strength: 0.45)
        }
        guard index != hoverIndex else { return }
        if hoverIndex != nil, index != nil { startSlosh(strength: 0.3) }
        hoverIndex = index
        refresh()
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
        // 引っ張っている間は隠れていて見えなかったので、戻ったところで注いで揺らす
        if store.timers.count > timerCountAtDragStart, !reduceMotion {
            pourStart = Date()
            startSlosh(strength: 1)
        }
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

    func catcherHover(fraction: CGFloat?) {
        hover(at: fraction)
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
            timerCountAtDragStart = store.timers.count
            hoverIndex = nil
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
    /// カーソルの横位置(0〜1)。外れたら nil
    func catcherHover(fraction: CGFloat?)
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

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { reportHover(event) }
    override func mouseMoved(with event: NSEvent) { reportHover(event) }
    override func mouseExited(with event: NSEvent) { delegate?.catcherHover(fraction: nil) }

    private func reportHover(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.width > 0 else { return }
        delegate?.catcherHover(fraction: point.x / bounds.width)
    }
}
