import AppKit

/// メニューバーの表示。水の入った丸とカプセルを、グラデーションで描く。
///
/// - 待機中: 水で満ちたまん丸
/// - 動いている間: 丸が横に伸びたカプセルに水が入っていて、残り時間の分だけ水位が下がる。数字は一番早く終わるタイマー。
/// - 複数のタイマー(試作では 2 通りを切り替えて比べる)
///   - 色分け: 水を縦に分けて、タイマーごとに色を変える。水位は一番早く終わるタイマー
///   - 水位: 水を仕切って、仕切りごとにそのタイマーの水位を出す
enum StatusIcon {
    enum MultiStyle: String, CaseIterable {
        case colorSplit
        case waterLevel
    }

    struct Running: Equatable {
        var text: String
        /// 終わるのが早い順の、残りの割合(1 → 0)
        var levels: [CGFloat]
    }

    /// 水面の揺れ
    struct Wave {
        var amplitude: CGFloat = 0
        var phase: CGFloat = 0
        static let still = Wave()
    }

    static func idle(diameter: CGFloat, dark: Bool) -> NSImage {
        NSImage(size: NSSize(width: diameter, height: diameter), flipped: false) { rect in
            fill(NSBezierPath(ovalIn: rect), with: Water.colors(0, dark: dark), in: rect)
            return true
        }
    }

    static func size(for running: Running, diameter: CGFloat, fontSize: CGFloat) -> NSSize {
        let textWidth = attributed(running.text, fontSize: fontSize, color: .black).size().width
        let width = max(diameter, ceil(textWidth + diameter * 0.9), CGFloat(running.levels.count) * 9)
        return NSSize(width: width, height: diameter)
    }

    static func running(
        _ running: Running,
        style: MultiStyle,
        wave: Wave,
        diameter: CGFloat,
        fontSize: CGFloat,
        dark: Bool
    ) -> NSImage {
        let size = size(for: running, diameter: diameter, fontSize: fontSize)
        return NSImage(size: size, flipped: false) { _ in
            draw(running, style: style, wave: wave, size: size, fontSize: fontSize, dark: dark)
            return true
        }
    }

    private static func draw(
        _ running: Running,
        style: MultiStyle,
        wave: Wave,
        size: NSSize,
        fontSize: CGFloat,
        dark: Bool
    ) {
        let rect = CGRect(origin: .zero, size: size)
        let capsule = NSBezierPath(roundedRect: rect, xRadius: size.height / 2, yRadius: size.height / 2)
        let count = max(running.levels.count, 1)
        NSGraphicsContext.saveGraphicsState()
        capsule.addClip()

        // 区切りごとの範囲と、水の形
        let water = NSBezierPath()
        switch style {
        case .colorSplit:
            // 空の所も含めて、タイマーごとに色を分ける。水位は一番早く終わるタイマー
            let level = running.levels.first ?? 0
            for i in 0..<count {
                let segment = segmentRect(i, count: count, in: rect, gap: 0)
                Water.empty(i, dark: dark).setFill()
                segment.fill()
                let part = waterPath(in: segment, level: level, wave: wave, phaseOffset: 0, total: rect)
                fill(part, with: Water.colors(i, dark: dark), in: rect)
                water.append(part)
            }
        case .waterLevel:
            // 空の所は 1 色。水だけを仕切り、仕切りごとにそのタイマーの水位
            Water.empty(0, dark: dark).setFill()
            rect.fill()
            for i in 0..<count {
                let segment = segmentRect(i, count: count, in: rect, gap: 1)
                let level = i < running.levels.count ? running.levels[i] : 0
                let part = waterPath(in: segment, level: level, wave: wave, phaseOffset: CGFloat(i) * 1.9, total: rect)
                fill(part, with: Water.colors(0, dark: dark), in: rect)
                water.append(part)
            }
        }

        // 数字: 空の所では濃い色、水の上では抜いた色
        let onEmpty = attributed(running.text, fontSize: fontSize, color: Water.textOnEmpty(dark: dark))
        let onWater = attributed(running.text, fontSize: fontSize, color: Water.textOnWater(dark: dark))
        let origin = textOrigin(onEmpty, fontSize: fontSize, in: rect)
        onEmpty.draw(at: origin)
        NSGraphicsContext.saveGraphicsState()
        water.addClip()
        onWater.draw(at: origin)
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.restoreGraphicsState()
    }

    private static func segmentRect(_ i: Int, count: Int, in rect: CGRect, gap: CGFloat) -> CGRect {
        let width = (rect.width - gap * CGFloat(count - 1)) / CGFloat(count)
        return CGRect(x: rect.minX + CGFloat(i) * (width + gap), y: rect.minY, width: width, height: rect.height)
    }

    /// 区切りの中の水。水面は少し波打てる。
    private static func waterPath(in segment: CGRect, level: CGFloat, wave: Wave, phaseOffset: CGFloat, total: CGRect) -> NSBezierPath {
        let level = min(max(level, 0), 1)
        let path = NSBezierPath()
        guard level > 0 else { return path }
        let surface = segment.minY + segment.height * level
        path.move(to: CGPoint(x: segment.minX, y: segment.minY))
        let steps = max(2, Int(segment.width / 1.5))
        for s in 0...steps {
            let x = segment.minX + segment.width * CGFloat(s) / CGFloat(steps)
            // 端が丸い所でも水面が見えるよう、全体の幅に対する位置で波を決める
            let y = surface + wave.amplitude * sin((x - total.minX) / 3 + wave.phase + phaseOffset)
            path.line(to: CGPoint(x: x, y: min(max(y, segment.minY), segment.maxY)))
        }
        path.line(to: CGPoint(x: segment.maxX, y: segment.minY))
        path.close()
        return path
    }

    /// 上から下へのグラデーションで塗る。グラデーションは全体の高さに合わせ、区切りがあっても色がそろう。
    private static func fill(_ path: NSBezierPath, with colors: Water.Colors, in rect: CGRect) {
        guard !path.isEmpty, let gradient = NSGradient(starting: colors.top, ending: colors.bottom) else { return }
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        gradient.draw(from: CGPoint(x: rect.midX, y: rect.maxY), to: CGPoint(x: rect.midX, y: rect.minY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func textOrigin(_ text: NSAttributedString, fontSize: CGFloat, in rect: CGRect) -> CGPoint {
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
