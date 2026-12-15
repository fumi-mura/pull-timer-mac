import AppKit
import SwiftUI

/// 引っ張ってタイマーを始める動きの見本。ペイウォールと初回の案内で使う(`ProPreviewModel.Options` で見せ方を変える)。
/// 絵はメニューバーと同じ描き方(`SkinPainter`)、引っ張る形はメニューバーから引っ張ったときと同じ
/// `DragModel` と `DragOverlayFrame` をそのまま使うので、本物を直せば見本も同じになる。本物の設定やタイマーには触れない。
///
/// ペイウォール: 選んでいる Pro の見た目(水の色・マスコット・休憩)で、待機中 → 左下へ引っ張って離す → 戻ってカプセルが開き、
/// 数える → 終わって弾ける →(休憩がオンなら)休憩までのカウントダウン → 休憩 → 終わって弾ける、をくり返す。
/// カプセルもいつも真ん中に置く(弾けている間は、そのときの形が真ん中に来るように)。
/// 上にメニューバーの明るさの帯を引き(暗いメニューバーなら暗い帯に白い絵)、その上に今していることを短く出す(引っ張る・離す・タイマー・休憩)。
/// 初回の案内: 本物の大きさで、真下へ引っ張ると時間が出て、離すとカプセルが開いて少し数え、丸へ戻る(帯と名前は出さない。本物のメニューバーの真下に出るため)。
/// 「視差効果を減らす」がオンなら、数えている途中で止めておく。
struct ProPreview: View {
    /// 見せる設定(ペイウォールでは下書き。使えるもの(`active…`)で見せる)
    var preferences: Preferences
    var secondsStyle: MenuBarTime.SecondsStyle
    /// 見本を置く幅と、左右の余白(帯は余白の外まで伸ばす)
    var width: CGFloat
    var margin: CGFloat
    /// 使っている人のメニューバーが暗いか(nil なら画面の明るさに合わせる)
    var darkMenuBar: Bool?
    var options: ProPreviewModel.Options
    /// 「視差効果を減らす」を、システムの設定の代わりに決める(テストで動きを確かめるため)
    var reduceMotionOverride: Bool?
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.colorScheme) private var colorScheme
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    @State private var model: ProPreviewModel

    init(preferences: Preferences, secondsStyle: MenuBarTime.SecondsStyle, width: CGFloat, margin: CGFloat,
         darkMenuBar: Bool? = nil, options: ProPreviewModel.Options = .paywall, reduceMotionOverride: Bool? = nil) {
        self.preferences = preferences
        self.secondsStyle = secondsStyle
        self.width = width
        self.margin = margin
        self.darkMenuBar = darkMenuBar
        self.options = options
        self.reduceMotionOverride = reduceMotionOverride
        _model = State(initialValue: ProPreviewModel(options: options))
    }

    var body: some View {
        let dark = darkMenuBar ?? (colorScheme == .dark)
        let style = StatusIcon.Style(tuning: Tuning.shared, dark: dark, water: preferences.waterColors)
        let layout = model.layout(skin: preferences.activeSkin, style: style, breakSeconds: preferences.breakSeconds,
                                  secondsStyle: secondsStyle, width: width)
        let k = layout.scale
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            let frame = model.frame(
                at: context.date,
                skin: preferences.activeSkin,
                style: style,
                breakColors: preferences.breakWaterColors,
                breakEnabled: preferences.activeBreakEnabled,
                breakSeconds: preferences.breakSeconds,
                secondsStyle: secondsStyle,
                layout: layout,
                reduceMotion: reduceMotion
            )
            VStack(spacing: 6) {
                if options.showsCaption {
                    // 今していること(引っ張る・離す・タイマー・休憩)。待機中は出さない
                    Text(frame.caption?.title ?? "Timer")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .opacity(frame.caption == nil ? 0 : 1)
                        .id(frame.caption)
                        .transition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: frame.caption)
                }
                ZStack(alignment: .topLeading) {
                    if options.showsBand {
                        // メニューバーの帯(メニューバーと同じ明るさ)
                        Rectangle()
                            .fill(Theme.base)
                            .environment(\.colorScheme, dark ? .dark : .light)
                            .frame(width: width + margin * 2, height: layout.bar * k)
                            .offset(x: -margin)
                    }
                    if let image = frame.image {
                        let scaled = ProPreviewModel.scaled(image, by: k, tint: style.dark ? .white : .black)
                        // 右端を「真ん中 + 見せたい形の幅の半分」に置く(絵の中身は右寄せで描かれている)
                        Image(nsImage: scaled)
                            .position(x: (layout.origin.x + frame.anchorWidth / 2) * k - scaled.size.width / 2,
                                      y: layout.origin.y * k)
                    }
                    // 引っ張る形は、この見本と同じコマで描く(別の時計で描くと、見本が動かした形を取りこぼして一瞬で伸びて見える)
                    if frame.image == nil {
                        DragOverlayFrame(model: model.drag, date: model.overlayTime(context.date),
                                         label: options.showsPulledTime ? .compact : nil)
                            .frame(width: layout.canvas.width, height: layout.canvas.height)
                            .scaleEffect(k, anchor: .topLeading)
                            .allowsHitTesting(false)
                    }
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 15 * max(1, k * 0.76)))
                        .foregroundStyle(.primary)
                        .position(x: frame.cursor.x * k + 5 + 4 * k / 1.75, y: frame.cursor.y * k + 7 + 5 * k / 1.75)
                        .opacity(frame.cursorOpacity)
                }
                .frame(width: width, height: layout.canvas.height * k, alignment: .topLeading)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 見本の進み具合。マスコットの描き方(走る動物は動きの続きを覚えている)と、引っ張る形の状態を持つ
final class ProPreviewModel {
    /// 見せ方
    struct Options {
        /// 引っ張る先: 左へと下へ(メニューバーの大きさで)
        var pullAcross: CGFloat
        var pullDown: CGFloat
        /// 何倍まで大きく見せるか
        var maxScale: CGFloat
        /// 引っ張っている間に、決まる時間を出すか
        var showsPulledTime: Bool
        /// 数えたあと: 弾けて終わる(休憩も続ける)か、少し数えて丸へ戻るか
        var ending: Ending
        /// メニューバーの帯と、今していることの名前を出すか
        var showsBand: Bool
        var showsCaption: Bool

        enum Ending { case finish, close }

        /// ペイウォール: 大きく見せ、左下へ斜めに引っ張って幅を使う(動物が向きを変えるのも見えるように)
        static let paywall = Options(pullAcross: 87, pullDown: 72, maxScale: 1.75, showsPulledTime: false,
                                     ending: .finish, showsBand: true, showsCaption: true)
        /// 初回の案内: 本物の大きさで真下へ引っ張り、決まる時間を出す
        static let onboarding = Options(pullAcross: 0, pullDown: 58, maxScale: 1, showsPulledTime: true,
                                        ending: .close, showsBand: false, showsCaption: false)
    }

    let options: Options
    /// 引っ張る形(本物と同じもの)
    let drag = DragModel()
    private var painter: SkinPainter?
    private var painterSkin: Skin?
    private var start = Date()
    /// 前に描いた場面(場面が変わったときに描き方へ知らせる)
    private var lastStep: Step?
    private var lastText: String?
    /// 離したときに決まる、戻る時間など(離すまでは nil)
    private var release: Schedule.Release?
    /// 離した時刻
    private var releaseDate: Date?
    /// 離したときに決まっていた時間(初回の案内で数え始める時間)
    private var pulledSeconds = TimeMapping.minSeconds
    /// 最後に引っ張る形を動かした時刻。同じコマで描き直すときは動かさない
    /// (見本は形を読んでから動かすので、動かすたびに描き直しが起き、止まらなくなる)
    private var lastMove: Date?

    init(options: Options = .paywall) {
        self.options = options
    }

    /// 見本のタイマーの長さ(秒。弾けて終わるとき)
    static let timerSeconds = 4
    /// 離したあと根元に届くまでの速さ(本物の何倍か)。今はどちらも本物と同じ。届いたあと(弾む・待つ)はいつも本物と同じ
    private static let waterReturnSpeed: Double = 1
    private static let animalReturnSpeed: Double = 1
    /// 休憩の色へ移る時間(メニューバーと同じ)
    private static let colorShift: TimeInterval = 0.9

    private enum Step: Equatable {
        case idle, pulling, returning, running, finishing, closing, countdown, breakRunning, breakFinishing
    }

    struct Layout {
        /// 何倍で見せるか
        var scale: CGFloat
        /// 引っ張る形を描く面(メニューバーの大きさで)
        var canvas: CGSize
        /// 待機中の丸の中心(真ん中)
        var origin: CGPoint
        /// メニューバーの帯の高さ
        var bar: CGFloat
    }

    struct Frame {
        /// メニューバーの絵(引っ張っている間は nil。本物と同じく、引っ張る形が丸ごと描く)
        var image: NSImage?
        /// 真ん中に置く形の幅(ふつうは絵の幅。弾けている間は、そのときの形の幅)
        var anchorWidth: CGFloat = 0
        var cursor: CGPoint
        var cursorOpacity: Double
        /// 今していることの短い名前(待機中は nil)
        var caption: Caption?
    }

    /// 見本の上に出す、今していることの名前
    enum Caption: Equatable {
        case pull, release, timer, rest

        var title: LocalizedStringKey {
            switch self {
            case .pull: return "Pull"
            case .release: return "Release"
            case .timer: return "Timer"
            case .rest: return "Break"
            }
        }
    }

    private func painter(for skin: Skin) -> SkinPainter {
        if let painter, painterSkin == skin { return painter }
        let made = skin.makePainter()
        painter = made
        painterSkin = skin
        restart(at: Date())
        return made
    }

    private func restart(at now: Date) {
        start = now
        release = nil
        releaseDate = nil
        lastMove = nil
        lastStep = nil
        drag.isVisible = false
        drag.isDragging = false
    }

    /// 一周の時刻の決め方
    var schedule: Schedule {
        Schedule(ending: options.ending, release: release)
    }

    /// 引っ張る形を描く時刻。離してから根元に届くまでは `returnSpeed` の速さ、届いたあとは本物と同じ速さ
    func overlayTime(_ date: Date) -> Date {
        guard let releaseDate, let release, date > releaseDate else { return date }
        let elapsed = date.timeIntervalSince(releaseDate)
        let slowed = release.impact / release.returnSpeed
        let shown = elapsed < slowed ? elapsed * release.returnSpeed : release.impact + (elapsed - slowed)
        return releaseDate.addingTimeInterval(shown)
    }

    /// 大きさと置き場所。いちばん広い絵が幅に収まる大きさにする
    func layout(skin: Skin, style: StatusIcon.Style, breakSeconds: Int, secondsStyle: MenuBarTime.SecondsStyle,
                width: CGFloat) -> Layout {
        let painter = painter(for: skin)
        let timer = StatusIcon.Running(text: MenuBarTime.text(Self.timerSeconds, style: secondsStyle), level: 1, layers: 1)
        let rest = StatusIcon.Running(text: MenuBarTime.text(breakSeconds, style: secondsStyle), level: 1, layers: 1)
        let count = StatusIcon.Running(text: "\(FinishPromptController.breakCountdown)", level: 1, layers: 1)
        let widest = [timer, rest, count].map { painter.size(for: $0, style: style).width }.max() ?? style.diameter
        let d = style.diameter
        let scale = min(options.maxScale, width / max(1, widest + 4))
        let bar = d + 6
        let canvas = CGSize(width: width / scale, height: bar + options.pullDown + d)
        let origin = CGPoint(x: canvas.width / 2, y: bar / 2)
        return Layout(scale: scale, canvas: canvas, origin: origin, bar: bar)
    }

    func frame(at now: Date, skin: Skin, style: StatusIcon.Style, breakColors: Water.Colors, breakEnabled: Bool,
               breakSeconds: Int, secondsStyle: MenuBarTime.SecondsStyle, layout: Layout, reduceMotion: Bool) -> Frame {
        let painter = painter(for: skin)
        let origin = layout.origin
        let d = style.diameter
        var t = now.timeIntervalSince(start)
        if t < 0 {
            restart(at: now)
            t = 0
        }

        func timer(_ remaining: Double, of total: Double) -> StatusIcon.Running {
            StatusIcon.Running(text: MenuBarTime.text(Int(ceil(max(0, remaining))), style: secondsStyle),
                               level: CGFloat(max(0, remaining) / total), layers: 1)
        }
        let breakTimer = timer(Double(breakSeconds), of: Double(breakSeconds))
        var style = style
        let wave = StatusIcon.Wave(amplitude: reduceMotion ? 0 : 1, phase: reduceMotion ? 0 : CGFloat(t) * 7)
        func draw(_ phase: IconPhase, front: (remaining: Int, duration: Int)? = nil) -> NSImage {
            let frame = IconFrame(now: now, style: style, wave: wave, reduceMotion: reduceMotion, pop: Tuning.shared.pop,
                                  front: front)
            return painter.image(for: phase, frame: frame)
        }
        /// 数えているタイマー: 弾けて終わる見本は短いタイマー、丸へ戻る見本は引っ張って決めた時間
        let total = Double(options.ending == .finish ? Self.timerSeconds : pulledSeconds)
        /// 丸からカプセルへ開く(メニューバーと同じく右端は動かない)
        func running(_ elapsed: TimeInterval, grow: Double) -> NSImage {
            let remaining = total - elapsed
            let capsule = timer(remaining, of: total)
            lastText = capsule.text
            let drawn = draw(.running(capsule), front: (Int(ceil(remaining)), Int(total)))
            guard grow < 1 else { return drawn }
            let u = CGFloat(1 - pow(1 - grow, 3))
            return StatusIcon.revealed(drawn, width: d + (drawn.size.width - d) * u, style: style,
                                       keep: painter.revealKeep(style: style))
        }

        if reduceMotion {
            let image = draw(.running(timer(total * 0.6, of: total)))
            return Frame(image: image, anchorWidth: image.size.width, cursor: origin, cursorOpacity: 0, caption: .timer)
        }

        // 離したら、戻る時間を決める
        if release == nil, t >= schedule.releaseAt {
            let landing = painter.revealKeep(style: style).map { min(0, d - $0) } ?? 0
            let settle = drag.letGo(landing: landing, at: now)
            release = Schedule.Release(
                settle: settle,
                impact: TimeInterval(drag.impactTime),
                returnSpeed: skin.animal == nil ? Self.waterReturnSpeed : Self.animalReturnSpeed
            )
            releaseDate = now
            pulledSeconds = drag.seconds
        }

        let scene = schedule.scene(at: t, breakEnabled: breakEnabled)
        switch scene {
        case .idle:
            enter(.idle, painter: painter)
            return Frame(image: draw(.idle), anchorWidth: d, cursor: origin, cursorOpacity: min(1, t / 0.3))

        case .pulling(let progress):
            if lastStep != .pulling {
                drag.reset(origin: origin, radius: d / 2, colors: style.water, animal: skin.animal,
                           ink: StatusIcon.inkColor(style), trailColor: StatusIcon.trailColor(style),
                           canvas: layout.canvas, maxDistance: 200)
                painter.pause()
            }
            enter(.pulling, painter: painter)
            // ゆっくり動き出して、ゆっくり止まる
            let u = CGFloat(Easing.smooth(progress))
            let cursor = CGPoint(x: origin.x - options.pullAcross * u, y: origin.y + options.pullDown * u)
            if lastMove != now {
                drag.move(to: cursor, at: now)
                // 決まる時間は、本物と同じく引っ張った距離から
                drag.seconds = TimeMapping.seconds(progress: Double(drag.progress), exponent: Double(Tuning.shared.exponent))
                lastMove = now
            }
            return Frame(image: nil, cursor: cursor, cursorOpacity: 1, caption: .pull)

        case .returning(let sinceRelease):
            enter(.returning, painter: painter)
            return Frame(image: nil, cursor: drag.cursor, cursorOpacity: max(0, 1 - sinceRelease / 0.25),
                         caption: .release)

        case .over:
            restart(at: now)
            return Frame(image: draw(.idle), anchorWidth: d, cursor: origin, cursorOpacity: 0)

        case .running(let elapsed):
            if lastStep != .running {
                drag.isVisible = false
                // 動物は、丸の中に座った形(道を駆け上がってきたなら丸まった玉)から伸びて、カプセルの走る所へ移る
                let landing = painter.revealKeep(style: style).map { min(0, d - $0) } ?? 0
                painter.land(offset: landing, curled: drag.animalReturn?.landing != nil, at: now)
            }
            enter(.running, painter: painter)
            let image = running(elapsed, grow: elapsed / StatusItemController.growDuration)
            return Frame(image: image, anchorWidth: image.size.width, cursor: drag.cursor, cursorOpacity: 0,
                         caption: .timer)

        case .closing(let elapsed, let progress):
            // 少し数えたら、カプセルが丸へ縮んで待機中に戻る(初回の案内)
            enter(.closing, painter: painter)
            let image = running(elapsed, grow: 1 - progress)
            return Frame(image: image, anchorWidth: image.size.width, cursor: drag.cursor, cursorOpacity: 0,
                         caption: .timer)

        case .finishing(let tf):
            enter(.finishing, painter: painter)
            let next: IconPhase.Next = breakEnabled ? .countdown(breakTimer) : .idle
            let width = painter.size(for: timer(0, of: total), style: style).width
            let image = draw(.finishing(t: tf, width: width, level: 0, next: next))
            // 弾けるまでは縮んでいくカプセル、弾けたあとは次に出るものを真ん中に
            let anchor = tf < StatusIcon.finishBurstEnd
                ? width : (breakEnabled ? draw(.countdown(t: 0, next: breakTimer)).size.width : d)
            return Frame(image: image, anchorWidth: anchor, cursor: drag.cursor, cursorOpacity: 0, caption: .timer)

        case .countdown(let elapsed):
            enter(.countdown, painter: painter)
            style.water = Water.mix(style.water, breakColors, CGFloat(min(1, elapsed / Self.colorShift)))
            let u = elapsed / Schedule.countdown
            let image = draw(.countdown(t: u * Double(FinishPromptController.breakCountdown), next: breakTimer))
            return Frame(image: image, anchorWidth: image.size.width, cursor: drag.cursor, cursorOpacity: 0, caption: .rest)

        case .breakRunning(let elapsed):
            enter(.breakRunning, painter: painter)
            style.water = breakColors
            let remaining = Double(breakSeconds) - elapsed
            let capsule = timer(remaining, of: Double(breakSeconds))
            lastText = capsule.text
            let image = draw(.running(capsule), front: (Int(ceil(remaining)), breakSeconds))
            return Frame(image: image, anchorWidth: image.size.width, cursor: drag.cursor, cursorOpacity: 0, caption: .rest)

        case .breakFinishing(let tf):
            enter(.breakFinishing, painter: painter)
            style.water = breakColors
            let width = painter.size(for: breakTimer, style: style).width
            let image = draw(.finishing(t: tf, width: width, level: 1, next: .idle))
            return Frame(image: image, anchorWidth: tf < StatusIcon.finishBurstEnd ? width : d, cursor: drag.cursor,
                         cursorOpacity: 0, caption: .rest)
        }
    }

    /// 場面が変わったら、描き方へ知らせる(動物は終わったときの姿勢を覚える)
    private func enter(_ step: Step, painter: SkinPainter) {
        guard step != lastStep else { return }
        if step == .finishing || step == .breakFinishing { painter.didFinish(text: lastText) }
        lastStep = step
    }

    /// メニューバーの絵を大きく描き直す(拡大してもにじまないよう、絵をその大きさで描く)。
    /// 白黒のテンプレート画像(待機中の丸など)は、メニューバーと同じく文字の色で塗る
    static func scaled(_ image: NSImage, by k: CGFloat, tint: NSColor) -> NSImage {
        let size = NSSize(width: image.size.width * k, height: image.size.height * k)
        let template = image.isTemplate
        return NSImage(size: size, flipped: false) { rect in
            image.draw(in: rect)
            if template {
                tint.set()
                rect.fill(using: .sourceAtop)
            }
            return true
        }
    }
}

extension ProPreviewModel {
/// 見本の一周の時刻の決め方。時刻から、今どの場面かを決める(絵は描かないので、テストで確かめられる)
struct Schedule {
    /// 離したときに決まること
    struct Release {
        /// 離してから、戻って数え始めるまでの秒(本物の時間で)
        var settle: TimeInterval
        /// 離してから根元に届くまでの秒(本物の時間で)と、そこまでを描く速さ
        var impact: TimeInterval
        var returnSpeed: Double
    }

    enum Scene: Equatable {
        case idle
        /// 引っ張っている(0 → 1。1 のあと少し止まる)
        case pulling(progress: Double)
        /// 離して戻っている(離してからの秒)
        case returning(sinceRelease: TimeInterval)
        /// 数えている(数え始めてからの秒)
        case running(elapsed: TimeInterval)
        /// 丸へ縮んでいる(初回の案内。数え始めてからの秒と、縮み具合 0 → 1)
        case closing(elapsed: TimeInterval, progress: Double)
        /// 終わって弾けている(終わってからの秒)
        case finishing(TimeInterval)
        /// 休憩までのカウントダウン・休憩・休憩が終わって弾けている(その場面になってからの秒)
        case countdown(TimeInterval)
        case breakRunning(TimeInterval)
        case breakFinishing(TimeInterval)
        /// 一周が終わった(初めから)
        case over
    }

    var ending: ProPreviewModel.Options.Ending
    /// 離したあとに決まること(離すまでは nil)
    var release: Release?

    static let idle: TimeInterval = 0.9
    /// 引っ張る時間と、引っ張りきって止まっている時間
    static let pull: TimeInterval = 0.8
    static let hold: TimeInterval = 0.6
    /// 丸へ戻る見本で、数えて見せる時間と、縮む時間
    static let runShown: TimeInterval = 2.8
    static let close: TimeInterval = 0.4
    /// 休憩までのカウントダウンは、本物(10 秒)を速めて見せる
    static let countdown: TimeInterval = 3.5
    static let breakShown: TimeInterval = 2

    var releaseAt: TimeInterval { Self.idle + Self.pull + Self.hold }

    func scene(at t: TimeInterval, breakEnabled: Bool) -> Scene {
        if t < Self.idle { return .idle }
        if t < releaseAt { return .pulling(progress: min(1, (t - Self.idle) / Self.pull)) }
        guard let release else { return .returning(sinceRelease: 0) }
        // 根元に届くまでは描く速さで、そのあと(弾む・待つ)は本物の速さで
        let runStart = releaseAt + release.impact / release.returnSpeed + (release.settle - release.impact)
        if t < runStart { return .returning(sinceRelease: t - releaseAt) }
        let elapsed = t - runStart
        switch ending {
        case .close:
            if elapsed < Self.runShown { return .running(elapsed: elapsed) }
            if elapsed < Self.runShown + Self.close {
                return .closing(elapsed: elapsed, progress: Easing.smooth((elapsed - Self.runShown) / Self.close))
            }
            return .over
        case .finish:
            let running = TimeInterval(ProPreviewModel.timerSeconds)
            if elapsed < running { return .running(elapsed: elapsed) }
            let finish = elapsed - running
            if finish < StatusIcon.finishDuration { return .finishing(finish) }
            guard breakEnabled else { return .over }
            let countdown = finish - StatusIcon.finishDuration
            if countdown < Self.countdown { return .countdown(countdown) }
            let rest = countdown - Self.countdown
            if rest < Self.breakShown { return .breakRunning(rest) }
            let restFinish = rest - Self.breakShown
            if restFinish < StatusIcon.finishDuration { return .breakFinishing(restFinish) }
            return .over
        }
    }
}
}
