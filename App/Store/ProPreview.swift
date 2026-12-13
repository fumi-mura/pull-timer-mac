import AppKit
import SwiftUI

/// ペイウォールの見本: 選んでいる Pro の見た目(水の色・マスコット・休憩)で、引っ張ってタイマーを始めるところから
/// 終わるまでをくり返す。絵はメニューバーと同じ描き方(`SkinPainter`)、引っ張る形はメニューバーから引っ張ったときと同じ
/// `DragModel` と `DragOverlayView` をそのまま使うので、本物を直せば見本も同じになる。本物の設定やタイマーには触れない。
///
/// 一周: 待機中 → 引っ張って離す → 戻ってカプセルが開き、数える → 終わって弾ける
/// →(休憩がオンなら)休憩までのカウントダウン → 休憩 → 終わって弾ける。
/// アイコンは見本の真ん中に置き、メニューバーと同じくカプセルは右端を動かさずに左へ伸びる。
/// 「視差効果を減らす」がオンなら、数えている途中で止めておく。
struct ProPreview: View {
    /// ペイウォールで選んでいるもの(設定とは別)
    var preferences: Preferences
    var secondsStyle: MenuBarTime.SecondsStyle
    /// 見本を置く幅
    var width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var model = ProPreviewModel()

    var body: some View {
        // パネルはメニューバーと同じ明るさにしてあるので、白黒の絵もメニューバーと同じ色になる
        let style = StatusIcon.Style(tuning: Tuning.shared, dark: colorScheme == .dark, water: chosenColors)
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
            ZStack(alignment: .topLeading) {
                if let image = frame.image {
                    let scaled = ProPreviewModel.scaled(image, by: k, tint: style.dark ? .white : .black)
                    // メニューバーと同じく右端をそろえる(待機中の丸が真ん中に来る)
                    Image(nsImage: scaled)
                        .position(x: layout.right * k - scaled.size.width / 2, y: layout.origin.y * k)
                }
                DragOverlayView(model: model.drag, showsLabel: false)
                    .frame(width: layout.canvas.width, height: layout.canvas.height)
                    .scaleEffect(k, anchor: .topLeading)
                Image(systemName: "cursorarrow")
                    .font(.system(size: 20))
                    .foregroundStyle(.primary)
                    .position(x: frame.cursor.x * k + 9, y: frame.cursor.y * k + 12)
                    .opacity(frame.cursorOpacity)
            }
            .frame(width: width, height: layout.canvas.height * k, alignment: .topLeading)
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

    /// 見本のタイマーの長さ(秒)
    static let timerSeconds = 4
    private static let idle: TimeInterval = 0.8
    private static let pull: TimeInterval = 0.9
    private static let hold: TimeInterval = 0.3
    /// 引っ張る長さ(メニューバーの大きさで)
    private static let reach: CGFloat = 36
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
        /// 待機中の丸の中心と、メニューバーの絵の右端
        var origin: CGPoint
        var right: CGFloat
    }

    struct Frame {
        /// メニューバーの絵(引っ張っている間は nil。本物と同じく、引っ張る形が丸ごと描く)
        var image: NSImage?
        var cursor: CGPoint
        var cursorOpacity: Double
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
        lastStep = nil
        drag.isVisible = false
        drag.isDragging = false
    }

    /// 大きさと置き場所。いちばん広い絵が左にはみ出さない大きさにする(2 倍まで)
    func layout(skin: Skin, style: StatusIcon.Style, breakSeconds: Int, secondsStyle: MenuBarTime.SecondsStyle,
                width: CGFloat) -> Layout {
        let painter = painter(for: skin)
        let timer = StatusIcon.Running(text: MenuBarTime.text(Self.timerSeconds, style: secondsStyle), level: 1, layers: 1)
        let rest = StatusIcon.Running(text: MenuBarTime.text(breakSeconds, style: secondsStyle), level: 1, layers: 1)
        let count = StatusIcon.Running(text: "\(FinishPromptController.breakCountdown)", level: 1, layers: 1)
        let widest = [timer, rest, count].map { painter.size(for: $0, style: style).width }.max() ?? style.diameter
        let d = style.diameter
        // 丸の中心は真ん中。カプセルは丸の右端から左へ widest だけ伸びる
        let scale = min(2, width / 2 / max(1, widest - d / 2 + 2))
        let top: CGFloat = 4
        let canvas = CGSize(width: width / scale, height: top + d + Self.reach + d * 1.9)
        let origin = CGPoint(x: canvas.width / 2, y: top + d / 2)
        return Layout(scale: scale, canvas: canvas, origin: origin, right: origin.x + d / 2)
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
            return Frame(image: draw(.running(timer(remaining, of: running))), cursor: origin, cursorOpacity: 0)
        }

        // 待機中 → 引っ張る
        let pullStart = Self.idle
        let releaseAt = pullStart + Self.pull + Self.hold
        if t < pullStart {
            enter(.idle, painter: painter)
            return Frame(image: draw(.idle), cursor: origin, cursorOpacity: min(1, t / 0.3))
        }
        if t < releaseAt {
            if lastStep != .pulling {
                drag.reset(origin: origin, radius: d / 2, colors: style.water, animal: skin.animal,
                           ink: StatusIcon.inkColor(style), trailColor: StatusIcon.trailColor(style),
                           canvas: layout.canvas, maxDistance: 200)
                painter.pause()
            }
            enter(.pulling, painter: painter)
            let u = Easing.smooth(min(1, (t - pullStart) / Self.pull))
            // 少し斜めに引っ張る(動物が向きを変えるのが見えるように)
            let cursor = CGPoint(x: origin.x - 12 * u, y: origin.y + Self.reach * u)
            drag.move(to: cursor, at: now)
            return Frame(image: nil, cursor: cursor, cursorOpacity: 1)
        }
        // 離す → 戻る
        if settle == nil {
            let landing = painter.revealKeep(style: style).map { min(0, d - $0) } ?? 0
            settle = drag.letGo(landing: landing, at: now)
        }
        let runStart = releaseAt + (settle ?? 0)
        let cursorOpacity = max(0, 1 - (t - releaseAt) / 0.25)
        if t < runStart {
            enter(.returning, painter: painter)
            return Frame(image: nil, cursor: drag.cursor, cursorOpacity: cursorOpacity)
        }

        // 数える → 弾ける →(休憩)
        let finishStart = runStart + running
        let countdownStart = finishStart + StatusIcon.finishDuration
        let breakStart = countdownStart + Self.countdown
        let breakFinishStart = breakStart + Self.breakShown
        let cycle = breakEnabled ? breakFinishStart + StatusIcon.finishDuration : countdownStart
        if t >= cycle {
            restart(at: now)
            return Frame(image: draw(.idle), cursor: origin, cursorOpacity: 0)
        }

        let image: NSImage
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
            image = draw(.finishing(t: t - finishStart, width: painter.size(for: timer(0, of: running), style: style).width,
                                    level: 0, next: next))
        } else if t < breakStart {
            enter(.countdown, painter: painter)
            style.water = Water.mix(style.water, breakColors, CGFloat(min(1, (t - countdownStart) / Self.colorShift)))
            let u = (t - countdownStart) / Self.countdown
            image = draw(.countdown(t: u * Double(FinishPromptController.breakCountdown), next: breakTimer))
        } else if t < breakFinishStart {
            enter(.breakRunning, painter: painter)
            style.water = breakColors
            let remaining = Double(breakSeconds) - (t - breakStart)
            let capsule = timer(remaining, of: Double(breakSeconds))
            lastText = capsule.text
            image = draw(.running(capsule), front: (Int(ceil(remaining)), breakSeconds))
        } else {
            enter(.breakFinishing, painter: painter)
            style.water = breakColors
            image = draw(.finishing(t: t - breakFinishStart, width: painter.size(for: breakTimer, style: style).width,
                                    level: 1, next: .idle))
        }
        return Frame(image: image, cursor: drag.cursor, cursorOpacity: 0)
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
