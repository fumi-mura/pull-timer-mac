import AppKit
import SwiftUI

/// ペイウォールの見本: 選んでいる Pro の見た目(水の色・マスコット・休憩)で、引っ張ってタイマーを始めるところから
/// 終わるまでをくり返す。絵はメニューバーと同じ描き方(`SkinPainter`)、引っ張る形はメニューバーから引っ張ったときと同じ
/// `DragModel` と `DragOverlayView` をそのまま使うので、本物を直せば見本も同じになる。本物の設定やタイマーには触れない。
///
/// 一周: 待機中 → ゆっくり引っ張って離す → 戻ってカプセルが開き、数える → 終わって弾ける
/// →(休憩がオンなら)休憩までのカウントダウン → 休憩 → 終わって弾ける。
/// 見本ではメニューバーと違い、カプセルもいつも真ん中に置く(弾けている間は、そのときの形が真ん中に来るように)。
/// 上の帯は、使っている人のメニューバーの明るさ(暗いメニューバーなら暗い帯に白い絵)。
/// 上には今していることを短く出す(引っ張る・離す・タイマー・休憩)。
/// 「視差効果を減らす」がオンなら、数えている途中で止めておく。
struct ProPreview: View {
    /// ペイウォールで選んでいるもの(設定とは別)
    var preferences: Preferences
    var secondsStyle: MenuBarTime.SecondsStyle
    /// 見本を置く幅と、左右の余白(帯は余白の外まで伸ばす)
    var width: CGFloat
    var margin: CGFloat
    /// 使っている人のメニューバーが暗いか
    var darkMenuBar: Bool
    /// 「視差効果を減らす」を、システムの設定の代わりに決める(テストで動きを確かめるため)
    var reduceMotionOverride: Bool?
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    @State private var model = ProPreviewModel()

    var body: some View {
        let style = StatusIcon.Style(tuning: Tuning.shared, dark: darkMenuBar, water: chosenColors)
        let layout = model.layout(skin: preferences.skin, style: style, breakSeconds: breakSeconds,
                                  secondsStyle: secondsStyle, width: width)
        let k = layout.scale
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            let frame = model.frame(
                at: context.date,
                skin: preferences.skin,
                style: style,
                breakColors: breakColors,
                breakEnabled: preferences.breakEnabled,
                breakSeconds: breakSeconds,
                secondsStyle: secondsStyle,
                layout: layout,
                reduceMotion: reduceMotion
            )
            VStack(spacing: 6) {
                // 今していること(引っ張る・離す・タイマー・休憩)。待機中は出さない
                Text(frame.caption?.title ?? "Timer")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .opacity(frame.caption == nil ? 0 : 1)
                    .id(frame.caption)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: frame.caption)
                ZStack(alignment: .topLeading) {
                    // メニューバーの帯(メニューバーと同じ明るさ)
                    Rectangle()
                        .fill(Theme.base)
                        .environment(\.colorScheme, darkMenuBar ? .dark : .light)
                        .frame(width: width + margin * 2, height: layout.bar * k)
                        .offset(x: -margin)
                    if let image = frame.image {
                        let scaled = ProPreviewModel.scaled(image, by: k, tint: style.dark ? .white : .black)
                        // 右端を「真ん中 + 見せたい形の幅の半分」に置く(絵の中身は右寄せで描かれている)
                        Image(nsImage: scaled)
                            .position(x: (layout.origin.x + frame.anchorWidth / 2) * k - scaled.size.width / 2,
                                      y: layout.origin.y * k)
                    }
                    // 引っ張る形は、この見本と同じコマで描く(別の時計で描くと、見本が動かした形を取りこぼして一瞬で伸びて見える)
                    if frame.image == nil {
                        DragOverlayFrame(model: model.drag, date: model.overlayTime(context.date), showsLabel: false)
                            .frame(width: layout.canvas.width, height: layout.canvas.height)
                            .scaleEffect(k, anchor: .topLeading)
                            .allowsHitTesting(false)
                    }
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 20))
                        .foregroundStyle(.primary)
                        .position(x: frame.cursor.x * k + 9, y: frame.cursor.y * k + 12)
                        .opacity(frame.cursorOpacity)
                }
                .frame(width: width, height: layout.canvas.height * k, alignment: .topLeading)
            }
        }
        .accessibilityHidden(true)
    }

    private var breakSeconds: Int { preferences.breakMinutes * 60 }

    /// 選んでいる水の色
    private var chosenColors: Water.Colors {
        Water.colors(preset: preferences.colorPreset, customTop: preferences.customTop,
                     customBottom: preferences.customBottom, swapped: preferences.swapColors)
    }

    private var breakColors: Water.Colors {
        Water.colors(preset: preferences.breakColorPreset, customTop: preferences.customTop,
                     customBottom: preferences.customBottom, swapped: preferences.swapColors)
    }
}

/// 見本の進み具合。マスコットの描き方(走る動物は動きの続きを覚えている)と、引っ張る形の状態を持つ
final class ProPreviewModel {
    /// 引っ張る形(本物と同じもの)
    let drag = DragModel()
    private var painter: SkinPainter?
    private var painterSkin: Skin?
    private var start = Date()
    /// 前に描いた場面(場面が変わったときに描き方へ知らせる)
    private var lastStep: Step?
    private var lastText: String?
    /// 離してから、戻って数え始めるまでの秒(離したときに決まる)
    private var settle: TimeInterval?
    /// 離した時刻と、根元に届くまでの秒(本物の時間で)と、そこまでを描く速さ
    private var releaseDate: Date?
    private var impact: TimeInterval = 0
    private var returnSpeed: Double = 1
    /// 最後に引っ張る形を動かした時刻。同じコマで描き直すときは動かさない
    /// (見本は形を読んでから動かすので、動かすたびに描き直しが起き、止まらなくなる)
    private var lastMove: Date?

    /// 見本のタイマーの長さ(秒)
    static let timerSeconds = 4
    private static let idle: TimeInterval = 0.9
    /// 引っ張る時間(本物よりゆっくり)
    private static let pull: TimeInterval = 2.8
    private static let hold: TimeInterval = 0.6
    /// 引っ張る先: 下へ(メニューバーの大きさで)と、横へ(見本の幅の割合。左へ斜めに引っ張って幅を使う)
    private static let pullDown: CGFloat = 50
    private static let pullAcross: CGFloat = 0.36
    /// 離したあと根元に届くまでの速さ(本物の何倍か)。水のバネは本物だと一瞬で見えないので、見本ではゆっくりにする。
    /// 動物は本物でも道を駆け上がるのが見えるので、本物と同じ速さ。届いたあと(弾む・待つ)はどちらも本物と同じ
    private static let waterReturnSpeed: Double = 0.3
    private static let animalReturnSpeed: Double = 1
    /// 何倍まで大きく見せるか
    private static let maxScale: CGFloat = 1.75
    /// 休憩までのカウントダウンは、本物(10 秒)を速めて見せる
    private static let countdown: TimeInterval = 3.5
    private static let breakShown: TimeInterval = 2
    /// 休憩の色へ移る時間(メニューバーと同じ)
    private static let colorShift: TimeInterval = 0.9

    private enum Step: Equatable {
        case idle, pulling, returning, running, finishing, countdown, breakRunning, breakFinishing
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

    /// 見本の下に出す、今していることの名前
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
        settle = nil
        releaseDate = nil
        impact = 0
        returnSpeed = 1
        lastMove = nil
        lastStep = nil
        drag.isVisible = false
        drag.isDragging = false
    }

    /// 引っ張る形を描く時刻。離してから根元に届くまでは `returnSpeed` の速さ、届いたあとは本物と同じ速さ
    func overlayTime(_ date: Date) -> Date {
        guard let releaseDate, date > releaseDate else { return date }
        let elapsed = date.timeIntervalSince(releaseDate)
        let slowed = impact / returnSpeed
        let shown = elapsed < slowed ? elapsed * returnSpeed : impact + (elapsed - slowed)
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
        let scale = min(Self.maxScale, width / max(1, widest + 4))
        let bar = d + 6
        let canvas = CGSize(width: width / scale, height: bar + Self.pullDown + d * 1.6)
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
        let running = Double(Self.timerSeconds)
        let breakTimer = timer(Double(breakSeconds), of: Double(breakSeconds))
        var style = style
        let wave = StatusIcon.Wave(amplitude: reduceMotion ? 0 : 1, phase: reduceMotion ? 0 : CGFloat(t) * 7)
        func draw(_ phase: IconPhase, front: (remaining: Int, duration: Int)? = nil) -> NSImage {
            let frame = IconFrame(now: now, style: style, wave: wave, reduceMotion: reduceMotion, pop: Tuning.shared.pop,
                                  front: front)
            return painter.image(for: phase, frame: frame)
        }

        if reduceMotion {
            let remaining = running * 0.6
            let image = draw(.running(timer(remaining, of: running)))
            return Frame(image: image, anchorWidth: image.size.width, cursor: origin, cursorOpacity: 0, caption: .timer)
        }

        // 待機中 → 引っ張る
        let pullStart = Self.idle
        let releaseAt = pullStart + Self.pull + Self.hold
        if t < pullStart {
            enter(.idle, painter: painter)
            return Frame(image: draw(.idle), anchorWidth: d, cursor: origin, cursorOpacity: min(1, t / 0.3))
        }
        if t < releaseAt {
            if lastStep != .pulling {
                drag.reset(origin: origin, radius: d / 2, colors: style.water, animal: skin.animal,
                           ink: StatusIcon.inkColor(style), trailColor: StatusIcon.trailColor(style),
                           canvas: layout.canvas, maxDistance: 200)
                painter.pause()
            }
            enter(.pulling, painter: painter)
            // ゆっくり動き出して、ゆっくり止まる
            let p = min(1, (t - pullStart) / Self.pull)
            let u = CGFloat((1 - cos(p * .pi)) / 2)
            // 左下へ斜めに引っ張る(幅を使い、動物が向きを変えるのも見えるように)
            let cursor = CGPoint(x: origin.x - layout.canvas.width * Self.pullAcross * u, y: origin.y + Self.pullDown * u)
            if lastMove != now {
                drag.move(to: cursor, at: now)
                lastMove = now
            }
            return Frame(image: nil, cursor: cursor, cursorOpacity: 1, caption: .pull)
        }
        // 離す → 戻る
        if settle == nil {
            let landing = painter.revealKeep(style: style).map { min(0, d - $0) } ?? 0
            settle = drag.letGo(landing: landing, at: now)
            releaseDate = now
            impact = TimeInterval(drag.impactTime)
            returnSpeed = skin.animal == nil ? Self.waterReturnSpeed : Self.animalReturnSpeed
        }
        let runStart = releaseAt + impact / returnSpeed + ((settle ?? 0) - impact)
        let cursorOpacity = max(0, 1 - (t - releaseAt) / 0.25)
        if t < runStart {
            enter(.returning, painter: painter)
            return Frame(image: nil, cursor: drag.cursor, cursorOpacity: cursorOpacity, caption: .release)
        }

        // 数える → 弾ける →(休憩)
        let finishStart = runStart + running
        let countdownStart = finishStart + StatusIcon.finishDuration
        let breakStart = countdownStart + Self.countdown
        let breakFinishStart = breakStart + Self.breakShown
        let cycle = breakEnabled ? breakFinishStart + StatusIcon.finishDuration : countdownStart
        if t >= cycle {
            restart(at: now)
            return Frame(image: draw(.idle), anchorWidth: d, cursor: origin, cursorOpacity: 0)
        }

        let image: NSImage
        var anchorWidth: CGFloat?
        var caption = Caption.timer
        if t < finishStart {
            if lastStep != .running {
                drag.isVisible = false
                // 動物は走ったまま戻ってきたので、かがまずにそのまま走り続ける
                if let back = drag.animalReturn, back.landing != nil { painter.resume(phase: back.landingPhase) }
            }
            enter(.running, painter: painter)
            let remaining = running - (t - runStart)
            let capsule = timer(remaining, of: running)
            lastText = capsule.text
            var drawn = draw(.running(capsule), front: (Int(ceil(remaining)), Self.timerSeconds))
            // 丸からカプセルへ開く(メニューバーと同じく右端は動かない)
            let grow = (t - runStart) / StatusItemController.growDuration
            if grow < 1 {
                let u = CGFloat(1 - pow(1 - grow, 3))
                drawn = StatusIcon.revealed(drawn, width: d + (drawn.size.width - d) * u, style: style,
                                            keep: painter.revealKeep(style: style))
            }
            image = drawn
        } else if t < countdownStart {
            enter(.finishing, painter: painter)
            let next: IconPhase.Next = breakEnabled ? .countdown(breakTimer) : .idle
            let width = painter.size(for: timer(0, of: running), style: style).width
            let tf = t - finishStart
            image = draw(.finishing(t: tf, width: width, level: 0, next: next))
            // 弾けるまでは縮んでいくカプセル、弾けたあとは次に出るものを真ん中に
            if tf < StatusIcon.finishBurstEnd {
                anchorWidth = width
            } else {
                anchorWidth = breakEnabled ? draw(.countdown(t: 0, next: breakTimer)).size.width : d
            }
        } else if t < breakStart {
            enter(.countdown, painter: painter)
            caption = .rest
            style.water = Water.mix(style.water, breakColors, CGFloat(min(1, (t - countdownStart) / Self.colorShift)))
            let u = (t - countdownStart) / Self.countdown
            image = draw(.countdown(t: u * Double(FinishPromptController.breakCountdown), next: breakTimer))
        } else if t < breakFinishStart {
            enter(.breakRunning, painter: painter)
            caption = .rest
            style.water = breakColors
            let remaining = Double(breakSeconds) - (t - breakStart)
            let capsule = timer(remaining, of: Double(breakSeconds))
            lastText = capsule.text
            image = draw(.running(capsule), front: (Int(ceil(remaining)), breakSeconds))
        } else {
            enter(.breakFinishing, painter: painter)
            caption = .rest
            style.water = breakColors
            let width = painter.size(for: breakTimer, style: style).width
            let tf = t - breakFinishStart
            image = draw(.finishing(t: tf, width: width, level: 1, next: .idle))
            anchorWidth = tf < StatusIcon.finishBurstEnd ? width : d
        }
        return Frame(image: image, anchorWidth: anchorWidth ?? image.size.width, cursor: drag.cursor, cursorOpacity: 0,
                     caption: caption)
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
