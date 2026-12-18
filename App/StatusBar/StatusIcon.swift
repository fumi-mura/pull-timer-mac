import AppKit

/// メニューバーの表示。水の入った丸とカプセルを、グラデーションで描く。
///
/// - 入れ物: 外側に細い縁(ガラスの器)があり、水はその内側に入る。水が減った所は透明
/// - 待機中: ほかのアプリと同じ白黒のアイコン(テンプレート画像。色はシステムが決める)。
///   使っていないときに色があるとメニューバーのノイズになるので、水の色は引っ張ったときに初めて付く
/// - 動いている間: 丸が横に伸びたカプセルに水が入っていて、残りの分だけ水位が下がる。数字はいつも白
/// - タイマーが複数あるとき: タイマー 1 つにつき 1 枚の波を重ね、後ろの波が手前の水の上に少しずつ顔を出す。
///   手前の水と数字は、一番早く終わるタイマー
/// - 終わったとき: カプセルが丸くなって弾け、しずくが散ってから、次の表示が戻る(`StatusIcon+Finish`)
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

    /// 縁と水の見た目
    struct Style {
        var diameter: CGFloat
        var fontSize: CGFloat
        var dark: Bool
        /// 明るいメニューバーでも縁を白にするか(オフなら水の色の縁)
        var whiteRim: Bool

        /// 縁の太さ(0 なら縁なし)
        var rimWidth: CGFloat = 1
        /// 縁と水のすき間
        var rimGap: CGFloat = 0.75
        /// 水の色。ふだんは選んだ色、休憩の間は休憩の色(切り替わるときは混ぜた色)
        var water: Water.Colors = Water.standardColors
        /// 器の角の丸み。角の半径の、直径に対する割合(0.5 で丸とカプセル、0 で四角)
        var corner: CGFloat = 0.5
        var waterInset: CGFloat { rimWidth > 0 ? rimWidth + rimGap : 0 }

        var rimColor: NSColor {
            if dark || whiteRim { return NSColor.white.withAlphaComponent(dark ? 0.88 : 1) }
            return water.bottom.withAlphaComponent(0.85)
        }
    }

    // MARK: - 待機中

    static func idle(_ style: Style) -> NSImage {
        let d = style.diameter
        let image = NSImage(size: NSSize(width: d, height: d), flipped: false) { rect in
            drawGlyph(center: CGPoint(x: rect.midX, y: rect.midY), radius: d / 2, color: .black, corner: style.corner)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// 待機中の白黒の形: 器の縁と、7 分目ほどの水。水面は少しだけ波打つ
    static func drawGlyph(center: CGPoint, radius: CGFloat, color: NSColor, corner: CGFloat = 0.5) {
        guard radius > 0.2 else { return }
        let r = radius * 0.9
        let line = max(0.6, r * 0.13)
        color.setStroke()
        color.setFill()
        let ring = containerPath(CGRect(x: center.x - r + line / 2, y: center.y - r + line / 2, width: (r - line / 2) * 2, height: (r - line / 2) * 2),
                                 diameter: radius * 2, corner: corner)
        ring.lineWidth = line
        ring.stroke()
        let inner = r - line - max(0.5, r * 0.13)
        guard inner > 0 else { return }
        let innerRect = CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2)
        NSGraphicsContext.saveGraphicsState()
        containerPath(innerRect, diameter: radius * 2, corner: corner).addClip()
        let surfaceY = center.y - inner + inner * 2 * 0.62
        let wave = NSBezierPath()
        wave.move(to: CGPoint(x: innerRect.minX, y: innerRect.minY))
        let steps = 16
        for i in 0...steps {
            let x = innerRect.minX + innerRect.width * CGFloat(i) / CGFloat(steps)
            let y = surfaceY + inner * 0.13 * sin(CGFloat(i) / CGFloat(steps) * .pi * 2)
            wave.line(to: CGPoint(x: x, y: y))
        }
        wave.line(to: CGPoint(x: innerRect.maxX, y: innerRect.minY))
        wave.close()
        wave.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - 動いている間

    static func size(for running: Running, style: Style) -> NSSize {
        let textWidth = attributed(running.text, fontSize: style.fontSize).size().width
        let d = style.diameter
        return NSSize(width: max(d, ceil(textWidth + d * 0.9)), height: d)
    }

    static func running(_ running: Running, wave: Wave, style: Style) -> NSImage {
        let size = size(for: running, style: style)
        return NSImage(size: size, flipped: false) { _ in
            drawCapsule(running, wave: wave, in: CGRect(origin: .zero, size: size), style: style)
            return true
        }
    }

    static func drawCapsule(_ running: Running, wave: Wave, in rect: CGRect, style: Style, textAlpha: CGFloat = 1) {
        let inner = rect.insetBy(dx: style.waterInset, dy: style.waterInset)
        let colors = style.water

        NSGraphicsContext.saveGraphicsState()
        capsulePath(inner, style: style).addClip()
        drawWater(running, wave: wave, in: inner, style: style)
        NSGraphicsContext.restoreGraphicsState()

        stroke(capsulePath(rect.insetBy(dx: style.rimWidth / 2, dy: style.rimWidth / 2), style: style), style: style)

        guard textAlpha > 0.01 else { return }
        drawLabel(running.text, in: rect, fontSize: style.fontSize, colors: colors, style: style, alpha: textAlpha)
    }

    /// 数字はいつも白。淡い水や透明な所でも読めるよう、水の色を深くした影を敷く(濃さは調整できる)。
    /// scale で中心から拡大する(カウントダウンの数字が弾むとき)
    /// カプセルの中の水: 残りの割合の高さの水面に、タイマーの数だけ波を重ねる(後ろの波が少しずつ顔を出す)。
    /// 水面には細いきらめき。呼ぶ側でカプセルの内側に切り抜いておく。
    /// 一番高い水の形を返す(水に重なる動物の縁取りに使う)
    @discardableResult
    static func drawWater(_ running: Running, wave: Wave, in inner: CGRect, style: Style) -> NSBezierPath {
        let colors = style.water
        let layers = max(running.layers, 1)
        // 一番早く終わるタイマーだけのときは、注がれる途中を手前の水に使う
        let frontRise = layers == 1 ? wave.pour : 1
        let frontTop = inner.height * min(max(running.level, 0), 1) * frontRise
        // 後ろの波が手前の水から顔を出す高さ
        let peek = inner.height * 0.17
        var highest: NSBezierPath?
        for k in stride(from: layers - 1, through: 1, by: -1) {
            // 一番後ろの波が、新しく足したタイマー
            let rise = k == layers - 1 ? wave.pour : 1
            let top = frontTop + peek * CGFloat(k) * rise
            let path = waterPath(top: top, in: inner, wave: wave, phaseOffset: CGFloat(k) * 2.1)
            fill(path, with: colors, in: inner, alpha: 0.42)
            if highest == nil { highest = path }
        }
        let front = waterPath(top: frontTop, in: inner, wave: wave, phaseOffset: 0)
        fill(front, with: colors, in: inner, alpha: 1)
        // 水面のきらめき: 水面に沿った細い白い線
        if Tuning.shared.surfaceShine > 0, frontTop > 0.5, frontTop < inner.height - 0.5 {
            let line = surfacePath(top: frontTop, in: inner, wave: wave, phaseOffset: 0)
            line.lineWidth = 0.8
            NSColor.white.withAlphaComponent(Tuning.shared.surfaceShine).setStroke()
            line.stroke()
        }
        return highest ?? front
    }

    static func drawLabel(
        _ string: String,
        in rect: CGRect,
        fontSize: CGFloat,
        colors: Water.Colors,
        style: Style,
        alpha: CGFloat,
        scale: CGFloat = 1
    ) {
        let text = attributed(string, fontSize: fontSize)
        let strength = Tuning.shared.textShadow
        let shadow = NSShadow()
        // ぼかしは小さく、輪郭のはっきりした影にする
        shadow.shadowBlurRadius = Tuning.shared.textShadowBlur
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        let shadowBase = style.dark ? NSColor.black : (colors.bottom.blended(withFraction: 0.45, of: .black) ?? colors.bottom)
        shadow.shadowColor = shadowBase.withAlphaComponent(min(1, (style.dark ? 0.6 : 0.75) * strength))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(alpha)
        if scale != 1 {
            let transform = NSAffineTransform()
            transform.translateX(by: rect.midX, yBy: rect.midY)
            transform.scale(by: scale)
            transform.translateX(by: -rect.midX, yBy: -rect.midY)
            transform.concat()
        }
        if strength > 0 { shadow.set() }
        let origin = textOrigin(text, in: rect)
        text.draw(at: origin)
        // 強めにしたいときは、もう一度重ねて影を濃くする
        if strength > 1 { text.draw(at: origin) }
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - 休憩までのカウントダウン

    /// 休憩が始まるまでの数秒。弾けたあと、休憩が始まってから出すカプセルと同じ幅の器がぷるんと戻り、
    /// 水が注がれていくあいだに白い数字が 1 秒ごとに弾んで数える(切り替わるたびに内側に波紋)。
    /// 満ちたところで数字が next の文字に変わり、そのまま next の表示につながる(幅は変わらない)。
    /// - Parameters:
    ///   - elapsed: 数え始めてからの秒数
    ///   - total: 数える秒数
    ///   - next: 数え終わったあとにメニューバーに出すもの(ふつうは休憩。ほかのタイマーの方が早く終わるならそれ)
    ///   - animated: オフなら弾み・波紋・戻りを付けない(視差効果を減らす)
    static func countdown(elapsed: TimeInterval, total: Int, next: Running, wave: Wave, style: Style, animated: Bool) -> NSImage {
        let size = size(for: next, style: style)
        return NSImage(size: size, flipped: false) { rect in
            let t = min(CGFloat(max(0, elapsed)), CGFloat(total))
            let number = max(1, total - Int(t))
            let phase = t - floor(t)
            // 最後の少しで、数字から next の文字へ入れ替える
            let handoff: CGFloat = 0.35
            let swap = max(0, min(1, (t - (CGFloat(total) - handoff)) / handoff))
            let fill = Easing.smooth(min(1, t / (CGFloat(total) - handoff)))
            let colors = style.water

            NSGraphicsContext.saveGraphicsState()
            if animated, t < 0.5 {
                // 弾けた所から、小さくぷるんと戻る
                concatScale(Easing.popIn(t / 0.5), around: CGPoint(x: rect.midX, y: rect.midY))
            }
            var wave = wave
            wave.pour = 1
            if animated { wave.amplitude = max(wave.amplitude, 0.8 * (1 - swap)) }
            let water = Running(text: "", level: next.level * fill, layers: 1)
            drawCapsule(water, wave: wave, in: rect, style: style, textAlpha: 0)

            if animated, phase < 0.7, swap == 0 {
                // 数字が切り替わるたびに、中心から縁へ白い波紋
                let inner = rect.insetBy(dx: style.waterInset, dy: style.waterInset)
                let u = phase / 0.7
                let grow = 0.25 + 0.75 * (1 - pow(1 - u, 3))
                let w = max(inner.height * grow, inner.width * grow), h = inner.height * grow
                let ring = capsulePath(CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h), style: style)
                ring.lineWidth = 0.9 * (1 - u) + 0.2
                NSColor.white.withAlphaComponent(0.75 * (1 - u)).setStroke()
                ring.stroke()
            }
            // 大きく出てから、少し行き過ぎて落ち着く
            let pop = animated ? 1 + 0.5 * exp(-phase * 9) * cos(phase * 13) : 1
            let appear = animated ? min(1, phase * 10) : 1
            if swap < 1 {
                drawLabel("\(number)", in: rect, fontSize: style.fontSize * 1.2, colors: colors, style: style,
                          alpha: appear * (1 - swap), scale: pop)
            }
            if swap > 0 {
                drawLabel(next.text, in: rect, fontSize: style.fontSize, colors: colors, style: style, alpha: swap)
            }
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
    }

    // MARK: - 色と縁

    /// メニューバーのアイコンの色(テンプレート画像と同じ色合い)。暗いメニューバーなら白、明るいなら黒
    static func inkColor(_ style: Style) -> NSColor {
        style.dark ? .white : NSColor.black.withAlphaComponent(0.85)
    }

    /// 水の色を深くした色(動物スキンで、引っ張っている間の道と、つまんだ動物の縁)。暗いメニューバーでは少しだけ明るくする
    static func trailColor(_ style: Style) -> NSColor {
        style.water.bottom.blended(withFraction: style.dark ? 0.3 : 0.45, of: .black) ?? style.water.bottom
    }

    /// 待機中の丸の縁の寸法: 縁の半径、太さ、動物が座る内側の半径(水の待機中の丸と同じ縁)
    static func ringMetrics(radius: CGFloat) -> (ring: CGFloat, line: CGFloat, inner: CGFloat) {
        let r = radius * 0.9
        let line = max(0.6, r * 0.13)
        return (r, line, r - line - 0.4)
    }

    /// 器が広がっていく途中(待機中の丸 → カプセル)。画像の幅は width で、メニューバーの幅もこれに合わせて広がる。
    /// でき上がりの画像を、その幅のカプセルの内側で切り抜き、縁はその幅で描く。
    /// - Parameter keep: nil なら真ん中をそろえる。値があれば左端をそろえる(ただし、でき上がりの画像の左から keep までは
    ///   右端に寄せて見せたままにする。動物スキンで、走っている動物を開く途中も見せる)
    static func revealed(_ image: NSImage, width: CGFloat, style: Style, keep: CGFloat? = nil) -> NSImage {
        let full = image.size
        let d = min(style.diameter, full.height)
        let w = min(max(width, d), full.width)
        return NSImage(size: NSSize(width: w, height: full.height), flipped: false) { rect in
            let capsule = CGRect(x: 0, y: rect.midY - d / 2, width: w, height: d)
            NSGraphicsContext.saveGraphicsState()
            capsulePath(capsule.insetBy(dx: style.waterInset, dy: style.waterInset), style: style).addClip()
            // でき上がりの絵の真ん中を、開いている途中のカプセルの真ん中に合わせる
            let x = keep.map { min(0, w - $0) } ?? (w - full.width) / 2
            image.draw(in: CGRect(x: x, y: 0, width: full.width, height: full.height))
            NSGraphicsContext.restoreGraphicsState()
            stroke(capsulePath(capsule.insetBy(dx: style.rimWidth / 2, dy: style.rimWidth / 2), style: style), style: style)
            return true
        }
    }

    // MARK: - 部品

    /// カプセル(と、その内側の水)の形。角の丸みは style.corner
    static func capsulePath(_ rect: CGRect, style: Style) -> NSBezierPath {
        containerPath(rect, diameter: style.diameter, corner: style.corner)
    }

    /// 器の形。角の半径は器の直径 diameter に対する割合 corner で決める。rect が器より内側(縁の内側の水など)なら、
    /// その分だけ半径を小さくして、縁と同じ中心の角にする(0.5 なら丸とカプセルの端の半円)
    static func containerPath(_ rect: CGRect, diameter: CGFloat, corner: CGFloat) -> NSBezierPath {
        let r = containerRadius(rect, diameter: diameter, corner: corner)
        return NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
    }

    static func containerRadius(_ rect: CGRect, diameter: CGFloat, corner: CGFloat) -> CGFloat {
        let r = corner * diameter - (diameter - rect.height) / 2
        return min(max(r, 0), rect.height / 2, rect.width / 2)
    }

    static func stroke(_ path: NSBezierPath, style: Style, alpha: CGFloat = 1) {
        guard style.rimWidth > 0 else { return }
        style.rimColor.withAlphaComponent(style.rimColor.alphaComponent * alpha).setStroke()
        path.lineWidth = style.rimWidth
        path.stroke()
    }

    /// 下から top の高さまでの水。水面は傾きと細かい波で動く。
    private static func waterPath(top: CGFloat, in rect: CGRect, wave: Wave, phaseOffset: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        guard top > 0.05 else { return path }
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        let steps = max(2, Int(rect.width / 1.2))
        for s in 0...steps {
            let x = rect.minX + rect.width * CGFloat(s) / CGFloat(steps)
            let y = surfaceY(at: x, top: top, in: rect, wave: wave, phaseOffset: phaseOffset)
            path.line(to: CGPoint(x: x, y: min(max(y, rect.minY), rect.maxY + 2)))
        }
        path.line(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.close()
        return path
    }

    /// 水面の線だけ(きらめきに使う)。
    /// 水面の高さ。傾きに細かい波を重ねる。
    /// 細かい波は、水が浅い所と縁に近い所では小さくする(水が少ないとき、器の丸い端で波の山だけが
    /// 壁に沿って細く立ち上がって見えないように。満ちているときの上の縁も同じ)
    static func surfaceY(at x: CGFloat, top: CGFloat, in rect: CGRect, wave: Wave, phaseOffset: CGFloat) -> CGFloat {
        let level = top + wave.tilt * (x - rect.midX) / max(rect.width / 2, 1)
        let ripple = wave.amplitude * sin((x - rect.minX) / 3 + wave.phase + phaseOffset)
        guard ripple != 0 else { return rect.minY + level }
        // この x での器の底(と上)の丸み
        let r = rect.height / 2
        let dx = max(0, abs(x - rect.midX) - (rect.width / 2 - r))
        let wall = r - sqrt(max(0, r * r - dx * dx))
        let room = min(level - wall, rect.height - wall - level)
        let damp = min(max(room / max(wave.amplitude * 2.5, 0.5), 0), 1)
        return rect.minY + level + ripple * damp
    }

    private static func surfacePath(top: CGFloat, in rect: CGRect, wave: Wave, phaseOffset: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        let steps = max(2, Int(rect.width / 1.2))
        for s in 0...steps {
            let x = rect.minX + rect.width * CGFloat(s) / CGFloat(steps)
            let y = surfaceY(at: x, top: top, in: rect, wave: wave, phaseOffset: phaseOffset)
            let point = CGPoint(x: x, y: min(max(y, rect.minY), rect.maxY))
            if s == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        return path
    }

    /// 上から下へのグラデーションで塗る。
    static func fill(_ path: NSBezierPath, with colors: Water.Colors, in rect: CGRect, alpha: CGFloat) {
        guard !path.isEmpty, alpha > 0.01, let gradient = NSGradient(starting: colors.top, ending: colors.bottom) else { return }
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

    static func attributed(_ text: String, fontSize: CGFloat) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: Fonts.roundedDigits(size: fontSize, weight: .medium),
            .foregroundColor: Water.text,
        ])
    }
}

extension StatusIcon.Style {
    /// 調整値(大きさ・縁)から作る。メニューバーと、それをまねる絵(初回の案内)で同じ見た目にする
    init(tuning: Tuning, dark: Bool, water: Water.Colors) {
        self.init(
            diameter: tuning.iconDiameter,
            fontSize: tuning.menuBarFontSize,
            dark: dark,
            whiteRim: tuning.whiteRim,
            rimWidth: tuning.rimWidth,
            rimGap: tuning.rimGap,
            water: water,
            corner: tuning.iconCorner
        )
    }
}
