import AppKit

/// 動物スキンのメニューバー(どの動物でも同じ描き方。形は `Animal` から受け取る)。
/// 待機中: 器の縁の中に座った動物(白黒のテンプレート画像)。
/// 走っている間: カプセルの左端に動物の場所があり、動物はそこでその場で走る。右に残った水が残り時間。
/// 終わったとき: 水のスキンの `finishing` と同じ流れと時間で、座って縮み、ふくらんで弾ける。
extension StatusIcon {
    // MARK: - 待機中

    /// 待機中: 器の縁と、中に座った動物。白黒のテンプレート画像
    static func animalIdle(_ animal: Animal, style: Style) -> NSImage {
        let d = style.diameter
        let image = NSImage(size: NSSize(width: d, height: d), flipped: false) { rect in
            drawAnimalGlyph(animal, center: CGPoint(x: rect.midX, y: rect.midY), radius: d / 2, color: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawAnimalGlyph(_ animal: Animal, center: CGPoint, radius: CGFloat, color: NSColor) {
        guard radius > 0.2, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let m = ringMetrics(radius: radius)
        color.setStroke()
        let ring = NSBezierPath(ovalIn: CGRect(x: center.x - m.ring + m.line / 2, y: center.y - m.ring + m.line / 2,
                                               width: (m.ring - m.line / 2) * 2, height: (m.ring - m.line / 2) * 2))
        ring.lineWidth = m.line
        ring.stroke()
        guard m.inner > 0 else { return }
        let r = animal.ringInner
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        let k = m.inner / r
        // 動物の形は y が下向きなので、上下を返す
        ctx.scaleBy(x: k, y: -k)
        ctx.addEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        ctx.clip()
        // 座る大きさ(調整パネル)。足もとを丸の底に付けたまま変える
        let sit = animal.tuning.sitSize
        ctx.translateBy(x: 0, y: r * (1 - sit))
        ctx.scaleBy(x: sit, y: sit)
        fillAnimal(ctx, animal.parts(animal.sit), color: color)
        ctx.restoreGState()
    }

    private static func fillAnimal(_ ctx: CGContext, _ parts: [CGPath], color: NSColor) {
        ctx.setFillColor(color.cgColor)
        for part in parts {
            ctx.addPath(part)
            ctx.fillPath()
        }
    }

    // MARK: - 走っている間

    /// 動物の場所の幅(カプセルの左端。水は入らない)。動物ごとに一定の幅で、動物の大きさをこれに合わせる
    static func animalZone(_ animal: Animal, style: Style) -> CGFloat { (style.diameter * animal.tuning.zone).rounded() }

    /// カプセルの大きさ: 左に動物の場所、右に数字(水のカプセルより数字の左右の余白を詰める)
    static func animalSize(_ animal: Animal, for running: Running, style: Style) -> NSSize {
        let textWidth = attributed(running.text, fontSize: style.fontSize).size().width
        let d = style.diameter
        return NSSize(width: max(d, ceil(style.waterInset * 2 + animalZone(animal, style: style) + textWidth + d * 0.35)), height: d)
    }

    /// 走っている間: 動物の場所でその場で走り、右に残った水が残り時間(動物の側から減っていく)。数字は水の部分の真ん中に白で。
    /// - Parameters:
    ///   - progress: 経った割合(0 → 1)。水はここから右に残る
    ///   - pour: 注がれる途中の水の高さの割合(0 → 1)
    ///   - width: これより狭くしない(休憩を数える間、幅を保つ)
    static func animalRunning(
        _ animal: Animal,
        _ running: Running,
        progress: CGFloat,
        pose: Animal.Pose,
        pour: CGFloat = 1,
        textAlpha: CGFloat = 1,
        width: CGFloat = 0,
        style: Style
    ) -> NSImage {
        let size = NSSize(width: max(animalSize(animal, for: running, style: style).width, width), height: style.diameter)
        return NSImage(size: size, flipped: false) { rect in
            drawAnimalCapsule(animal, running.text, progress: progress, pose: pose, pour: pour, textAlpha: textAlpha,
                              in: rect, style: style)
            return true
        }
    }

    private static func drawAnimalCapsule(
        _ animal: Animal,
        _ text: String,
        progress: CGFloat,
        pose: Animal.Pose,
        pour: CGFloat,
        textAlpha: CGFloat,
        in rect: CGRect,
        style: Style
    ) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let inner = rect.insetBy(dx: style.waterInset, dy: style.waterInset)
        guard inner.width > 0, inner.height > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        capsulePath(inner).addClip()
        // 左が動物の場所(水なし)、右が水。水は動物の側から減っていき、動物から遠ざかる
        let zone = min(animalZone(animal, style: style), inner.width)
        let zoneEnd = inner.minX + zone
        let p = min(max(progress, 0), 1)
        let boundary = zoneEnd + (inner.maxX - zoneEnd) * p
        let water = CGRect(x: boundary, y: inner.minY, width: inner.maxX - boundary,
                           height: inner.height * min(max(pour, 0), 1.2))
        if water.width > 0.05, water.height > 0.05 {
            fill(NSBezierPath(rect: water), with: style.water, in: inner, alpha: 1)
        }
        // 動物は、しっぽを除いた体が場所に収まる大きさ(高さいっぱい)。頭を場所の右端に寄せ、
        // しっぽは後ろへはみ出してカプセルの端で切れてよい。座る形は背が高いので、その分だけ小さくする。
        // 大きさと位置は調整パネルで動物ごとに変える。小さくしても足もとはカプセルの底に付けたまま
        let bounds = animal.runBodyBounds
        let poseBounds = animal.bounds(of: [pose])
        let tune = animal.tuning
        let k = min(zone / bounds.width, inner.height / bounds.height, inner.height * 0.96 / poseBounds.height) * tune.runSize
        ctx.saveGState()
        ctx.translateBy(x: zoneEnd - 0.4 - bounds.maxX * k + tune.runX, y: inner.midY + tune.runY)
        ctx.scaleBy(x: k, y: -k)
        // 動物はメニューバーのアイコンと同じ色(暗いメニューバーなら白)。数字とは場所が分かれているので重ならない
        fillAnimal(ctx, animal.parts(pose, floor: .flat(inner.height / 2 / k - 0.25)), color: inkColor(style))
        ctx.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        stroke(capsulePath(rect.insetBy(dx: style.rimWidth / 2, dy: style.rimWidth / 2)), style: style)
        if textAlpha > 0.01, !text.isEmpty {
            let textRect = CGRect(x: zoneEnd, y: rect.minY, width: max(0, rect.maxX - style.waterInset - zoneEnd), height: rect.height)
            drawLabel(text, in: textRect, fontSize: style.fontSize, colors: style.water, style: style, alpha: textAlpha)
        }
    }

    // MARK: - 終わったとき

    /// 終わったとき。水のスキンの `finishing` と同じ流れと時間にそろえる:
    /// 動物がその場で座り、数字が消えて、器が真ん中の丸へ縮む → 震えながらふくらむ → ぱんと弾けて、しずくが散る。
    /// `finishBurstEnd` から先は、次の表示(休憩までのカウントダウン・残りのタイマー・待機中の丸)が
    /// 止まる位置にぷるんと出る(`popIn`)。画像の幅はそれまで、今の幅と次の幅の広い方のままにして、
    /// メニューバーの項目が伸び縮みしないようにする。
    /// - Parameter next: 次の表示の幅
    static func animalFinishing(
        _ animal: Animal, at t: TimeInterval, width: CGFloat, next: CGFloat, stopPose: Animal.Pose, text: String?,
        style: Style, pop: CGFloat
    ) -> NSImage {
        let d = style.diameter
        let from = max(width, d)
        let size = NSSize(width: max(from, next, d), height: finishHeight(style, pop: pop))
        return NSImage(size: size, flipped: false) { rect in
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let t = CGFloat(t)
            let circle = CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)
            if t < finishMorphEnd {
                // 座りながら、丸く縮む。数字は消える
                let u = Easing.smooth(t / finishMorphEnd)
                let w = from + (d - from) * u
                drawAnimalCapsule(animal, text ?? "", progress: 1, pose: Animal.Pose.mix(stopPose, animal.sit, u), pour: 1,
                                  textAlpha: 1 - u, in: CGRect(x: center.x - w / 2, y: circle.minY, width: w, height: d),
                                  style: style)
            } else if t < finishPopTime {
                // 座った動物の入った丸が、風船のように震えながらふくらむ
                let s = swelling(at: t, swell: finishSwell(pop: pop))
                NSGraphicsContext.saveGraphicsState()
                concatScale(s.scaleX, around: center, scaleY: s.scaleY, shiftX: s.shake)
                drawAnimalCapsule(animal, "", progress: 1, pose: animal.sit, pour: 1, textAlpha: 0, in: circle, style: style)
                NSGraphicsContext.restoreGraphicsState()
            } else if t < CGFloat(finishBurstEnd) {
                drawBurst(at: t, in: rect, style: style, pop: pop)
            }
            return true
        }
    }
}
