import AppKit
import SwiftUI
import os

/// メニューバーの丸。
/// 押したまま引っ張るとタイマーを設定、クリックか右クリックでメニュー(MenuPanel: タイマーの一覧・タイマーを始める・設定・終了)。
/// VoiceOver やキーボードでは引っ張れないので、メニューから決まった長さで始められるようにする。
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: TimerStore
    private let drag: DragController
    private let tuning = Tuning.shared
    private let preferences = Preferences.shared
    private var tuningWindow: NSWindow?
    private lazy var settings = SettingsWindowController(
        openTuningPanel: { [weak self] in self?.showTuningPanel() },
        showOnboarding: { [weak self] in self?.replayOnboarding() },
        openPaywall: { [weak self] change in self?.paywall.show(applying: change) }
    )
    /// Pull Timer Pro のペイウォール(開いている間は Pro をお試しで使える)
    private lazy var paywall = PaywallController(preferences: preferences) { [weak self] in
        self?.panelPlacement
    }
    /// 今メニューバーに出しているもの(nil なら待機中のまん丸)
    private var running: StatusIcon.Running?
    /// 終わる演出。始まった時刻、そのときのカプセルの幅と水位
    private var finish: (start: Date, width: CGFloat, level: CGFloat, isBreak: Bool)?
    private var shownTimerCount = 0
    /// 水の揺れ・注ぐ・色の切り替え
    private let water = WaterMotion()
    private var animationTimer: Timer?
    private var appearanceObservation: NSKeyValueObservation?

    private var mouseDownLocation: NSPoint = .zero
    private var isDragging = false
    private var trackingTimer: Timer?
    private var loggedFirstTick = false
    private var isIconHidden = false
    /// 引っ張り始めたときのタイマーの数。離したあとアイコンを戻すとき、増えていたら注いで揺らす
    private var timerCountAtDragStart = 0

    /// 動物スキンの動物(水のスキンなら nil)と、メニューバーで走る動きの進み具合
    /// 今のスキンの描き方。スキンを変えたら作り直す
    private var painter: SkinPainter {
        let skin = preferences.activeSkin
        if let cached = cachedPainter, cached.skin == skin { return cached.painter }
        let painter = skin.makePainter()
        cachedPainter = (skin, painter)
        return painter
    }
    private var cachedPainter: (skin: Skin, painter: SkinPainter)?
    /// 待機中の丸から始めたとき、離した時点でアイコンの幅をカプセルの幅にしておく。そのときの丸の幅。
    /// 戻ったらここから真ん中を中心に左右へ広げる(メニューバーの項目は右端が動かないので、
    /// 幅をそのまま変えると左にだけ伸びて見える)
    private var growFrom: CGFloat?
    /// 離してタイマーが始まるとき、動物が入ったあとに出るメニューバーの画像の、絵のずれ(`DragController.end` の landing)
    private var landing: CGFloat?
    /// 広げている最中: 始めた時刻と、始めの幅
    private var grow: (start: Date, from: CGFloat)?
    static let growDuration: TimeInterval = 0.35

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
        store.onFinish = { [weak self] timer in
            self?.startFinish(isBreak: timer.isBreak)
            self?.showFinishPrompt(for: timer)
        }
        finishPrompt.onCountdownChange = { [weak self] in
            self?.updateAnimation()
            self?.render()
        }
        NotificationScheduler.shared.onExtend = { [weak self] id in
            self?.finishPrompt.dismiss(for: id)
            self?.store.extend(id: id)
        }
        store.onChange = { [weak self] in
            guard let self else { return }
            self.refresh()
            self.syncMenu()
            if !self.store.timers.isEmpty { self.onboarding.finish() }
        }
        refresh()
        observeTuning()
        observeShortcut()
        // メニューバーに並んで位置が決まってから、初回の案内を出す
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.showOnboarding() }
    }

    /// 初めて起動したときの案内
    private let onboarding = OnboardingController()

    private func showOnboarding() {
        guard !OnboardingController.isDone else { return }
        onboarding.showIfNeeded(at: panelPlacement)
    }

    /// ノッチの後ろに隠れているなどで、アイコンが見えていないか
    private func iconVisible(_ anchor: (rect: NSRect, screen: NSScreen)?) -> Bool {
        guard let anchor, let window = statusItem.button?.window else { return false }
        let center = NSPoint(x: anchor.rect.midX, y: anchor.rect.midY)
        return window.occlusionState.contains(.visible) && anchor.screen.frame.contains(center)
    }

    /// アイコンから垂らすパネル(初回の案内・ペイウォール)の上端の中央。アイコンが見えていないときは画面の上の真ん中
    private var panelPlacement: PanelPlacement? {
        let anchor = self.anchor
        if let anchor, iconVisible(anchor) {
            return PanelPlacement(point: NSPoint(x: anchor.rect.midX, y: anchor.rect.minY - 4), screen: anchor.screen,
                                  darkMenuBar: isDarkMenuBar)
        }
        guard let screen = anchor?.screen ?? NSScreen.main else { return nil }
        return PanelPlacement(point: NSPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.maxY - 8), screen: screen,
                              darkMenuBar: isDarkMenuBar)
    }

    /// 開発用: 案内を済ませた記録を消して、もう一度出す
    private func replayOnboarding() {
        onboarding.reset()
        showOnboarding()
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
            if !reduceMotion, !skipNextPour { water.pour() }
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
            tuning: tuning,
            dark: isDarkMenuBar,
            water: Water.mix(preferences.waterColors, preferences.breakWaterColors, currentColorShift())
        )
    }

    /// 今、休憩の色で見せるべきか。
    /// 休憩までのカウントダウンで水が溜まり始めたら休憩の色、弾けている間は終わったタイマーの色、
    /// それ以外はメニューバーに出ているタイマーが休憩かどうか
    private var showsBreakColor: Bool {
        let now = Date()
        if let start = finishPrompt.countdownStart, now >= start { return true }
        if let finish, now.timeIntervalSince(finish.start) < StatusIcon.finishBurstEnd { return finish.isBreak }
        return sortedTimers.first?.isBreak ?? false
    }

    /// 色の混ぜ具合。休憩かどうかが変わったら、今の色から 0.9 秒かけて移る(視差効果を減らすなら、すぐ変える)
    private func currentColorShift() -> CGFloat {
        let shift = water.colorShift(toward: showsBreakColor ? 1 : 0, at: Date(), immediately: reduceMotion)
        if shift.started, !reduceMotion, animationTimer == nil {
            // 切り替えの間は描き直し続ける
            DispatchQueue.main.async { [weak self] in self?.updateAnimation() }
        }
        return shift.value
    }

    /// 今の状態と水面の動きで、メニューバーの画像を作る。
    private func render() {
        guard let button = statusItem.button, !isIconHidden else { return }
        let style = iconStyle
        button.image = growing(currentImage(style: style), style: style)
    }

    /// 広げている最中なら、丸の幅からでき上がりの幅まで開いていく(メニューバーの幅も一緒に広がる)
    private func growing(_ image: NSImage, style: StatusIcon.Style) -> NSImage {
        guard let grow else { return image }
        let t = Date().timeIntervalSince(grow.start) / Self.growDuration
        guard t < 1, running != nil else {
            self.grow = nil
            return image
        }
        let u = CGFloat(1 - pow(1 - t, 3))
        return StatusIcon.revealed(image, width: grow.from + (image.size.width - grow.from) * u, style: style,
                                   keep: painter.revealKeep(style: style))
    }

    /// 今メニューバーに出すもの(スキンによらない)
    private var phase: IconPhase {
        IconPhase.decide(
            now: Date(),
            running: running,
            finish: finish.map { ($0.start, $0.width, $0.level) },
            countdownStart: finishPrompt.countdownStart,
            countdownNext: countdownNext
        )
    }

    private func currentImage(style: StatusIcon.Style) -> NSImage {
        let front = sortedTimers.first.map { (store.remainingTime($0), $0.duration) }
        let frame = IconFrame(now: Date(), style: style, wave: currentWave(), reduceMotion: reduceMotion,
                              pop: tuning.pop, front: front)
        return painter.image(for: phase, frame: frame)
    }

    /// タイマーが終わったら、カプセルが丸くなって弾ける(ほかが残っていれば、しずくだけ散る)。
    /// 終わったあとの小さなパネル(［＋5分］［休憩しない］)。休憩までの数字はアイコンが数える
    private let finishPrompt = FinishPromptController()

    /// 数え終わったあとにメニューバーに出すもの。カウントダウンの器の幅と水位をこれに合わせ、
    /// 数え終わったときに幅も水位も変わらずにつながるようにする。
    /// ふつうは始まったばかりの休憩(満水)。ほかのタイマーの方が早く終わるならそちら
    private var countdownNext: StatusIcon.Running? {
        let breakSeconds = preferences.breakSeconds
        let layers = store.timers.count + 1
        if let front = sortedTimers.first {
            // 休憩は数え終わってから始まるので、数えている残りの秒も足して比べる
            let left = FinishPromptController.breakCountdown
            let remaining = store.remaining(front)
            if remaining < breakSeconds + left {
                let ratio = front.duration > 0 ? CGFloat(remaining) / CGFloat(front.duration) : 0
                return StatusIcon.Running(
                    text: MenuBarTime.text(remaining, style: preferences.secondsStyle),
                    level: ratio,
                    layers: layers
                )
            }
        }
        return StatusIcon.Running(
            text: MenuBarTime.text(breakSeconds, style: preferences.secondsStyle),
            level: 1,
            layers: layers
        )
    }

    /// 数え終わって始まった休憩は、器がもう満ちているので注ぎ直さない
    private var skipNextPour = false

    /// 弾けて散り終わるころにパネルを出し、休憩を待つならアイコンが数え始める
    private func showFinishPrompt(for timer: RunningTimer) {
        // 休憩がオフ(または終わったのが休憩)ならパネルは出さない。延長は通知の［5分延長］で。
        // ただし通知を断っている人には、断ったあと最初に終わったとき一度だけ［通知を許可］を出す
        let breakPending = preferences.activeBreakEnabled && !timer.isBreak
        let asksNotifications = NotificationScheduler.shared.shouldOfferPermission
        guard breakPending || asksNotifications else {
            VoiceOver.announce(String(localized: "\(timer.name) ended"))
            return
        }
        guard let anchor else {
            if breakPending { store.startBreak(after: timer) }
            return
        }
        if asksNotifications { NotificationScheduler.shared.didOfferPermission() }
        let lead = finish != nil ? StatusIcon.finishBurstEnd : 0.2
        finishPrompt.show(
            for: timer,
            breakPending: breakPending,
            asksNotifications: asksNotifications,
            startingAt: Date().addingTimeInterval(lead),
            actions: FinishPromptController.Actions(
                extend: { [weak self] timer in self?.store.extend(timer) },
                startBreak: { [weak self] timer in
                    self?.skipNextPour = true
                    self?.store.startBreak(after: timer)
                    self?.skipNextPour = false
                },
                allowNotifications: { NotificationScheduler.shared.openSettings() }
            ),
            below: anchor.rect,
            on: anchor.screen
        )
    }

    private func startFinish(isBreak: Bool) {
        guard !reduceMotion, !isIconHidden else { return }
        let width = statusItem.button?.image?.size.width ?? tuning.iconDiameter
        painter.didFinish(text: running?.text)
        finish = (Date(), width, running?.level ?? 0, isBreak)

        startSlosh(strength: 0.8)
        updateAnimation()
    }

    private func startSlosh(strength: CGFloat) {
        guard !reduceMotion else { return }
        water.slosh(strength: strength)
        updateAnimation()
    }

    private func currentWave() -> StatusIcon.Wave {
        guard !reduceMotion else { return .still }
        return water.wave(at: Date(), strength: tuning.waveStrength, frontRemaining: frontRemaining)
    }

    private var frontRemaining: Int? {
        store.soonest.map { store.remaining($0) }
    }

    /// 動いている間だけ、画像を 30 コマ/秒で描き直す。動きがないときは何もしない。
    private func updateAnimation() {
        let now = Date()
        water.update(at: now, frontRemaining: frontRemaining, pulses: !reduceMotion)

        if let start = finish?.start, now.timeIntervalSince(start) > StatusIcon.finishDuration { finish = nil }
        let lastSeconds = (frontRemaining ?? 99) <= 10
        let shouldAnimate = !reduceMotion && (finish != nil || finishPrompt.countdownStart != nil || water.isShiftingColor(at: now)
            || grow != nil || (running != nil && (water.isSloshing || water.isPouring || lastSeconds || painter.animatesWhileRunning)))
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
            tuning.readAll()
            _ = preferences.secondsUnderHour
            _ = preferences.colorPreset
            _ = preferences.breakColorPreset
            _ = preferences.skin
            _ = preferences.pro.isPurchased
            _ = preferences.swapColors
            _ = preferences.customTop
            _ = preferences.customBottom
            _ = preferences.userPresets
            _ = preferences.keepDisplayOn
        } onChange: { [owner = WeakRef(self)] in
            // onChange はどのスレッドから呼ばれてもよい形(Sendable)なので、self は弱い参照の箱に入れて渡す
            DispatchQueue.main.async {
                guard let self = owner.value else { return }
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
        // 動物は引っ張られて止まるので、戻ったらかがむ所から走り直す
        painter.pause()
        Log.drag.debug("icon hidden")
    }

    private func showButton() {
        guard isIconHidden else { return }
        isIconHidden = false
        // 動物は、器の中で待つ形(道を駆け上がってきたならかがんだ形)から、カプセルの走る所へ移る
        if let landing {
            self.landing = nil
            painter.land(offset: landing, starting: drag.model.animalReturn?.landing != nil, at: Date())
        }
        if let from = growFrom {
            growFrom = nil
            if !reduceMotion { grow = (Date(), from) }
        }
        refresh()
        // 引っ張っている間は隠れていて見えなかったので、戻ったところで注いで揺らす
        if store.timers.count > timerCountAtDragStart, !reduceMotion {
            water.pour()
            startSlosh(strength: 1)
        }
        render()
        Log.drag.debug("icon shown")
    }

    @objc func showSettings() {
        settings.show()
    }

    @objc private func buttonPressed() {
        if menuPanel.isShown { menuPanel.close() } else { showMenu() }
    }

    private func showTuningPanel() {
        let window = tuningWindow ?? {
            let panel = TuningPanelView(tuning: .shared, preferences: .shared) { [weak self] seconds in
                self?.store.start(seconds: seconds)
            }
            return NSWindow.utility(title: "Tuning", rootView: panel, floating: true)
        }()
        tuningWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// アイコンを押すと出るメニュー(名前をその場で変えられるよう、パネルで作っている)
    private let menuPanel = MenuPanelController()
    /// このクリックでメニューを閉じたので、離したときに開き直さない
    private var clickClosedMenu = false
    /// パネルの行の数。変わったときだけ大きさを合わせ直す
    private var menuRowCount = 0

    private func showMenu() {
        onboarding.finish()
        store.removeOldFinished()
        // アイコンが見えていない(ノッチの後ろなど)ときは、キーで開いても見えるよう画面の上の真ん中に出す
        guard let placement = panelPlacement else { return }
        let actions = MenuPanelController.Actions(
            cancel: { [weak self] id in self?.store.cancel(id) },
            restart: { [weak self] id in self?.store.restart(id) },
            remove: { [weak self] id in self?.store.removeFinished(id) },
            rename: { [weak self] id, name in self?.store.rename(id, to: name) },
            start: { [weak self] seconds in self?.startFromMenu(seconds: seconds) },
            openSettings: { [weak self] in self?.showSettings() },
            openNotificationSettings: { NotificationScheduler.shared.openSettings() },
            quit: { NSApp.terminate(nil) }
        )
        menuRowCount = store.timers.count + store.finished.count
        menuPanel.show(
            store: store,
            notificationsAllowed: NotificationScheduler.shared.isAuthorized,
            actions: actions,
            below: NSRect(x: placement.point.x, y: placement.point.y + 4, width: 0, height: 0),
            on: placement.screen
        )
        // 許可の状態は読むのに少しかかるので、開いてから読み直して合わせる
        NotificationScheduler.shared.refreshStatus { [weak self] allowed in
            self?.menuPanel.update(notificationsAllowed: allowed)
        }
    }

    /// メニュー(マウスでもキーでも)から始める。待機中の丸からなら、引っ張って始めたときと同じく丸からカプセルへ広げる
    private func startFromMenu(seconds: Int) {
        if running == nil, !isIconHidden, !reduceMotion {
            grow = (Date(), statusItem.button?.image?.size.width ?? iconStyle.diameter)
        }
        store.start(seconds: seconds)
    }

    /// メニューを開くキー(ほかのアプリを使っている間も効く)。設定で決めていなければ持たない
    private var hotKey: GlobalHotKey?

    /// キーが変わったら登録し直す。設定画面で新しいキーを記録している間は外しておく
    private func observeShortcut() {
        let shortcut = withObservationTracking {
            preferences.recordingShortcut ? nil : preferences.startShortcut
        } onChange: { [owner = WeakRef(self)] in
            DispatchQueue.main.async { owner.value?.observeShortcut() }
        }
        guard shortcut != hotKeyShortcut else { return }
        hotKey = nil
        hotKeyShortcut = shortcut
        hotKey = shortcut.flatMap { GlobalHotKey($0) { [weak self] in self?.shortcutPressed() } }
    }
    private var hotKeyShortcut: KeyShortcut?

    private func shortcutPressed() {
        if menuPanel.isShown { menuPanel.close() } else { showMenu() }
    }

    /// 開いているメニューの行が増えたり減ったりしたら、大きさを合わせる
    private func syncMenu() {
        guard menuPanel.isShown else { return }
        let rows = store.timers.count + store.finished.count
        guard rows != menuRowCount else { return }
        menuRowCount = rows
        DispatchQueue.main.async { [weak self] in self?.menuPanel.fit() }
    }
}

extension StatusItemController: MouseCatcherDelegate {
    func catcherMouseDown(_ event: NSEvent) {
        // メニューが開いていれば、外を押したときと同じく閉じる(パネル側で閉じた直後なら、それを覚えておく)
        clickClosedMenu = menuPanel.isShown || Date().timeIntervalSince(menuPanel.closedAt) < 0.2
        menuPanel.close()
        onboarding.close()
        // 終わったあとのパネルが出ていたら、選ばれなかったものとして決めて閉じる
        finishPrompt.commitDefault()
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
        let wasOpen = menuPanel.isShown || Date().timeIntervalSince(menuPanel.closedAt) < 0.2
        menuPanel.close()
        finishPrompt.commitDefault()
        if !wasOpen { showMenu() }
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
                colors: preferences.waterColors,
                ink: StatusIcon.inkColor(iconStyle),
                trailColor: StatusIcon.trailColor(iconStyle),
                screen: anchor.screen
            )
            timerCountAtDragStart = store.timers.count
            // 待機中はまん丸そのものを引っ張るので、本物のアイコンは隠して描いた丸に任せる。
            // ねこは走っていても止まって引っ張られるので、いつも隠す
            if running == nil || painter.hidesWhileCarried { hideButton() }
        }
        if isDragging { drag.update(mouse: location) }
    }

    /// 待機中の丸から始めるとき、引っ張った形が丸へ戻ったところで、丸からカプセルへ広げる。
    /// メニューバーの幅は、カプセルが膨らむのに合わせて広げる(それまでは丸の幅のまま)。
    /// メニューバーの項目は右端が動かないので、カプセルは丸から左へ伸びる。
    /// 動物がかがんで入ったあとに出る画像の、絵のずれ(`DragController.end` の landing)を返す。タイマーが始まらないなら nil
    private func prepareGrow() -> CGFloat? {
        guard !drag.model.isInCancelZone else { return nil }
        guard running == nil, isIconHidden, let button = statusItem.button else { return 0 }
        let style = iconStyle
        let text = MenuBarTime.text(drag.model.seconds, style: preferences.secondsStyle)
        let next = StatusIcon.Running(text: text, level: 1, layers: 1)
        let current = button.image?.size.width ?? style.diameter
        guard painter.size(for: next, style: style).width > current + 0.5 else { return 0 }
        growFrom = current
        return painter.revealKeep(style: style).map { min(0, current - $0) } ?? 0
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
            landing = prepareGrow()
            drag.end(landing: landing, reduceMotion: reduceMotion)
        } else {
            Log.drag.debug("click (moved less than 4pt)")
            if !clickClosedMenu { showMenu() }
        }
    }
}

/// 別のスレッドへ渡す閉包で、メインスレッドのものを弱く持つための箱。中身はメインスレッドでだけ触る
private final class WeakRef<Value: AnyObject>: @unchecked Sendable {
    weak var value: Value?
    init(_ value: Value) { self.value = value }
}
