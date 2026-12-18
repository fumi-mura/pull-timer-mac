import AppKit

/// 終わったときの演出: カプセルが丸く縮み、ふくらんで弾け、次の表示がぷるんと出る。
/// 弾ける部分(ふくらみ・波紋・しずく・ぷるんと出る)は動物スキンと共通。
extension StatusIcon {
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
        let swell = finishSwell(pop: pop)
        let height = finishHeight(style, pop: pop)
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
            let morphEnd = finishMorphEnd, popTime = finishPopTime, burstEnd = CGFloat(finishBurstEnd)
            if t < morphEnd {
                // 丸く縮みながら水で満ちる。数字は消える
                let u = Easing.smooth(t / morphEnd)
                let w = width + (d - width) * u
                let capsuleRect = CGRect(x: center.x - w / 2, y: center.y - d / 2, width: w, height: d)
                let full = Running(text: "", level: startLevel + (1 - startLevel) * u, layers: 1)
                drawCapsule(full, wave: wave, in: capsuleRect, style: style, textAlpha: 0)
            } else if t < popTime {
                // 風船のように、震えながらふくらむ(弾ける直前ほど速く、大きく)
                let s = swelling(at: t, swell: swell)
                let w = d * s.scaleX, h = d * s.scaleY
                drawEllipseBall(CGRect(x: center.x - w / 2 + s.shake, y: center.y - h / 2, width: w, height: h), style: style)
            } else if t < burstEnd {
                drawBurst(at: t, in: rect, style: style, pop: pop)
            } else {
                // 小さな所からぷるんと戻る。ほかのタイマーが残っていればそのカプセル、なければ待機中の丸
                let scale = Easing.popIn(min(1, (t - burstEnd) / CGFloat(finishDuration - finishBurstEnd)))
                if let remaining {
                    let w = self.size(for: remaining, style: style).width
                    let capsuleRect = CGRect(x: center.x - w / 2, y: center.y - d / 2, width: w, height: d)
                    NSGraphicsContext.saveGraphicsState()
                    concatScale(scale, around: center)
                    drawCapsule(remaining, wave: wave, in: capsuleRect, style: style)
                    NSGraphicsContext.restoreGraphicsState()
                } else {
                    // 待機中の白黒のアイコンに戻る。テンプレート画像と同じ色合いで描く
                    drawGlyph(center: center, radius: d / 2 * scale, color: inkColor(style), corner: style.corner)
                }
            }
            return true
        }
    }

    /// 終わる動きの区切り(秒): 丸く縮み終わる時刻と、弾ける時刻。弾け終わるのが `finishBurstEnd`
    static let finishMorphEnd: CGFloat = 0.3
    static let finishPopTime: CGFloat = 0.78

    /// 弾ける直前にふくらむ大きさ(丸の直径に対する比)
    static func finishSwell(pop: CGFloat) -> CGFloat { 1 + 0.45 * pop }

    /// 終わる動きの画像の高さ。ふくらんだ丸と、しずくが上下にも飛べる余白。
    /// メニューバーに収まる高さまで(はみ出した分は切れる)
    static func finishHeight(_ style: Style, pop: CGFloat) -> CGFloat {
        let d = style.diameter
        return max(d, min(22, max(d + 4, ceil(d * finishSwell(pop: pop)) + 2)))
    }

    /// 縮み終わってから弾けるまで: 風船のように震えながらふくらむ(弾ける直前ほど速く、大きく)
    static func swelling(at t: CGFloat, swell: CGFloat) -> (scaleX: CGFloat, scaleY: CGFloat, shake: CGFloat) {
        let u = (t - finishMorphEnd) / (finishPopTime - finishMorphEnd)
        let grow = 1 + (swell - 1) * u * u
        let tremble = u * u
        let squash = 0.05 * tremble * sin(t * 55)
        return (grow * (1 + squash), grow * (1 - squash), 0.6 * tremble * sin(t * 90))
    }

    /// ぱんと弾ける: 丸は一瞬で消え、波紋が広がり、しずくが勢いよく散る(`finishPopTime` から `finishBurstEnd` まで)
    static func drawBurst(at t: CGFloat, in rect: CGRect, style: Style, pop: CGFloat) {
        let d = style.diameter
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let u = (t - finishPopTime) / (CGFloat(finishBurstEnd) - finishPopTime)
        let spread = CGSize(width: max(rect.width / 2, d * 1.4 * pop) + 1, height: rect.height / 2)
        drawPopRing(progress: u / 0.55, center: center, from: d * finishSwell(pop: pop) / 2, to: spread, style: style)
        drawDroplets(progress: u, center: center, spread: spread, size: d * 0.2, style: style)
    }

    /// 次の表示が、小さな所からぷるんと出る(弾けたあとに戻る動き)。t は出始めてからの秒
    static func popIn(_ image: NSImage, at t: TimeInterval) -> NSImage {
        let scale = Easing.popIn(CGFloat(min(1, max(0, t / (finishDuration - finishBurstEnd)))))
        let result = NSImage(size: image.size, flipped: false) { rect in
            NSGraphicsContext.saveGraphicsState()
            concatScale(scale, around: CGPoint(x: rect.midX, y: rect.midY))
            image.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        result.isTemplate = image.isTemplate
        return result
    }

    /// center を中心に拡大して描く(呼ぶ側で saveGraphicsState / restoreGraphicsState する)
    static func concatScale(_ scale: CGFloat, around center: CGPoint, scaleY: CGFloat? = nil, shiftX: CGFloat = 0) {
        let transform = NSAffineTransform()
        transform.translateX(by: center.x + shiftX, yBy: center.y)
        transform.scaleX(by: scale, yBy: scaleY ?? scale)
        transform.translateX(by: -center.x, yBy: -center.y)
        transform.concat()
    }

    /// 弾けた瞬間の波紋。ふくらんだ丸の大きさから外へ広がって消える。
    static func drawPopRing(progress: CGFloat, center: CGPoint, from start: CGFloat, to spread: CGSize, style: Style) {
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

    /// 弾ける前にふくらむ玉。器が丸なら楕円、角を立てていれば同じ角の丸みの四角
    static func drawEllipseBall(_ rect: CGRect, style: Style) {
        let inner = rect.insetBy(dx: style.waterInset, dy: style.waterInset)
        let rim = rect.insetBy(dx: style.rimWidth / 2, dy: style.rimWidth / 2)
        let round = style.corner >= 0.5
        fill(round ? NSBezierPath(ovalIn: inner) : capsulePath(inner, style: style), with: style.water, in: inner, alpha: 1)
        stroke(round ? NSBezierPath(ovalIn: rim) : capsulePath(rim, style: style), style: style)
    }

    /// 中心から外へ散るしずく。勢いよく飛び出して、進むほど小さく、薄くなり、重さで少し落ちる。
    static func drawDroplets(progress: CGFloat, center: CGPoint, spread: CGSize, size: CGFloat, style: Style) {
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
}
