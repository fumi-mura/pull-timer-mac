import AppKit
import SwiftUI

/// ペイウォールの見本: 選んでいる Pro の見た目(水の色・マスコット・休憩)で、メニューバーの動きをくり返す。
/// 絵はメニューバーと同じ描き方(`SkinPainter`)をそのまま使うので、メニューバーの絵を直せば見本も同じになる。
/// 本物の設定やタイマーには触れない(買っていなければ、選んだものは見本にだけ出る)。
///
/// 一周: 待機中 → カプセルが開いて数える → 終わって弾ける →(休憩がオンなら)休憩までのカウントダウン → 休憩 → 終わって弾ける
/// 「視差効果を減らす」がオンなら、数えている途中で止めておく。
struct ProPreview: View {
    var preferences: Preferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var model = ProPreviewModel()

    /// メニューバーの何倍で見せるか
    static let scale: CGFloat = 2

    var body: some View {
        let style = StatusIcon.Style(tuning: Tuning.shared, dark: colorScheme == .dark, water: chosenColors)
        let width = model.maxWidth(skin: preferences.skin, style: style, breakSeconds: breakSeconds, secondsStyle: preferences.secondsStyle)
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            let image = model.image(
                at: context.date,
                skin: preferences.skin,
                style: style,
                breakColors: Water.colors(preset: preferences.breakColorPreset),
                breakEnabled: preferences.breakEnabled,
                breakSeconds: breakSeconds,
                secondsStyle: preferences.secondsStyle,
                reduceMotion: reduceMotion
            )
            Image(nsImage: image)
                .frame(width: width * Self.scale, alignment: .trailing)
        }
        .frame(height: (style.diameter + 8) * Self.scale)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private var breakSeconds: Int { preferences.breakMinutes * 60 }

    /// 選んでいる水の色(買っていなくても、選んだ色で見せる)
    private var chosenColors: Water.Colors {
        Water.colors(preset: preferences.colorPreset, customTop: preferences.customTop,
                     customBottom: preferences.customBottom, swapped: preferences.swapColors)
    }
}

/// 見本の進み具合と、マスコットの描き方(走る動物は描き方が動きの続きを覚えている)
final class ProPreviewModel {
    private var painter: SkinPainter?
    private var painterSkin: Skin?
    private var start = Date()
    /// 前に描いた場面(場面が変わったときに描き方へ知らせる)
    private var lastStep: Step?
    private var lastText: String?

    /// 見本のタイマーの長さ(秒)
    static let timerSeconds = 4
    private static let idle: TimeInterval = 0.8
    private static let open: TimeInterval = 0.35
    /// 休憩までのカウントダウンは、本物(10 秒)を速めて見せる
    private static let countdown: TimeInterval = 3.5
    private static let breakShown: TimeInterval = 2
    /// 休憩の色へ移る時間(メニューバーと同じ)
    private static let colorShift: TimeInterval = 0.9

    private enum Step: Equatable {
        case idle, running, finishing, countdown, breakRunning, breakFinishing
    }

    private func painter(for skin: Skin) -> SkinPainter {
        if let painter, painterSkin == skin { return painter }
        let made = skin.makePainter()
        painter = made
        painterSkin = skin
        lastStep = nil
        return made
    }

    /// いちばん広い絵の幅(メニューバーと同じく右端をそろえ、左へ伸び縮みさせる)
    func maxWidth(skin: Skin, style: StatusIcon.Style, breakSeconds: Int, secondsStyle: MenuBarTime.SecondsStyle) -> CGFloat {
        let painter = painter(for: skin)
        let timer = StatusIcon.Running(text: MenuBarTime.text(Self.timerSeconds, style: secondsStyle), level: 1, layers: 1)
        let rest = StatusIcon.Running(text: MenuBarTime.text(breakSeconds, style: secondsStyle), level: 1, layers: 1)
        let count = StatusIcon.Running(text: "\(FinishPromptController.breakCountdown)", level: 1, layers: 1)
        return [timer, rest, count].map { painter.size(for: $0, style: style).width }.max() ?? style.diameter
    }

    func image(at now: Date, skin: Skin, style: StatusIcon.Style, breakColors: Water.Colors, breakEnabled: Bool,
               breakSeconds: Int, secondsStyle: MenuBarTime.SecondsStyle, reduceMotion: Bool) -> NSImage {
        let painter = painter(for: skin)
        let running = Double(Self.timerSeconds)
        let finish = StatusIcon.finishDuration
        // 場面の切れ目(始まる時刻)
        let runStart = Self.idle
        let finishStart = runStart + running
        let countdownStart = finishStart + finish
        let breakStart = countdownStart + Self.countdown
        let breakFinishStart = breakStart + Self.breakShown
        let cycle = breakEnabled ? breakFinishStart + finish : countdownStart

        var t = now.timeIntervalSince(start)
        if t >= cycle || t < 0 {
            start = now
            t = 0
        }
        if reduceMotion { t = runStart + running * 0.4 }

        func timer(_ remaining: Double, of total: Double, _ seconds: Int) -> StatusIcon.Running {
            StatusIcon.Running(text: MenuBarTime.text(seconds, style: secondsStyle),
                               level: CGFloat(max(0, remaining) / total), layers: 1)
        }
        let breakTimer = StatusIcon.Running(text: MenuBarTime.text(breakSeconds, style: secondsStyle), level: 1, layers: 1)
        let wave = StatusIcon.Wave(amplitude: reduceMotion ? 0 : 1, phase: reduceMotion ? 0 : CGFloat(t) * 7)

        var style = style
        let step: Step
        let phase: IconPhase
        var front: (remaining: Int, duration: Int)?
        if t < runStart {
            step = .idle
            phase = .idle
        } else if t < finishStart {
            step = .running
            let remaining = running - (t - runStart)
            let shown = Int(ceil(remaining))
            phase = .running(timer(remaining, of: running, shown))
            front = (shown, Self.timerSeconds)
        } else if t < countdownStart {
            step = .finishing
            let next: IconPhase.Next = breakEnabled ? .countdown(breakTimer) : .idle
            phase = .finishing(t: t - finishStart, width: painter.size(for: timer(0, of: running, 0), style: style).width,
                               level: 0, next: next)
        } else if t < breakStart {
            step = .countdown
            let u = (t - countdownStart) / Self.countdown
            style.water = Water.mix(style.water, breakColors, CGFloat(min(1, (t - countdownStart) / Self.colorShift)))
            phase = .countdown(t: u * Double(FinishPromptController.breakCountdown), next: breakTimer)
        } else if t < breakFinishStart {
            step = .breakRunning
            style.water = breakColors
            let elapsed = t - breakStart
            let remaining = Double(breakSeconds) - elapsed
            phase = .running(timer(remaining, of: Double(breakSeconds), Int(ceil(remaining))))
            front = (Int(ceil(remaining)), breakSeconds)
        } else {
            step = .breakFinishing
            style.water = breakColors
            phase = .finishing(t: t - breakFinishStart, width: painter.size(for: breakTimer, style: style).width,
                               level: 1, next: .idle)
        }

        if step != lastStep {
            if step == .finishing || step == .breakFinishing { painter.didFinish(text: lastText) }
            lastStep = step
        }
        if case .running(let r) = phase { lastText = r.text }

        let frame = IconFrame(now: now, style: style, wave: wave, reduceMotion: reduceMotion, pop: Tuning.shared.pop, front: front)
        var image = painter.image(for: phase, frame: frame)
        // 待機中の丸からカプセルが開く(メニューバーと同じく右端は動かない)
        if step == .running, t - runStart < Self.open, !reduceMotion {
            let u = CGFloat(1 - pow(1 - (t - runStart) / Self.open, 3))
            image = StatusIcon.revealed(image, width: style.diameter + (image.size.width - style.diameter) * u, style: style,
                                        keep: painter.revealKeep(style: style))
        }
        return Self.scaled(image, by: ProPreview.scale, tint: style.dark ? .white : .black)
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
