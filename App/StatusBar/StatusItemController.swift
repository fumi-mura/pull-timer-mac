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
        showOnboarding: { [weak self] in self?.replayOnboarding() }
    )
    /// 今メニューバーに出しているもの(nil なら待機中のまん丸)
    private var running: StatusIcon.Running?
    /// 終わる演出。始まった時刻、そのときのカプセルの幅と水位
    private var finish: (start: Date, width: CGFloat, level: CGFloat, isBreak: Bool)?
    /// 水の色の切り替え。0 がふだんの色、1 が休憩の色。切り替わるときは from から to へ混ぜていく
    private var colorShift: (from: CGFloat, to: CGFloat, start: Date) = (0, 0, .distantPast)
    private static let colorShiftDuration: TimeInterval = 0.9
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

    /// ねこスキン: 走りの進み具合(形の番号。1 つ進むと次の形)と、最後に進めた時刻
    private var catPhase = CatFigure.crouchIndex
    private var catTick: Date?
    /// 走り始めた時刻。座った形からかがんでから走り出す
    private var catRunStart: Date?
    /// 前に描いたねこが走っていたか。座っていたあと走り出すときに、かがむ所からやり直すため
    private var catWasRunning = false
    /// 終わったとき止まった形と、そのとき出ていた文字。ここから座り、文字は消えていく
    private var catStop: (pose: CatFigure.Pose, text: String?)?
    private var isCat: Bool { preferences.skin == .cat }
    /// 待機中の丸から始めたとき、離した時点でアイコンの幅をカプセルの幅にしておく。そのときの丸の幅。
    /// 戻ったらここから真ん中を中心に左右へ広げる(メニューバーの項目は右端が動かないので、
    /// 幅をそのまま変えると左にだけ伸びて見える)
    private var growFrom: CGFloat?
    /// 広げている最中: 始めた時刻と、始めの幅
    private var grow: (start: Date, from: CGFloat)?
    private static let growDuration: TimeInterval = 0.35
    /// かがむ時間と、走りが一番速くなるまでの時間
    private static let catCrouch: TimeInterval = 0.22
    private static let catRamp: TimeInterval = 0.5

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
        // メニューバーに並んで位置が決まってから、初回の案内を出す
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.showOnboarding() }
    }

    /// 初めて起動したときの案内
    private let onboarding = OnboardingController()

    private func showOnboarding() {
        guard !OnboardingController.isDone else { return }
        let anchor = self.anchor
        // ノッチの後ろに隠れているなど、アイコンが見えていないときは画面の上の真ん中に出す
        var iconVisible = false
        if let anchor, let window = statusItem.button?.window {
            let center = NSPoint(x: anchor.rect.midX, y: anchor.rect.midY)
            iconVisible = window.occlusionState.contains(.visible) && anchor.screen.frame.contains(center)
        }
        onboarding.showIfNeeded(below: anchor?.rect, on: anchor?.screen, iconVisible: iconVisible)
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
            if !reduceMotion, !skipNextPour { pourStart = Date() }
        }
        shownTimerCount = sorted.count
        guard let front = sorted.first else {
            let changed = running != nil
            running = nil
            catRunStart = nil
            statusItem.button?.setAccessibilityLabel("Pull Timer")
            statusItem.button?.setAccessibilityHelp(String(localized: "Drag down from the icon to start a timer."))
            statusItem.button?.toolTip = nil
            if changed || statusItem.button?.image == nil { render() }
            updateAnimation()
            return
        }
        let remaining = store.remaining(front)
        let ratio = front.duration > 0 ? CGFloat(remaining) / CGFloat(front.duration) : 0
        if catRunStart == nil, !isIconHidden {
            catRunStart = Date()
            catPhase = CatFigure.crouchIndex
            catTick = nil
        }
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
            rimGap: tuning.rimGap,
            water: Water.mix(Water.colors(dark: isDarkMenuBar), Water.breakColors, currentColorShift())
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
        let now = Date()
        let target: CGFloat = showsBreakColor ? 1 : 0
        let t = now.timeIntervalSince(colorShift.start) / Self.colorShiftDuration
        let eased = CGFloat(t >= 1 ? 1 : (t <= 0 ? 0 : (1 - cos(t * .pi)) / 2))
        let value = colorShift.from + (colorShift.to - colorShift.from) * eased
        guard target != colorShift.to else { return value }
        colorShift = (reduceMotion ? target : value, target, now)
        if !reduceMotion, animationTimer == nil {
            // 切り替えの間は描き直し続ける
            DispatchQueue.main.async { [weak self] in self?.updateAnimation() }
        }
        return colorShift.from
    }

    private var isShiftingColor: Bool {
        Date().timeIntervalSince(colorShift.start) < Self.colorShiftDuration
    }

    /// 今の状態と水面の動きで、メニューバーの画像を作る。
    private func render() {
        guard let button = statusItem.button, !isIconHidden else { return }
        let style = iconStyle
        button.image = growing(currentImage(style: style), style: style)
    }

    /// 広げている最中なら、でき上がりの画像を真ん中から開いていく
    private func growing(_ image: NSImage, style: StatusIcon.Style) -> NSImage {
        guard let grow else { return image }
        let t = Date().timeIntervalSince(grow.start) / Self.growDuration
        guard t < 1, running != nil else {
            self.grow = nil
            return image
        }
        let u = CGFloat(1 - pow(1 - t, 3))
        return StatusIcon.revealed(image, width: grow.from + (image.size.width - grow.from) * u, style: style)
    }

    private func currentImage(style: StatusIcon.Style) -> NSImage {
        if isCat { return catImage(style: style) }
        // 休憩までの数秒は、アイコンが数字を数える(弾け終わったところから。ほかのタイマーより先に出す)
        if let start = finishPrompt.countdownStart, Date() >= start, let next = countdownNext {
            return StatusIcon.countdown(
                elapsed: Date().timeIntervalSince(start),
                total: FinishPromptController.breakCountdown,
                next: next,
                wave: currentWave(),
                style: style,
                animated: !reduceMotion
            )
        }
        if let finish {
            return StatusIcon.finishing(
                at: Date().timeIntervalSince(finish.start),
                width: finish.width,
                startLevel: finish.level,
                remaining: finishPrompt.countdownStart != nil ? countdownNext : running,
                wave: currentWave(),
                style: style,
                pop: tuning.pop
            )
        }
        guard let running else { return StatusIcon.idle(style) }
        return StatusIcon.running(running, wave: currentWave(), style: style)
    }

    // MARK: - ねこ

    /// ねこスキンのメニューバー。
    /// 待機中: 器の縁の中に座ったねこ。
    /// 走っている間: カプセルの左端の場所でその場で走り、右に残った水が残り時間(ねこの側から減る)。
    /// 残りが半分を切ると速くなり、残り 1 割で倍近く、最後の 10 秒は全力。
    /// 終わったとき: その場で座り、数字が消え、カプセルが縮んで待機中の丸に戻る。
    /// 休憩を待つ間は、座ったねこの右に水が満ちていき、数字が数える
    private func catImage(style: StatusIcon.Style) -> NSImage {
        let now = Date()
        // 走る形を描くまでは、座っている(下で走る形を描くときに true にする)
        let wasRunning = catWasRunning
        catWasRunning = false
        // 休憩までの数秒は、座ったねこの右に水が満ちていき、数字が数える(ほかのタイマーより先に出す)。
        // 水のスキンと同じく、弾け終わったところから小さくぷるんと出る
        if let start = finishPrompt.countdownStart, now >= start, let next = countdownNext {
            let t = now.timeIntervalSince(start)
            let total = FinishPromptController.breakCountdown
            let number = max(1, total - Int(t))
            let text = t > Double(total) - 0.35 ? next.text : "\(number)"
            let u = CGFloat(min(1, t / max(0.1, Double(total) - 0.35)))
            let image = StatusIcon.catRunning(
                StatusIcon.Running(text: text, level: 1, layers: 1),
                progress: 0, pose: CatFigure.sit, pour: u * u * (3 - 2 * u),
                width: catCountdownWidth(next: next, style: style), style: style
            )
            return reduceMotion ? image : StatusIcon.popIn(image, at: t)
        }
        // 終わったとき(水のスキンの `finishing` と同じ流れ): 座って縮み、ふくらんで弾け、次の表示がぷるんと出る。
        // ほかのタイマーが動いていても、それまでは終わったタイマーのまま
        if let finish {
            let t = now.timeIntervalSince(finish.start)
            if t < StatusIcon.finishBurstEnd {
                let nextWidth: CGFloat
                if finishPrompt.countdownStart != nil, let next = countdownNext {
                    nextWidth = catCountdownWidth(next: next, style: style)
                } else if let running {
                    nextWidth = StatusIcon.catSize(for: running, style: style).width
                } else {
                    nextWidth = style.diameter
                }
                return StatusIcon.catFinishing(at: t, width: finish.width, next: nextWidth,
                                               stopPose: catStop?.pose ?? CatFigure.sit, text: catStop?.text,
                                               style: style, pop: tuning.pop)
            }
            if finishPrompt.countdownStart == nil {
                let image = running.map {
                    StatusIcon.catRunning($0, progress: 1 - $0.level, pose: CatFigure.sit, style: style)
                } ?? StatusIcon.catIdle(style)
                return StatusIcon.popIn(image, at: t - StatusIcon.finishBurstEnd)
            }
        }
        guard let running else { return StatusIcon.catIdle(style) }
        // 座っていたあと(終わりの動きや休憩までのカウントダウンのあと)は、かがんでから走り直す
        catWasRunning = true
        if !wasRunning {
            catRunStart = now
            catPhase = CatFigure.crouchIndex
            catTick = nil
        }
        return StatusIcon.catRunning(running, progress: 1 - running.level, pose: currentCatPose(at: now),
                                     pour: currentWave().pour, style: style)
    }

    /// 休憩までのカウントダウンの器の幅。数える数字(10 から)でも、数え終わったあとの表示でも変わらない幅
    private func catCountdownWidth(next: StatusIcon.Running, style: StatusIcon.Style) -> CGFloat {
        let count = StatusIcon.Running(text: "\(FinishPromptController.breakCountdown)", level: 1, layers: 1)
        return max(StatusIcon.catSize(for: next, style: style).width, StatusIcon.catSize(for: count, style: style).width)
    }

    /// 今の走りの形。描くたびに、経った時間と速さの分だけ進める
    private func currentCatPose(at now: Date) -> CatFigure.Pose {
        // 視差効果を減らすなら、走る形のまま止めておく
        guard !reduceMotion else { return CatFigure.run[4] }
        let sinceStart = now.timeIntervalSince(catRunStart ?? .distantPast)
        if sinceStart < Self.catCrouch {
            let u = CGFloat(max(0, sinceStart) / Self.catCrouch)
            return CatFigure.Pose.mix(CatFigure.sit, CatFigure.run[Int(CatFigure.crouchIndex)], u * u * (3 - 2 * u))
        }
        let dt = min(0.1, max(0, now.timeIntervalSince(catTick ?? now)))
        catTick = now
        let ramp = CGFloat(min(1, (sinceStart - Self.catCrouch) / Self.catRamp))
        catPhase += catSpeed * ramp * CGFloat(dt)
        return CatFigure.runPose(phase: catPhase)
    }

    /// 1 秒に進む形の数。残りが減るほど速い
    private var catSpeed: CGFloat {
        guard let front = sortedTimers.first else { return 0 }
        let remaining = store.remaining(front)
        if remaining <= 10 { return 22 }
        let ratio = front.duration > 0 ? CGFloat(remaining) / CGFloat(front.duration) : 0
        if ratio >= 0.5 { return 8 }
        if ratio <= 0.1 { return 14 }
        return 8 + (0.5 - ratio) / 0.4 * 6
    }

    /// タイマーが終わったら、カプセルが丸くなって弾ける(ほかが残っていれば、しずくだけ散る)。
    /// 終わったあとの小さなパネル(［＋5分］［休憩しない］)。休憩までの数字はアイコンが数える
    private let finishPrompt = FinishPromptController()

    /// 数え終わったあとにメニューバーに出すもの。カウントダウンの器の幅と水位をこれに合わせ、
    /// 数え終わったときに幅も水位も変わらずにつながるようにする。
    /// ふつうは始まったばかりの休憩(満水)。ほかのタイマーの方が早く終わるならそちら
    private var countdownNext: StatusIcon.Running? {
        let breakSeconds = preferences.breakMinutes * 60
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
        let breakPending = preferences.breakEnabled && !timer.isBreak
        guard let anchor else {
            if breakPending { store.startBreak(after: timer) }
            return
        }
        let lead = finish != nil ? StatusIcon.finishBurstEnd : 0.2
        finishPrompt.show(
            for: timer,
            breakPending: breakPending,
            startingAt: Date().addingTimeInterval(lead),
            actions: FinishPromptController.Actions(
                extend: { [weak self] timer in self?.store.extend(timer) },
                startBreak: { [weak self] timer in
                    self?.skipNextPour = true
                    self?.store.startBreak(after: timer)
                    self?.skipNextPour = false
                }
            ),
            below: anchor.rect,
            on: anchor.screen
        )
    }

    private func startFinish(isBreak: Bool) {
        guard !reduceMotion, !isIconHidden else { return }
        let width = statusItem.button?.image?.size.width ?? tuning.iconDiameter
        catStop = (CatFigure.runPose(phase: catPhase), running?.text)
        finish = (Date(), width, running?.level ?? 0, isBreak)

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
        let shouldAnimate = !reduceMotion && (finish != nil || finishPrompt.countdownStart != nil || isShiftingColor || grow != nil
            || (running != nil && (!sloshes.isEmpty || pourStart != nil || lastSeconds || isCat)))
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
            _ = preferences.breakColorPreset
            _ = preferences.skin
            _ = preferences.swapColors
            _ = preferences.customTop
            _ = preferences.customBottom
            _ = tuning.surfaceShine
            _ = tuning.textShadow
            _ = tuning.textShadowBlur
            _ = tuning.skins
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
        // ねこは引っ張られて止まるので、戻ったらかがむ所から走り直す
        catRunStart = nil
        Log.drag.debug("icon hidden")
    }

    private func showButton() {
        guard isIconHidden else { return }
        isIconHidden = false
        if let from = growFrom {
            growFrom = nil
            if !reduceMotion { grow = (Date(), from) }
        }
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
        if menuPanel.isShown { menuPanel.close() } else { showMenu() }
    }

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

    /// アイコンを押すと出るメニュー(名前をその場で変えられるよう、パネルで作っている)
    private let menuPanel = MenuPanelController()
    /// このクリックでメニューを閉じたので、離したときに開き直さない
    private var clickClosedMenu = false
    /// パネルの行の数。変わったときだけ大きさを合わせ直す
    private var menuRowCount = 0

    private func showMenu() {
        onboarding.finish()
        NotificationScheduler.shared.refreshStatus()
        store.removeOldFinished()
        guard let anchor else { return }
        let actions = MenuPanelController.Actions(
            cancel: { [weak self] id in self?.store.cancel(id) },
            restart: { [weak self] id in self?.store.restart(id) },
            remove: { [weak self] id in self?.store.removeFinished(id) },
            rename: { [weak self] id, name in self?.store.rename(id, to: name) },
            start: { [weak self] seconds in self?.store.start(seconds: seconds) },
            openSettings: { [weak self] in self?.showSettings() },
            openNotificationSettings: { NotificationScheduler.shared.openSettings() },
            quit: { NSApp.terminate(nil) }
        )
        menuRowCount = store.timers.count + store.finished.count
        menuPanel.show(
            store: store,
            notificationsAllowed: NotificationScheduler.shared.isAuthorized,
            actions: actions,
            below: anchor.rect,
            on: anchor.screen
        )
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
                colors: Water.colors(dark: isDarkMenuBar),
                ink: isDarkMenuBar ? .white : NSColor.black.withAlphaComponent(0.85),
                catColor: StatusIcon.catColor(iconStyle),
                screen: anchor.screen
            )
            timerCountAtDragStart = store.timers.count
            // 待機中はまん丸そのものを引っ張るので、本物のアイコンは隠して描いた丸に任せる。
            // ねこは走っていても止まって引っ張られるので、いつも隠す
            if running == nil || isCat { hideButton() }
        }
        if isDragging { drag.update(mouse: location) }
    }

    /// 待機中の丸から始めるとき、離した時点でアイコンの幅をカプセルの幅にしておく(隠したままの空の画像で)。
    /// メニューバーの項目は右端が動かないので、丸の中心はカプセルの真ん中へ移る。その移る量を返す。
    /// 引っ張った形はここへ戻り、戻ったあとカプセルが左右に同じだけ広がる
    private func reserveRunningWidth() -> CGFloat {
        guard running == nil, isIconHidden, !drag.model.isInCancelZone, let button = statusItem.button else { return 0 }
        let style = iconStyle
        let text = MenuBarTime.text(drag.model.seconds, style: preferences.secondsStyle)
        let next = StatusIcon.Running(text: text, level: 1, layers: 1)
        let width = (isCat ? StatusIcon.catSize(for: next, style: style) : StatusIcon.size(for: next, style: style)).width
        let current = button.image?.size ?? NSSize(width: style.diameter, height: style.diameter)
        guard width > current.width + 0.5 else { return 0 }
        button.image = NSImage(size: NSSize(width: width, height: current.height))
        growFrom = current.width
        return -(width - current.width) / 2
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
            drag.end(homeShift: reserveRunningWidth())
        } else {
            Log.drag.debug("click (moved less than 4pt)")
            if !clickClosedMenu { showMenu() }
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
