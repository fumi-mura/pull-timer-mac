import AppKit
import SwiftUI
import os

/// メニューバーの丸。
/// 押したまま引っ張るとタイマーを設定、クリックか右クリックでメニュー(キャンセル・タイマーを始める・設定・終了)。
/// VoiceOver やキーボードでは引っ張れないので、メニューから決まった長さで始められるようにする。
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: TimerStore
    private let drag: DragController
    private let tuning = Tuning.shared
    private let preferences = Preferences.shared
    private var tuningWindow: NSWindow?
    private lazy var settings = SettingsWindowController { [weak self] in self?.showTuningPanel() }
    /// 今メニューバーに出しているもの(nil なら待機中のまん丸)
    private var running: StatusIcon.Running?
    /// 終わる演出。始まった時刻、そのときのカプセルの幅と水位
    private var finish: (start: Date, width: CGFloat, level: CGFloat)?
    private var shownTimerCount = 0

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
            // マウスは上のビューが受け取るので、これは VoiceOver やキーボードで押したときだけ呼ばれる
            button.target = self
            button.action = #selector(buttonPressed)
            // 壁紙などでメニューバーの明暗が変わったら、水の色を描き直す
            appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
                DispatchQueue.main.async { self?.render() }
            }
        }
        drag.onSettled = { [weak self] in self?.showButton() }
        store.onFinish = { [weak self] _ in self?.startFinish() }
        store.onChange = { [weak self] in
            self?.refresh()
            self?.syncMenu()
        }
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
        guard let front = sorted.first else {
            let changed = running != nil
            running = nil
            statusItem.button?.setAccessibilityLabel("Pull Timer")
            statusItem.button?.setAccessibilityHelp(String(localized: "Drag down from the icon to start a timer."))
            statusItem.button?.toolTip = nil
            if changed || statusItem.button?.image == nil { render() }
            updateAnimation()
            return
        }
        let remaining = store.remaining(front)
        let ratio = front.duration > 0 ? CGFloat(remaining) / CGFloat(front.duration) : 0
        let next = StatusIcon.Running(
            text: MenuBarTime.text(remaining, style: preferences.secondsStyle),
            // 水位は 1/100 単位で十分(メニューバーの高さは 14pt ほど)
            level: (ratio * 100).rounded() / 100,
            layers: sorted.count
        )
        let changed = next != running
        running = next
        let names = sorted.map { "\($0.name) \(TimeFormat.duration(store.remaining($0)))" }
        // 読み上げは分単位で十分(毎秒変わると読み上げが追いつかない)
        let spoken = sorted.map { timer in
            String(localized: "\(timer.name), \(TimeFormat.spokenRemaining(store.remaining(timer))) remaining")
        }
        statusItem.button?.setAccessibilityLabel(spoken.joined(separator: ", "))
        statusItem.button?.setAccessibilityHelp(nil)
        statusItem.button?.toolTip = names.joined(separator: "\n")
        if changed && animationTimer == nil { render() }
        updateAnimation()
    }

    private var iconStyle: StatusIcon.Style {
        StatusIcon.Style(
            diameter: tuning.iconDiameter,
            fontSize: tuning.menuBarFontSize,
            dark: isDarkMenuBar,
            whiteRim: tuning.whiteRim,
            rimWidth: tuning.rimWidth,
            rimGap: tuning.rimGap
        )
    }

    /// 今の状態と水面の動きで、メニューバーの画像を作る。
    private func render() {
        guard let button = statusItem.button, !isIconHidden else { return }
        let style = iconStyle
        if let finish {
            button.image = StatusIcon.finishing(
                at: Date().timeIntervalSince(finish.start),
                width: finish.width,
                startLevel: finish.level,
                remaining: running,
                wave: currentWave(),
                style: style,
                pop: tuning.pop
            )
            return
        }
        guard let running else {
            button.image = StatusIcon.idle(style)
            return
        }
        button.image = StatusIcon.running(running, wave: currentWave(), style: style)
    }

    /// タイマーが終わったら、カプセルが丸くなって弾ける(ほかが残っていれば、しずくだけ散る)。
    private func startFinish() {
        guard !reduceMotion, !isIconHidden else { return }
        let width = statusItem.button?.image?.size.width ?? tuning.iconDiameter
        finish = (Date(), width, running?.level ?? 0)
        startSlosh(strength: 0.8)
        updateAnimation()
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

        if let start = finish?.start, now.timeIntervalSince(start) > StatusIcon.finishDuration { finish = nil }
        let lastSeconds = (frontRemaining ?? 99) <= 10
        let shouldAnimate = !reduceMotion && (finish != nil
            || (running != nil && (!sloshes.isEmpty || pourStart != nil || lastSeconds)))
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
            _ = preferences.secondsUnderHour
            _ = tuning.waterMotion
            _ = tuning.whiteRim
            _ = tuning.rimWidth
            _ = tuning.rimGap
            _ = preferences.colorPreset
            _ = preferences.swapColors
            _ = preferences.customTop
            _ = preferences.customBottom
            _ = tuning.surfaceShine
            _ = tuning.textShadow
            _ = tuning.textShadowBlur
            _ = preferences.userPresets
            _ = preferences.keepDisplayOn
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.store.refreshSleepPrevention()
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
        // 引っ張っている間は隠れていて見えなかったので、戻ったところで注いで揺らす
        if store.timers.count > timerCountAtDragStart, !reduceMotion {
            pourStart = Date()
            startSlosh(strength: 1)
        }
        render()
        Log.drag.debug("icon shown")
    }

    @objc func showSettings() {
        settings.show()
    }

    @objc private func buttonPressed() {
        showMenu()
    }

    @objc private func startPresetTimer(_ sender: NSMenuItem) {
        store.start(seconds: sender.tag)
    }

    /// メニューから始められる長さ(秒)
    private static let menuDurations = [60, 180, 300, 600, 900, 1500, 1800, 2700, 3600]

    private func showTuningPanel() {
        let window = tuningWindow ?? {
            let panel = TuningPanelView(tuning: .shared, preferences: .shared) { [weak self] seconds in
                self?.store.start(seconds: seconds)
            }
            let w = NSWindow(contentViewController: NSHostingController(rootView: panel))
            w.title = "Tuning"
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

    /// 開いているメニュー。キャンセルしても閉じないので、開いている間はタイマーの行を今の状態に合わせる
    private var openMenu: NSMenu?

    /// メニューを閉じたあとに名前を変えるタイマー
    private var pendingRename: UUID?

    private func showMenu() {
        NotificationScheduler.shared.refreshStatus()
        store.removeOldFinished()
        let menu = NSMenu()
        let rename: (UUID) -> Void = { [weak self, weak menu] id in
            // 名前の入力はメニューを閉じてから出す
            self?.pendingRename = id
            menu?.cancelTracking()
        }
        for timer in sortedTimers {
            let item = NSMenuItem()
            item.view = TimerMenuRow(timer: timer, kind: .running, onAction: { [weak self] id in
                // 押されたボタンの処理が終わってから行を消す(メニューを開いている間も回るモードで)
                RunLoop.main.perform(inModes: [.common]) { self?.store.cancel(id) }
            }, onRename: rename)
            menu.addItem(item)
        }
        // 終わったタイマーは新しい順に。もう一度始めたらメニューを閉じる
        for timer in store.finished.sorted(by: { $0.endDate > $1.endDate }) {
            let item = NSMenuItem()
            item.view = TimerMenuRow(timer: timer, kind: .finished, onAction: { [weak self, weak menu] id in
                RunLoop.main.perform(inModes: [.common]) {
                    self?.store.restart(id)
                    menu?.cancelTracking()
                }
            }, onRename: rename)
            menu.addItem(item)
        }
        let separator = NSMenuItem.separator()
        separator.isHidden = store.timers.isEmpty && store.finished.isEmpty
        menu.addItem(separator)
        let startItem = NSMenuItem(title: String(localized: "Start Timer"), action: nil, keyEquivalent: "")
        let startMenu = NSMenu()
        for seconds in Self.menuDurations {
            let item = NSMenuItem(title: TimeFormat.spoken(seconds), action: #selector(startPresetTimer(_:)), keyEquivalent: "")
            item.tag = seconds
            item.target = self
            startMenu.addItem(item)
        }
        startItem.submenu = startMenu
        menu.addItem(startItem)
        if !NotificationScheduler.shared.isAuthorized {
            let notifyItem = NSMenuItem(title: String(localized: "Allow Notifications"), action: #selector(openNotificationSettings), keyEquivalent: "")
            notifyItem.target = self
            menu.addItem(notifyItem)
        }
        let settingsItem = NSMenuItem(title: String(localized: "Settings"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let quit = NSMenuItem(title: String(localized: "Quit Pull Timer"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        openMenu = menu
        syncMenu()
        // アイコンの真下に、アイコンが中央に来るように出す。閉じるまでここで止まる
        if let button = statusItem.button, button.window != nil {
            button.highlight(true)
            let rectInWindow = button.convert(button.bounds, to: nil)
            // ボタンの下端からメニューバーの下端まで下げる(ボタンの座標は上が 0)
            let barBottom = button.isFlipped
                ? button.bounds.maxY + rectInWindow.minY
                : button.bounds.minY - rectInWindow.minY
            let location = NSPoint(
                x: button.bounds.midX - menu.size.width / 2,
                y: barBottom + (button.isFlipped ? 1 : -1)
            )
            menu.popUp(positioning: nil, at: location, in: button)
            button.highlight(false)
        }
        openMenu = nil
        if let id = pendingRename {
            pendingRename = nil
            showRenameAlert(for: id)
        }
    }

    /// タイマーの名前を変える小さなダイアログ。空にすると「タイマー1」などに戻る
    private func showRenameAlert(for id: UUID) {
        guard let timer = store.timers.first(where: { $0.id == id }) ?? store.finished.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename Timer")
        alert.addButton(withTitle: String(localized: "Rename"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = timer.customName ?? ""
        field.placeholderString = timer.defaultName
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            store.rename(id, to: field.stringValue)
        }
    }

    @objc private func openNotificationSettings() {
        NotificationScheduler.shared.openSettings()
    }

    /// キャンセルされた・終わったタイマーの行を消し、残り時間を更新する。
    private func syncMenu() {
        guard let menu = openMenu else { return }
        let ids = Set(store.timers.map(\.id))
        let finishedIDs = Set(store.finished.map(\.id))
        for item in menu.items {
            guard let row = item.view as? TimerMenuRow else { continue }
            if row.kind == .finished {
                if !finishedIDs.contains(row.timerID) { menu.removeItem(item) }
                continue
            }
            if ids.contains(row.timerID), let timer = store.timers.first(where: { $0.id == row.timerID }) {
                row.update(remaining: store.remaining(timer))
            } else {
                menu.removeItem(item)
            }
        }
        if !menu.items.contains(where: { $0.view is TimerMenuRow }) {
            menu.items.first(where: \.isSeparatorItem)?.isHidden = true
        }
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
                colors: Water.colors(dark: isDarkMenuBar),
                screen: anchor.screen
            )
            timerCountAtDragStart = store.timers.count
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
    // VoiceOver には下のボタンだけを見せる
    override func isAccessibilityElement() -> Bool { false }
    override func mouseDown(with event: NSEvent) { delegate?.catcherMouseDown(event) }
    override func mouseDragged(with event: NSEvent) { delegate?.catcherMouseDragged(event) }
    override func mouseUp(with event: NSEvent) { delegate?.catcherMouseUp(event) }
    override func rightMouseDown(with event: NSEvent) { delegate?.catcherRightMouseDown(event) }
}
