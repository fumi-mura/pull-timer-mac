import AppKit

/// メニューバーの表示。水の入った丸とカプセルを、グラデーションで描く。
///
/// - 待機中: 水で満ちたまん丸
/// - 動いている間: 丸が横に伸びたカプセルに水が入っていて、残りの分だけ水位が下がる
/// - タイマーが複数あるとき: タイマー 1 つにつき 1 枚の波を重ね、後ろの波が手前の水の上に少しずつ顔を出す。
///   手前の水と数字は、一番早く終わるタイマー(カーソルを当てている間はそのタイマー)
enum StatusIcon {
    struct Running: Equatable {
        /// 手前のタイマーの残り時間
        var text: String
        /// 手前のタイマーの残りの割合(1 → 0)
        var level: CGFloat
        /// 動いているタイマーの数(= 波の数)
        var layers: Int
    }

    /// 水面の動き
    struct Wave {
        /// 細かい波の高さ(pt)
        var amplitude: CGFloat = 0
        var phase: CGFloat = 0
        /// 水面全体の傾き。カプセルの端での上下の幅(pt)
        var tilt: CGFloat = 0
        /// 注がれている途中の波の高さの割合(0 → 1)。新しく足したタイマーの波に使う
        var pour: CGFloat = 1
        static let still = Wave()
    }

    static func idle(diameter: CGFloat, dark: Bool) -> NSImage {
        NSImage(size: NSSize(width: diameter, height: diameter), flipped: false) { rect in
            fill(NSBezierPath(ovalIn: rect), with: Water.colors(0, dark: dark), in: rect, alpha: 1)
            return true
        }
    }

    static func size(for running: Running, diameter: CGFloat, fontSize: CGFloat) -> NSSize {
        let textWidth = attributed(running.text, fontSize: fontSize, color: .black).size().width
        return NSSize(width: max(diameter, ceil(textWidth + diameter * 0.9)), height: diameter)
    }

    static func running(_ running: Running, wave: Wave, diameter: CGFloat, fontSize: CGFloat, dark: Bool) -> NSImage {
        let size = size(for: running, diameter: diameter, fontSize: fontSize)
        return NSImage(size: size, flipped: false) { _ in
            draw(running, wave: wave, size: size, fontSize: fontSize, dark: dark)
            return true
        }
    }

    private static func draw(_ running: Running, wave: Wave, size: NSSize, fontSize: CGFloat, dark: Bool) {
        let rect = CGRect(origin: .zero, size: size)
        let capsule = NSBezierPath(roundedRect: rect, xRadius: size.height / 2, yRadius: size.height / 2)
        let colors = Water.colors(0, dark: dark)
        NSGraphicsContext.saveGraphicsState()
        capsule.addClip()

        Water.empty(0, dark: dark).setFill()
        rect.fill()

        let layers = max(running.layers, 1)
        // 一番早く終わるタイマーだけのときは、注がれる途中を手前の水に使う
        let frontRise = layers == 1 ? wave.pour : 1
        let frontTop = rect.height * min(max(running.level, 0), 1) * frontRise
        // 後ろの波が手前の水から顔を出す高さ
        let peek = rect.height * 0.16

        for k in stride(from: layers - 1, through: 1, by: -1) {
            // 一番後ろの波が、新しく足したタイマー
            let rise = k == layers - 1 ? wave.pour : 1
            let top = frontTop + peek * CGFloat(k) * rise
            let path = waterPath(top: top, in: rect, wave: wave, phaseOffset: CGFloat(k) * 2.1)
            fill(path, with: colors, in: rect, alpha: 0.42)
        }
        let front = waterPath(top: frontTop, in: rect, wave: wave, phaseOffset: 0)
        fill(front, with: colors, in: rect, alpha: 1)

        // 数字: 水の上では抜いた色、それ以外では濃い色
        let onEmpty = attributed(running.text, fontSize: fontSize, color: Water.textOnEmpty(dark: dark))
        let onWater = attributed(running.text, fontSize: fontSize, color: Water.textOnWater(dark: dark))
        let origin = textOrigin(onEmpty, in: rect)
        onEmpty.draw(at: origin)
        if !front.isEmpty {
            NSGraphicsContext.saveGraphicsState()
            front.addClip()
            onWater.draw(at: origin)
            NSGraphicsContext.restoreGraphicsState()
        }

        NSGraphicsContext.restoreGraphicsState()
    }

    /// 下から top の高さまでの水。水面は傾きと細かい波で動く。
    private static func waterPath(top: CGFloat, in rect: CGRect, wave: Wave, phaseOffset: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        guard top > 0.05 else { return path }
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        let steps = max(2, Int(rect.width / 1.2))
        for s in 0...steps {
            let x = rect.minX + rect.width * CGFloat(s) / CGFloat(steps)
            let tilt = wave.tilt * (x - rect.midX) / (rect.width / 2)
            let ripple = wave.amplitude * sin((x - rect.minX) / 3 + wave.phase + phaseOffset)
            let y = rect.minY + top + tilt + ripple
            path.line(to: CGPoint(x: x, y: min(max(y, rect.minY), rect.maxY + 2)))
        }
        path.line(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.close()
        return path
    }

    /// 上から下へのグラデーションで塗る。
    private static func fill(_ path: NSBezierPath, with colors: Water.Colors, in rect: CGRect, alpha: CGFloat) {
        guard !path.isEmpty, let gradient = NSGradient(starting: colors.top, ending: colors.bottom) else { return }
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        NSGraphicsContext.current?.cgContext.setAlpha(alpha)
        gradient.draw(from: CGPoint(x: rect.midX, y: rect.maxY), to: CGPoint(x: rect.midX, y: rect.minY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func textOrigin(_ text: NSAttributedString, in rect: CGRect) -> CGPoint {
        let font = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let size = text.size()
        let baseline = rect.minY + (rect.height - (font?.capHeight ?? size.height)) / 2
        return CGPoint(x: rect.minX + (rect.width - size.width) / 2, y: baseline + (font?.descender ?? 0))
    }

    private static func attributed(_ text: String, fontSize: CGFloat, color: NSColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: Fonts.roundedDigits(size: fontSize, weight: .semibold),
            .foregroundColor: color,
        ])
    }
}
