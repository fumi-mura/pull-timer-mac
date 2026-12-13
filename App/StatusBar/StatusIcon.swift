import AppKit

/// メニューバーの表示。水の入った丸とカプセルを、グラデーションで描く。
///
/// - 入れ物: 外側に細い縁(ガラスの器)があり、水はその内側に入る。水が減った所は透明
/// - 待機中: ほかのアプリと同じ白黒のアイコン(テンプレート画像。色はシステムが決める)。
///   使っていないときに色があるとメニューバーのノイズになるので、水の色は引っ張ったときに初めて付く
/// - 動いている間: 丸が横に伸びたカプセルに水が入っていて、残りの分だけ水位が下がる。数字はいつも白
/// - タイマーが複数あるとき: タイマー 1 つにつき 1 枚の波を重ね、後ろの波が手前の水の上に少しずつ顔を出す。
///   手前の水と数字は、一番早く終わるタイマー
/// - 終わったとき: カプセルが丸くなって弾け、しずくが散ってから、待機中の丸が戻る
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
        var water: Water.Colors = Water.colors(dark: false)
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
            drawGlyph(center: CGPoint(x: rect.midX, y: rect.midY), radius: d / 2, color: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// 待機中の白黒の形: 器の縁と、7 分目ほどの水。水面は少しだけ波打つ
    private static func drawGlyph(center: CGPoint, radius: CGFloat, color: NSColor) {
        guard radius > 0.2 else { return }
        let r = radius * 0.9
        let line = max(0.6, r * 0.13)
        color.setStroke()
        color.setFill()
        let ring = NSBezierPath(ovalIn: CGRect(x: center.x - r + line / 2, y: center.y - r + line / 2, width: (r - line / 2) * 2, height: (r - line / 2) * 2))
        ring.lineWidth = line
        ring.stroke()
        let inner = r - line - max(0.5, r * 0.13)
        guard inner > 0 else { return }
        let innerRect = CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: innerRect).addClip()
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

    private static func drawCapsule(_ running: Running, wave: Wave, in rect: CGRect, style: Style, textAlpha: CGFloat = 1) {
        let inner = rect.insetBy(dx: style.waterInset, dy: style.waterInset)
        let colors = style.water

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: inner, xRadius: inner.height / 2, yRadius: inner.height / 2).addClip()
        let layers = max(running.layers, 1)
        // 一番早く終わるタイマーだけのときは、注がれる途中を手前の水に使う
        let frontRise = layers == 1 ? wave.pour : 1
        let frontTop = inner.height * min(max(running.level, 0), 1) * frontRise
        // 後ろの波が手前の水から顔を出す高さ
        let peek = inner.height * 0.17
        for k in stride(from: layers - 1, through: 1, by: -1) {
            // 一番後ろの波が、新しく足したタイマー
            let rise = k == layers - 1 ? wave.pour : 1
            let top = frontTop + peek * CGFloat(k) * rise
            fill(waterPath(top: top, in: inner, wave: wave, phaseOffset: CGFloat(k) * 2.1), with: colors, in: inner, alpha: 0.42)
        }
        fill(waterPath(top: frontTop, in: inner, wave: wave, phaseOffset: 0), with: colors, in: inner, alpha: 1)
        // 水面のきらめき: 水面に沿った細い白い線
        if Tuning.shared.surfaceShine > 0, frontTop > 0.5, frontTop < inner.height - 0.5 {
            let line = surfacePath(top: frontTop, in: inner, wave: wave, phaseOffset: 0)
            line.lineWidth = 0.8
            NSColor.white.withAlphaComponent(Tuning.shared.surfaceShine).setStroke()
            line.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()

        stroke(capsulePath(rect.insetBy(dx: style.rimWidth / 2, dy: style.rimWidth / 2)), style: style)

        guard textAlpha > 0.01 else { return }
        drawLabel(running.text, in: rect, fontSize: style.fontSize, colors: colors, style: style, alpha: textAlpha)
    }

    /// 数字はいつも白。淡い水や透明な所でも読めるよう、水の色を深くした影を敷く(濃さは調整できる)。
    /// scale で中心から拡大する(カウントダウンの数字が弾むとき)
    private static func drawLabel(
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
            let fill = easeInOut(min(1, t / (CGFloat(total) - handoff)))
            let colors = style.water

            NSGraphicsContext.saveGraphicsState()
            if animated, t < 0.5 {
                // 弾けた所から、小さくぷるんと戻る
                let u = t / 0.5
                let scale = max(0.001, 1 - exp(-u * 6) * cos(u * 9))
                let transform = NSAffineTransform()
                transform.translateX(by: rect.midX, yBy: rect.midY)
                transform.scale(by: scale)
                transform.translateX(by: -rect.midX, yBy: -rect.midY)
                transform.concat()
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
                let ring = capsulePath(CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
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

    // MARK: - 終わったとき

    /// 終わる演出の長さ(秒)
    static let finishDuration: TimeInterval = 1.8
    /// 弾けて散り終わる時刻。このあと戻ってくる(休憩を待つならカウントダウンの器が戻る)
    static let finishBurstEnd: TimeInterval = 1.3

    /// タイマーが終わったとき: カプセルが水で満ちながら丸く縮み、風船のように震えながらふくらんで、
    /// ぱんと弾ける(波紋としずくが散る)。そのあと小さな所からぷるんと戻る。
    /// ほかのタイマーが残っていればそのカプセルが、なければ待機中の丸が戻る。
    /// - Parameter pop: 弾ける大きさ(1 が標準)
    static func finishing(
        at t: TimeInterval,
        width: CGFloat,
        startLevel: CGFloat,
        remaining: Running?,
        wave: Wave,
        style: Style,
        pop: CGFloat
    ) -> NSImage {
        let d = style.diameter
        let swell = 1 + 0.45 * pop
        // ふくらんだ丸と、しずくが上下にも飛べる余白。メニューバーに収まる高さまで(はみ出した分は切れる)
        let height = max(d, min(22, max(d + 4, ceil(d * swell) + 2)))
        let returnWidth = remaining.map { self.size(for: $0, style: style).width } ?? d
        // 戻ってくるところからは、戻った先の幅にする。メニューバーの項目は右端が動かないので、
        // 弾けた所(真ん中)ではなく、そのあと止まっている位置にぷるんと出す
        let size = t >= finishBurstEnd
            ? NSSize(width: returnWidth, height: height)
            : NSSize(width: max(width, returnWidth), height: height)
        return NSImage(size: size, flipped: false) { _ in
            let rect = CGRect(origin: .zero, size: size)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let t = CGFloat(t)
            let spread = CGSize(width: max(size.width / 2, d * 1.4 * pop) + 1, height: height / 2)
            let morphEnd: CGFloat = 0.3, popTime: CGFloat = 0.78, burstEnd = CGFloat(finishBurstEnd)
            if t < morphEnd {
                // 丸く縮みながら水で満ちる。数字は消える
                let u = easeInOut(t / morphEnd)
                let w = width + (d - width) * u
                let capsuleRect = CGRect(x: center.x - w / 2, y: center.y - d / 2, width: w, height: d)
                let full = Running(text: "", level: startLevel + (1 - startLevel) * u, layers: 1)
                drawCapsule(full, wave: wave, in: capsuleRect, style: style, textAlpha: 0)
            } else if t < popTime {
                // 風船のように、震えながらふくらむ(弾ける直前ほど速く、大きく)
                let u = (t - morphEnd) / (popTime - morphEnd)
                let grow = 1 + (swell - 1) * u * u
                let tremble = u * u
                let shake = 0.6 * tremble * sin(t * 90)
                let squash = 0.05 * tremble * sin(t * 55)
                let w = d * grow * (1 + squash), h = d * grow * (1 - squash)
                drawEllipseBall(CGRect(x: center.x - w / 2 + shake, y: center.y - h / 2, width: w, height: h), style: style)
            } else if t < burstEnd {
                // ぱんと弾ける: 丸は一瞬で消え、波紋が広がり、しずくが勢いよく散る
                let u = (t - popTime) / (burstEnd - popTime)
                drawPopRing(progress: u / 0.55, center: center, from: d * swell / 2, to: spread, style: style)
                drawDroplets(progress: u, center: center, spread: spread, size: d * 0.2, style: style)
            } else {
                // 小さな所からぷるんと戻る。ほかのタイマーが残っていればそのカプセル、なければ待機中の丸
                let u = min(1, (t - burstEnd) / CGFloat(finishDuration - Double(burstEnd)))
                let scale = max(0, 1 - exp(-u * 6) * cos(u * 9))
                if let remaining {
                    let w = self.size(for: remaining, style: style).width
                    let capsuleRect = CGRect(x: center.x - w / 2, y: center.y - d / 2, width: w, height: d)
                    NSGraphicsContext.saveGraphicsState()
                    let transform = NSAffineTransform()
                    transform.translateX(by: center.x, yBy: center.y)
                    transform.scale(by: max(scale, 0.001))
                    transform.translateX(by: -center.x, yBy: -center.y)
                    transform.concat()
                    drawCapsule(remaining, wave: wave, in: capsuleRect, style: style)
                    NSGraphicsContext.restoreGraphicsState()
                } else {
                    // 待機中の白黒のアイコンに戻る。テンプレート画像と同じ色合いで描く
                    let color = style.dark ? NSColor.white : NSColor.black.withAlphaComponent(0.85)
                    drawGlyph(center: center, radius: d / 2 * scale, color: color)
                }
            }
            return true
        }
    }

    /// 弾けた瞬間の波紋。ふくらんだ丸の大きさから外へ広がって消える。
    private static func drawPopRing(progress: CGFloat, center: CGPoint, from start: CGFloat, to spread: CGSize, style: Style) {
        let u = min(max(progress, 0), 1)
        guard u < 1 else { return }
        let eased = 1 - pow(1 - u, 3)
        let rx = start + (spread.width - start) * eased
        let ry = start + (spread.height - start) * eased
        let ring = NSBezierPath(ovalIn: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2))
        ring.lineWidth = 1.2 * (1 - u) + 0.3
        style.water.top.withAlphaComponent(1 - u).setStroke()
        ring.stroke()
    }

    private static func drawEllipseBall(_ rect: CGRect, style: Style) {
        let inner = rect.insetBy(dx: style.waterInset, dy: style.waterInset)
        fill(NSBezierPath(ovalIn: inner), with: style.water, in: inner, alpha: 1)
        stroke(NSBezierPath(ovalIn: rect.insetBy(dx: style.rimWidth / 2, dy: style.rimWidth / 2)), style: style)
    }

    /// 中心から外へ散るしずく。勢いよく飛び出して、進むほど小さく、薄くなり、重さで少し落ちる。
    private static func drawDroplets(progress: CGFloat, center: CGPoint, spread: CGSize, size: CGFloat, style: Style) {
        let u = min(max(progress, 0), 1)
        guard u < 1 else { return }
        let reach = 1 - pow(1 - u, 4)
        let colors = style.water
        let count = 12
        for i in 0..<count {
            let angle = CGFloat(i) / CGFloat(count) * 2 * .pi + 0.3 * sin(CGFloat(i) * 2.3)
            let distance = reach * (0.7 + 0.3 * sin(CGFloat(i) * 1.7 + 0.5))
            let p = CGPoint(
                x: center.x + cos(angle) * spread.width * distance,
                y: center.y + sin(angle) * spread.height * distance - 4 * u * u
            )
            let r = size * (1 - 0.65 * u) * (0.75 + 0.25 * cos(CGFloat(i) * 2.9))
            let drop = NSBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            (i.isMultiple(of: 2) ? colors.bottom : colors.top).withAlphaComponent(1 - u * u).setFill()
            drop.fill()
        }
    }

    // MARK: - ねこ(スキン)

    /// メニューバーのアイコンの色(テンプレート画像と同じ色合い)。暗いメニューバーなら白、明るいなら黒
    static func inkColor(_ style: Style) -> NSColor {
        style.dark ? .white : NSColor.black.withAlphaComponent(0.85)
    }

    /// 水の色を深くした色(引っ張っている間の道など)。暗いメニューバーでは少しだけ明るくする
    static func catColor(_ style: Style) -> NSColor {
        style.water.bottom.blended(withFraction: style.dark ? 0.3 : 0.45, of: .black) ?? style.water.bottom
    }

    /// 待機中の丸の縁の寸法: 縁の半径、太さ、ねこが座る内側の半径(水の待機中の丸と同じ縁)
    static func ringMetrics(radius: CGFloat) -> (ring: CGFloat, line: CGFloat, inner: CGFloat) {
        let r = radius * 0.9
        let line = max(0.6, r * 0.13)
        return (r, line, r - line - 0.4)
    }

    /// 待機中(ねこ): 器の縁と、中に座ったねこ。白黒のテンプレート画像
    static func catIdle(_ style: Style) -> NSImage {
        let d = style.diameter
        let image = NSImage(size: NSSize(width: d, height: d), flipped: false) { rect in
            drawCatGlyph(center: CGPoint(x: rect.midX, y: rect.midY), radius: d / 2, color: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawCatGlyph(center: CGPoint, radius: CGFloat, color: NSColor) {
        guard radius > 0.2, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let m = ringMetrics(radius: radius)
        color.setStroke()
        let ring = NSBezierPath(ovalIn: CGRect(x: center.x - m.ring + m.line / 2, y: center.y - m.ring + m.line / 2,
                                               width: (m.ring - m.line / 2) * 2, height: (m.ring - m.line / 2) * 2))
        ring.lineWidth = m.line
        ring.stroke()
        guard m.inner > 0 else { return }
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        let k = m.inner / CatFigure.ringInner
        // ねこの形は y が下向きなので、上下を返す
        ctx.scaleBy(x: k, y: -k)
        ctx.addEllipse(in: CGRect(x: -CatFigure.ringInner, y: -CatFigure.ringInner,
                                  width: CatFigure.ringInner * 2, height: CatFigure.ringInner * 2))
        ctx.clip()
        // 座る大きさ(調整パネル)。足もとを丸の底に付けたまま変える
        let sit = Tuning.shared.skin(.cat).sitSize
        ctx.translateBy(x: 0, y: CatFigure.ringInner * (1 - sit))
        ctx.scaleBy(x: sit, y: sit)
        fillCat(ctx, CatFigure.solve(CatFigure.sit), color: color)
        ctx.restoreGState()
    }

    private static func fillCat(_ ctx: CGContext, _ solved: CatFigure.Solved, color: NSColor) {
        ctx.setFillColor(color.cgColor)
        for part in CatFigure.parts(solved) {
            ctx.addPath(part)
            ctx.fillPath()
        }
    }

    /// 走っている間(ねこ): 水のカプセルの左端に動物の場所があり、ねこはそこでその場で走る。
    /// 右に残った水が残り時間で、ねこの側から減っていく。数字は水の部分の真ん中に白で。
    /// - Parameters:
    ///   - progress: 経った割合(0 → 1)。水はここから右に残る
    ///   - pour: 注がれる途中の水の高さの割合(0 → 1)
    ///   - width: これより狭くしない(終わって文字が消えていく間や、休憩を数える間、幅を保つ)
    /// 動物スキンの動物の場所の幅(カプセルの左端。水は入らない)。どの動物でも同じ幅で、動物の大きさをこれに合わせる
    static func animalZone(_ style: Style) -> CGFloat { (style.diameter * Tuning.shared.skin(.cat).zone).rounded() }

    /// 動物スキンのカプセルの大きさ: 左に動物の場所、右に数字(水のカプセルより数字の左右の余白を詰める)
    static func catSize(for running: Running, style: Style) -> NSSize {
        let textWidth = attributed(running.text, fontSize: style.fontSize).size().width
        let d = style.diameter
        return NSSize(width: max(d, ceil(style.waterInset * 2 + animalZone(style) + textWidth + d * 0.35)), height: d)
    }

    static func catRunning(
        _ running: Running,
        progress: CGFloat,
        pose: CatFigure.Pose,
        pour: CGFloat = 1,
        textAlpha: CGFloat = 1,
        width: CGFloat = 0,
        style: Style
    ) -> NSImage {
        let size = NSSize(width: max(catSize(for: running, style: style).width, width), height: style.diameter)
        return NSImage(size: size, flipped: false) { rect in
            drawCatCapsule(running.text, progress: progress, pose: pose, pour: pour, textAlpha: textAlpha, in: rect, style: style)
            return true
        }
    }

    private static func drawCatCapsule(
        _ text: String,
        progress: CGFloat,
        pose: CatFigure.Pose,
        pour: CGFloat,
        textAlpha: CGFloat,
        in rect: CGRect,
        style: Style
    ) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let inner = rect.insetBy(dx: style.waterInset, dy: style.waterInset)
        guard inner.width > 0, inner.height > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: inner, xRadius: inner.height / 2, yRadius: inner.height / 2).addClip()
        // 左が動物の場所(水なし)、右が水。水は動物の側から減っていき、動物から遠ざかる
        let zone = min(animalZone(style), inner.width)
        let zoneEnd = inner.minX + zone
        let p = min(max(progress, 0), 1)
        let boundary = zoneEnd + (inner.maxX - zoneEnd) * p
        let water = CGRect(x: boundary, y: inner.minY, width: inner.maxX - boundary,
                           height: inner.height * min(max(pour, 0), 1.2))
        if water.width > 0.05, water.height > 0.05 {
            fill(NSBezierPath(rect: water), with: style.water, in: inner, alpha: 1)
        }
        // 動物は、しっぽを除いた体が場所に収まる大きさ(高さいっぱい)。頭を場所の右端に寄せ、
        // しっぽは後ろへはみ出してカプセルの端で切れてよい。座る形は背が高いので、その分だけ小さくする
        let bounds = CatFigure.runBodyBounds
        let poseBounds = CatFigure.bounds(of: [pose])
        // 大きさと位置は調整パネルでスキンごとに変える。小さくしても足もとはカプセルの底に付けたまま
        let tune = Tuning.shared.skin(.cat)
        let k = min(zone / bounds.width, inner.height / bounds.height, inner.height * 0.96 / poseBounds.height) * tune.runSize
        ctx.saveGState()
        ctx.translateBy(x: zoneEnd - 0.4 - bounds.maxX * k + tune.runX, y: inner.midY + tune.runY)
        ctx.scaleBy(x: k, y: -k)
        // ねこはメニューバーのアイコンと同じ色(暗いメニューバーなら白)。数字とは場所が分かれているので重ならない
        fillCat(ctx, CatFigure.solve(pose, floor: .flat(inner.height / 2 / k - 0.25)), color: inkColor(style))
        ctx.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        stroke(capsulePath(rect.insetBy(dx: style.rimWidth / 2, dy: style.rimWidth / 2)), style: style)
        if textAlpha > 0.01, !text.isEmpty {
            let textRect = CGRect(x: zoneEnd, y: rect.minY, width: max(0, rect.maxX - style.waterInset - zoneEnd), height: rect.height)
            drawLabel(text, in: textRect, fontSize: style.fontSize, colors: style.water, style: style, alpha: textAlpha)
        }
    }

    /// 終わったとき(ねこ): その場で座り、数字は消える。カプセルが真ん中へ縮んで丸になり、
    /// 右の元の位置(待機中の丸の位置。メニューバーの項目は右端が動かない)へ滑って、待機中の丸(縁と座ったねこ)にぷるんと戻る
    /// ねこスキンで終わったとき。水のスキンの `finishing` と同じ流れと時間にそろえる:
    /// ねこがその場で座り、数字が消えて、器が真ん中の丸へ縮む → 震えながらふくらむ → ぱんと弾けて、しずくが散る。
    /// `finishBurstEnd` から先は、次の表示(休憩までのカウントダウン・残りのタイマー・待機中の丸)が
    /// 止まる位置にぷるんと出る(`popIn`)。画像の幅はそれまで、今の幅と次の幅の広い方のままにして、
    /// メニューバーの項目が伸び縮みしないようにする。
    /// - Parameter next: 次の表示の幅
    static func catFinishing(
        at t: TimeInterval, width: CGFloat, next: CGFloat, stopPose: CatFigure.Pose, text: String?,
        style: Style, pop: CGFloat
    ) -> NSImage {
        let d = style.diameter
        let swell = 1 + 0.45 * pop
        let height = max(d, min(22, max(d + 4, ceil(d * swell) + 2)))
        let from = max(width, d)
        let size = NSSize(width: max(from, next, d), height: height)
        return NSImage(size: size, flipped: false) { rect in
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let t = CGFloat(t)
            let morphEnd: CGFloat = 0.3, popTime: CGFloat = 0.78, burstEnd = CGFloat(finishBurstEnd)
            let circle = CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)
            if t < morphEnd {
                // 座りながら、丸く縮む。数字は消える
                let u = easeInOut(t / morphEnd)
                let w = from + (d - from) * u
                drawCatCapsule(text ?? "", progress: 1, pose: CatFigure.Pose.mix(stopPose, CatFigure.sit, u), pour: 1,
                               textAlpha: 1 - u, in: CGRect(x: center.x - w / 2, y: circle.minY, width: w, height: d),
                               style: style)
            } else if t < popTime {
                // 座ったねこの入った丸が、風船のように震えながらふくらむ(弾ける直前ほど速く、大きく)
                let u = (t - morphEnd) / (popTime - morphEnd)
                let grow = 1 + (swell - 1) * u * u
                let tremble = u * u
                let shake = 0.6 * tremble * sin(t * 90)
                let squash = 0.05 * tremble * sin(t * 55)
                NSGraphicsContext.saveGraphicsState()
                let transform = NSAffineTransform()
                transform.translateX(by: center.x + shake, yBy: center.y)
                transform.scaleX(by: grow * (1 + squash), yBy: grow * (1 - squash))
                transform.translateX(by: -center.x, yBy: -center.y)
                transform.concat()
                drawCatCapsule("", progress: 1, pose: CatFigure.sit, pour: 1, textAlpha: 0, in: circle, style: style)
                NSGraphicsContext.restoreGraphicsState()
            } else if t < burstEnd {
                // ぱんと弾ける: 丸は一瞬で消え、波紋が広がり、しずくが勢いよく散る
                let u = (t - popTime) / (burstEnd - popTime)
                let spread = CGSize(width: max(size.width / 2, d * 1.4 * pop) + 1, height: height / 2)
                drawPopRing(progress: u / 0.55, center: center, from: d * swell / 2, to: spread, style: style)
                drawDroplets(progress: u, center: center, spread: spread, size: d * 0.2, style: style)
            }
            return true
        }
    }

    /// 次の表示が、小さな所からぷるんと出る(水のスキンの、弾けたあとに戻る動きと同じ)。t は出始めてからの秒
    static func popIn(_ image: NSImage, at t: TimeInterval) -> NSImage {
        let u = CGFloat(min(1, max(0, t / (finishDuration - finishBurstEnd))))
        let scale = max(0.001, 1 - exp(-u * 6) * cos(u * 9))
        let result = NSImage(size: image.size, flipped: false) { rect in
            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: rect.midX, yBy: rect.midY)
            transform.scale(by: scale)
            transform.translateX(by: -rect.midX, yBy: -rect.midY)
            transform.concat()
            image.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        result.isTemplate = image.isTemplate
        return result
    }

    /// 器が真ん中から左右に広がっていく途中(待機中の丸 → カプセル)。
    /// でき上がりの画像を、真ん中に置いた幅 width のカプセルの内側で切り抜き、縁はその幅で描く
    static func revealed(_ image: NSImage, width: CGFloat, style: Style) -> NSImage {
        let size = image.size
        return NSImage(size: size, flipped: false) { rect in
            let d = min(style.diameter, rect.height)
            let w = min(max(width, d), rect.width)
            let capsule = CGRect(x: rect.midX - w / 2, y: rect.midY - d / 2, width: w, height: d)
            NSGraphicsContext.saveGraphicsState()
            capsulePath(capsule.insetBy(dx: style.waterInset, dy: style.waterInset)).addClip()
            image.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
            stroke(capsulePath(capsule.insetBy(dx: style.rimWidth / 2, dy: style.rimWidth / 2)), style: style)
            return true
        }
    }

    // MARK: - 部品

    private static func capsulePath(_ rect: CGRect) -> NSBezierPath {
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
    }

    private static func stroke(_ path: NSBezierPath, style: Style, alpha: CGFloat = 1) {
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
            let tilt = wave.tilt * (x - rect.midX) / max(rect.width / 2, 1)
            let ripple = wave.amplitude * sin((x - rect.minX) / 3 + wave.phase + phaseOffset)
            let y = rect.minY + top + tilt + ripple
            path.line(to: CGPoint(x: x, y: min(max(y, rect.minY), rect.maxY + 2)))
        }
        path.line(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.close()
        return path
    }

    /// 水面の線だけ(きらめきに使う)。
    private static func surfacePath(top: CGFloat, in rect: CGRect, wave: Wave, phaseOffset: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        let steps = max(2, Int(rect.width / 1.2))
        for s in 0...steps {
            let x = rect.minX + rect.width * CGFloat(s) / CGFloat(steps)
            let tilt = wave.tilt * (x - rect.midX) / max(rect.width / 2, 1)
            let ripple = wave.amplitude * sin((x - rect.minX) / 3 + wave.phase + phaseOffset)
            let point = CGPoint(x: x, y: min(max(rect.minY + top + tilt + ripple, rect.minY), rect.maxY))
            if s == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        return path
    }

    /// 上から下へのグラデーションで塗る。
    private static func fill(_ path: NSBezierPath, with colors: Water.Colors, in rect: CGRect, alpha: CGFloat) {
        guard !path.isEmpty, alpha > 0.01, let gradient = NSGradient(starting: colors.top, ending: colors.bottom) else { return }
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        NSGraphicsContext.current?.cgContext.setAlpha(alpha)
        gradient.draw(from: CGPoint(x: rect.midX, y: rect.maxY), to: CGPoint(x: rect.midX, y: rect.minY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func easeInOut(_ x: CGFloat) -> CGFloat {
        let x = min(max(x, 0), 1)
        return x * x * (3 - 2 * x)
    }

    private static func textOrigin(_ text: NSAttributedString, in rect: CGRect) -> CGPoint {
        let font = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let size = text.size()
        let baseline = rect.minY + (rect.height - (font?.capHeight ?? size.height)) / 2
        return CGPoint(x: rect.minX + (rect.width - size.width) / 2, y: baseline + (font?.descender ?? 0))
    }

    private static func attributed(_ text: String, fontSize: CGFloat) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: Fonts.roundedDigits(size: fontSize, weight: .medium),
            .foregroundColor: Water.text,
        ])
    }
}
