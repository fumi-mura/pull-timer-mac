import AppKit

/// メニューバーの表示。システムがメニューバーの色で塗るテンプレート画像として描く。
///
/// - 待機中: まん丸
/// - 動いている間: 丸が横に伸びたカプセルの中に残り時間。残りの分だけ濃く塗られ、時間とともに右から薄くなる。
///   ほかにも動いているタイマーがあれば、その数だけ小さな丸がカプセルの右端にくっつく(最大 3 つ)。
enum StatusIcon {
    struct Running: Equatable {
        var text: String
        /// 残りの割合(1 → 0)
        var remainingRatio: CGFloat
        /// 先頭のタイマー以外に動いている数
        var others: Int
    }

    static func idle(diameter: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: diameter, height: diameter), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// カプセルの幅(小さな丸を除く)。左端の半円の中心を出すのに使う。
    static func capsuleWidth(for running: Running, diameter: CGFloat, fontSize: CGFloat) -> CGFloat {
        let textWidth = attributed(running.text, fontSize: fontSize).size().width
        return max(diameter, ceil(textWidth + diameter * 0.9))
    }

    static func running(_ running: Running, diameter: CGFloat, fontSize: CGFloat) -> NSImage {
        let text = attributed(running.text, fontSize: fontSize)
        let capsuleWidth = capsuleWidth(for: running, diameter: diameter, fontSize: fontSize)
        let drop = diameter * 0.42
        let others = min(running.others, 3)
        let dropCenters: [CGFloat] = (0..<others).map { capsuleWidth + drop * 0.25 + CGFloat($0) * drop * 0.85 }
        let width = ceil((dropCenters.last.map { $0 + drop / 2 } ?? capsuleWidth) + 0.5)

        let image = NSImage(size: NSSize(width: width, height: diameter), flipped: false) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            let capsuleRect = CGRect(x: 0, y: 0, width: capsuleWidth, height: diameter)
            let capsule = NSBezierPath(roundedRect: capsuleRect, xRadius: diameter / 2, yRadius: diameter / 2)
            let filledWidth = capsuleWidth * min(max(running.remainingRatio, 0), 1)
            let filledRect = CGRect(x: 0, y: 0, width: filledWidth, height: diameter)
            let fadedRect = CGRect(x: filledWidth, y: 0, width: capsuleWidth - filledWidth, height: diameter)

            let font = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
            let textSize = text.size()
            let baseline = (diameter - (font?.capHeight ?? textSize.height)) / 2
            let textOrigin = CGPoint(
                x: (capsuleWidth - textSize.width) / 2,
                y: baseline + (font?.descender ?? 0)
            )

            cg.saveGState()
            capsule.addClip()
            // 経過した分は薄く、残りの分は濃く
            NSColor.black.withAlphaComponent(0.3).setFill()
            capsuleRect.fill()
            NSColor.black.setFill()
            filledRect.fill()
            // 濃い所では文字を抜き、薄い所では文字を濃く描く
            cg.saveGState()
            cg.clip(to: fadedRect)
            text.draw(at: textOrigin)
            cg.restoreGState()
            cg.saveGState()
            cg.clip(to: filledRect)
            cg.setBlendMode(.destinationOut)
            text.draw(at: textOrigin)
            cg.restoreGState()
            cg.restoreGState()

            NSColor.black.setFill()
            for x in dropCenters {
                NSBezierPath(ovalIn: CGRect(x: x - drop / 2, y: diameter / 2 - drop / 2, width: drop, height: drop)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func attributed(_ text: String, fontSize: CGFloat) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: Fonts.roundedDigits(size: fontSize, weight: .semibold),
            .foregroundColor: NSColor.black,
        ])
    }
}
