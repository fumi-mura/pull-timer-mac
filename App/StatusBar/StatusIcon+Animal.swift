import AppKit

/// 動物スキンのメニューバー(どの動物でも同じ描き方。形は `Animal` から受け取る)。
/// 待機中: 器の縁の中に座った動物(白黒のテンプレート画像)。
/// 走っている間: 水はスキンなしと同じ(水位が残り時間で、波ありの水面が上から下がる)。
/// 動物はカプセルの左端の場所で、水に重なってその場で走る。数字は動物の右。
/// 終わったとき: 水のスキンの `finishing` と同じ流れと時間で、座って縮み、ふくらんで弾ける。
extension StatusIcon {
    // MARK: - 待機中

    /// 待機中: 器の縁と、中に座った動物。白黒のテンプレート画像
    static func animalIdle(_ animal: Animal, style: Style) -> NSImage {
        let d = style.diameter
        let image = NSImage(size: NSSize(width: d, height: d), flipped: false) { rect in
            drawAnimalGlyph(animal, center: CGPoint(x: rect.midX, y: rect.midY), radius: d / 2, color: .black, corner: style.corner)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawAnimalGlyph(_ animal: Animal, center: CGPoint, radius: CGFloat, color: NSColor, corner: CGFloat) {
        guard radius > 0.2, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let m = ringMetrics(radius: radius)
        color.setStroke()
        let ring = containerPath(CGRect(x: center.x - m.ring + m.line / 2, y: center.y - m.ring + m.line / 2,
                                        width: (m.ring - m.line / 2) * 2, height: (m.ring - m.line / 2) * 2),
                                 diameter: radius * 2, corner: corner)
        ring.lineWidth = m.line
        ring.stroke()
        guard m.inner > 0 else { return }
        let r = animal.ringInner
        ctx.saveGState()
        containerPath(CGRect(x: center.x - m.inner, y: center.y - m.inner, width: m.inner * 2, height: m.inner * 2),
                      diameter: radius * 2, corner: corner).addClip()
        ctx.translateBy(x: center.x, y: center.y)
        let k = m.inner / r
        // 動物の形は y が下向きなので、上下を返す
        ctx.scaleBy(x: k, y: -k)
        // 丸い穴から顔を出す(頭の大きさと位置は調整パネル。体は丸の内側で切れる)
        let seat = AnimalCarry.seat(animal, origin: .zero, base: 1, face: 1)
        ctx.translateBy(x: seat.center.x, y: seat.center.y)
        ctx.scaleBy(x: seat.scale, y: seat.scale)
        drawAnimal(ctx, animal.shape(animal.sit(face: 1), scale: k * seat.scale), color: color)
        ctx.restoreGState()
    }

    /// 動物を塗り、目や線の所を切り抜く。outline があれば、塗る前にその中で縁取りを引く(縁取りも一緒に切り抜く)
    private static func drawAnimal(_ ctx: CGContext, _ shape: Animal.Shape, color: NSColor, outline: (() -> Void)? = nil) {
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        outline?()
        ctx.setFillColor(color.cgColor)
        for part in shape.fills {
            ctx.addPath(part)
            ctx.fillPath()
        }
        ctx.setBlendMode(.destinationOut)
        for cut in shape.cuts {
            ctx.addPath(cut)
            ctx.fillPath()
        }
        ctx.endTransparencyLayer()
    }

    // MARK: - 走っている間

    /// 動物の場所の幅(カプセルの左端。数字はこの右に置く)。動物ごとに一定の幅で、動物の大きさをこれに合わせる
    static func animalZone(_ animal: Animal, style: Style) -> CGFloat { (style.diameter * animal.tuning.zone).rounded() }

    /// カプセルの大きさ: 左に動物の場所、右に数字(水のカプセルより数字の左右の余白を詰める)
    static func animalSize(_ animal: Animal, for running: Running, style: Style) -> NSSize {
        let textWidth = attributed(running.text, fontSize: style.fontSize).size().width
        let d = style.diameter
        return NSSize(width: max(d, ceil(style.waterInset * 2 + animalZone(animal, style: style) + textWidth + d * 0.35)), height: d)
    }

    /// 走っている間: スキンなしと同じ水(残りの割合の水位、波、重なり、注がれる途中)の中で、
    /// 動物が左端の場所でその場で走る。数字は動物の右に白で。
    /// - Parameters:
    ///   - wave: 水面の動き(注がれる途中の高さも含む)
    ///   - width: これより狭くしない(休憩を数える間、幅を保つ)
    ///   - seat: 引っ張って戻ってきてすぐ、丸の所から走る所へ移る途中なら、その様子
    static func animalRunning(
        _ animal: Animal,
        _ running: Running,
        pose: Animal.Pose,
        wave: Wave = .still,
        textAlpha: CGFloat = 1,
        width: CGFloat = 0,
        seat: AnimalSeat? = nil,
        style: Style
    ) -> NSImage {
        let size = NSSize(width: max(animalSize(animal, for: running, style: style).width, width), height: style.diameter)
        return NSImage(size: size, flipped: false) { rect in
            drawAnimalCapsule(animal, running, pose: pose, wave: wave, textAlpha: textAlpha, seat: seat, in: rect, style: style)
            return true
        }
    }

    /// 引っ張って戻ってきてすぐの、丸の所から走る所へ移る途中。
    /// ringX は画像の中の丸の中心(画像は `revealed` の keep で左へずれて見えるので、その分だけ右)。
    /// progress が 0 なら、丸の中に座る形と同じ所と大きさ(引っ張る絵の最後とつながる)、1 ならふつうに走る所
    struct AnimalSeat {
        var ringX: CGFloat
        var progress: CGFloat
    }

    /// 動物の形(床なし、単位、y は下向き)を画像の点(y は上向き)へ移す置き方。
    /// 床に足を付ける分も含む(走る所ならカプセルの底、seat の丸の所なら丸の底)
    static func animalPlacement(
        _ animal: Animal, pose: Animal.Pose, in rect: CGRect, style: Style, seat: AnimalSeat? = nil
    ) -> CGAffineTransform {
        let run = animalRunPlacement(animal, pose: pose, in: rect, style: style)
        var origin = CGPoint(x: run.origin.x,
                             y: run.origin.y - AnimalCarry.floorDrop(animal, pose: pose, floor: run.floor) * run.scale)
        var scale = run.scale
        if let seat {
            // 待機中の丸の中に座るのと同じ置き方(`drawAnimalGlyph`・`AnimalCarry.seat`)
            let base = ringMetrics(radius: style.diameter / 2).inner / animal.ringInner
            let sit = animal.tuning.sitSize
            let seatScale = base * sit
            let seatOrigin = CGPoint(
                x: seat.ringX,
                y: rect.midY - base * animal.ringInner * (1 - sit)
                    - AnimalCarry.floorDrop(animal, pose: pose, floor: .ring) * seatScale
            )
            let e = seat.progress
            origin = CGPoint(x: seatOrigin.x + (origin.x - seatOrigin.x) * e, y: seatOrigin.y + (origin.y - seatOrigin.y) * e)
            scale = seatScale + (scale - seatScale) * e
        }
        return CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: scale, y: -scale)
    }

    private static func drawAnimalCapsule(
        _ animal: Animal,
        _ running: Running,
        pose: Animal.Pose,
        wave: Wave,
        textAlpha: CGFloat,
        seat: AnimalSeat?,
        in rect: CGRect,
        style: Style
    ) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let inner = rect.insetBy(dx: style.waterInset, dy: style.waterInset)
        guard inner.width > 0, inner.height > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        capsulePath(inner, style: style).addClip()
        let water = drawWater(running, wave: wave, in: inner, style: style)
        // 動物は、しっぽを除いた体が場所に収まる大きさ(高さいっぱい)。頭を場所の右端に寄せ、
        // しっぽは後ろへはみ出してカプセルの端で切れてよい。座る形は背が高いので、その分だけ小さくする。
        // 大きさと位置は調整パネルで動物ごとに変える。小さくしても足もとはカプセルの底に付けたまま
        let zoneEnd = animalRunPlacement(animal, pose: pose, in: rect, style: style).zoneEnd
        let place = animalPlacement(animal, pose: pose, in: rect, style: style, seat: seat)
        let k = place.a
        let shape = animal.shape(pose, floor: .none, scale: k)
        // 動物はメニューバーのアイコンと同じ色(暗いメニューバーなら白)。数字とは場所が分かれているので重ならない。
        // 水に重なる所だけ、道の色の細い縁取り(暗いメニューバーの白い動物を、明るい水の上でも見せる)
        ctx.saveGState()
        ctx.concatenate(place)
        drawAnimal(ctx, shape, color: inkColor(style), outline: water.isEmpty ? nil : {
            ctx.saveGState()
            ctx.concatenate(place.inverted())
            water.addClip()
            ctx.concatenate(place)
            ctx.setStrokeColor(trailColor(style).cgColor)
            ctx.setLineWidth(Self.animalOutline * 2 / k)
            ctx.setLineJoin(.round)
            for part in shape.fills {
                ctx.addPath(part)
                ctx.strokePath()
            }
            ctx.restoreGState()
        })
        ctx.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        stroke(capsulePath(rect.insetBy(dx: style.rimWidth / 2, dy: style.rimWidth / 2), style: style), style: style)
        if textAlpha > 0.01, !running.text.isEmpty {
            let textRect = CGRect(x: zoneEnd, y: rect.minY, width: max(0, rect.maxX - style.waterInset - zoneEnd), height: rect.height)
            drawLabel(running.text, in: textRect, fontSize: style.fontSize, colors: style.water, style: style, alpha: textAlpha)
        }
    }

    /// 走る動物の置き方(rect はカプセルの画像の範囲。y は上向き)。
    /// 単位の座標の原点を origin に置き、scale 倍して上下を返す。床は floor。数字は zoneEnd から右に置く。
    /// 動物は、しっぽを除いた体が場所に収まる大きさ(高さいっぱい)。頭を場所の右端に寄せる
    static func animalRunPlacement(
        _ animal: Animal, pose: Animal.Pose, in rect: CGRect, style: Style
    ) -> (origin: CGPoint, scale: CGFloat, floor: Animal.Floor, zoneEnd: CGFloat) {
        let inner = rect.insetBy(dx: style.waterInset, dy: style.waterInset)
        let zone = min(animalZone(animal, style: style), max(inner.width, 0))
        let zoneEnd = inner.minX + zone
        let bounds = animal.runBodyBounds
        let poseBounds = animal.bounds(of: [pose])
        let tune = animal.tuning
        let k = min(zone / bounds.width, inner.height / bounds.height, inner.height * 0.96 / poseBounds.height) * tune.runSize
        return (CGPoint(x: zoneEnd - 0.4 - bounds.maxX * k + tune.runX, y: inner.midY + tune.runY), k,
                .flat(inner.height / 2 / k - 0.25), zoneEnd)
    }

    /// 待機中の丸から開くとき、動物が見えているように残す幅(画像の左端から)。開く途中は、この幅までは
    /// 動物を丸の所に置いたまま左へ広げ、そのあとは動物を左端に乗せて広げる(`revealed` の keep)
    static func animalRevealKeep(_ animal: Animal, style: Style) -> CGFloat {
        style.waterInset + animalZone(animal, style: style) + 1
    }

    /// 水に重なった動物の縁取りの、外にはみ出す太さ(pt)
    static let animalOutline: CGFloat = 0.5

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
                drawAnimalCapsule(animal, Running(text: text ?? "", level: 0, layers: 1),
                                  pose: Animal.Pose.mix(stopPose, animal.sit, u), wave: .still,
                                  textAlpha: 1 - u, seat: nil, in: CGRect(x: center.x - w / 2, y: circle.minY, width: w, height: d),
                                  style: style)
            } else if t < finishPopTime {
                // 座った動物の入った丸が、風船のように震えながらふくらむ
                let s = swelling(at: t, swell: finishSwell(pop: pop))
                NSGraphicsContext.saveGraphicsState()
                concatScale(s.scaleX, around: center, scaleY: s.scaleY, shiftX: s.shake)
                drawAnimalCapsule(animal, Running(text: "", level: 0, layers: 1), pose: animal.sit, wave: .still,
                                  textAlpha: 0, seat: nil, in: circle, style: style)
                NSGraphicsContext.restoreGraphicsState()
            } else if t < CGFloat(finishBurstEnd) {
                drawBurst(at: t, in: rect, style: style, pop: pop)
            }
            return true
        }
    }
}
