import AppKit
import SwiftUI

/// 動物スキンの引っ張る形。動物だけをつまんで運び、器の縁(空の丸)はメニューバーの位置に残る。
/// 動物は首の後ろをつままれ、頭は引っ張った方を向く(調整パネルでオフなら、アイコンの方を向いてぶら下がる)。
/// 左右は鏡写しに同じ動き。動かした向きと逆に揺れる。デスクトップでは大きく見せる。
/// 丸から動物の足もとまで薄い道が伸び、離すと動物は向きを変えて道を駆け上がり、縁の中へ飛び込む。
struct CarriedAnimal: View {
    let animal: Animal
    let model: DragModel
    /// 根元(縁)の中心。離したあとは横へ滑ることがある
    let origin: CGPoint
    let shape: (distance: CGFloat, angle: CGFloat, stretch: CGFloat, shift: CGFloat)
    let date: Date

    var body: some View {
        Canvas { context, _ in
            let ink = model.ink
            let metrics = StatusIcon.ringMetrics(radius: model.rootRadius)
            guard metrics.inner > 0 else { return }
            // 走ったままメニューバーに入るときは座らない(入れ替えるまで、丸の中で走り続ける)
            let landed = !model.isDragging && model.release != nil && shape.distance <= 0.5 && model.animalReturn?.landing == nil
            // 縁。飛び込んだあとは引っ張った向きに沿って弾む
            let wobble = landed ? 1 + (shape.stretch - 1) * 0.3 : 1
            let ringRadius = (metrics.ring - metrics.line / 2) * wobble
            let ring = Path(ellipseIn: CGRect(x: origin.x - ringRadius, y: origin.y - ringRadius,
                                              width: ringRadius * 2, height: ringRadius * 2))
            context.stroke(ring, with: .color(ink), lineWidth: metrics.line)

            let base = metrics.inner / animal.ringInner * wobble
            if landed {
                // 縁の中に座る。メニューバーの待機中のアイコンと同じ形
                var inside = context
                inside.clip(to: Path(ellipseIn: CGRect(x: origin.x - metrics.inner * wobble,
                                                       y: origin.y - metrics.inner * wobble,
                                                       width: metrics.inner * 2 * wobble, height: metrics.inner * 2 * wobble)))
                let seat = AnimalCarry.seat(animal, origin: origin, base: base)
                let transform = CGAffineTransform(translationX: seat.center.x, y: seat.center.y).scaledBy(x: seat.scale, y: seat.scale)
                let shape = animal.shape(animal.sit, scale: seat.scale)
                inside.drawLayer { layer in
                    for part in shape.fills {
                        layer.fill(Path(part).applying(transform), with: .color(ink))
                    }
                    layer.blendMode = .destinationOut
                    for cut in shape.cuts {
                        layer.fill(Path(cut).applying(transform), with: .color(.black))
                    }
                }
                return
            }

            let time = date.timeIntervalSinceReferenceDate
            // 離したあと: その場で向きを変え、道を駆け上がり、丸の縁から中へ飛び込む
            if !model.isDragging, let release = model.release, let back = model.animalReturn {
                let t = CGFloat(date.timeIntervalSince(release.date))
                if t < back.turn + back.run + back.hop || back.landing != nil {
                    let start = AnimalCarry.ringPoint(center: origin, radius: model.rootRadius, toward: back.end)
                    let control = AnimalCarry.control(start, back.end)
                    // 道の上の k の所を走るときの置き方(足が道に乗るよう、体は道から背中の側へ上げる)
                    func running(at k: CGFloat) -> (center: CGPoint, angle: CGFloat, mirror: Bool, scale: CGFloat) {
                        let along = AnimalCarry.point(start, control, back.end, k)
                        let scale = base * AnimalCarry.grow(animal, hypot(along.x - origin.x, along.y - origin.y))
                        let tangent = AnimalCarry.tangent(start, control, back.end, max(k, 0.02))
                        let angle = AnimalCarry.orientation(heading: atan2(-tangent.y, -tangent.x), mirror: back.runsLeft)
                        let lift = animal.runFeet * scale
                        return (CGPoint(x: along.x + sin(angle) * lift, y: along.y - cos(angle) * lift), angle, back.runsLeft, scale)
                    }
                    func lerp(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat) -> CGFloat { a + (b - a) * e }
                    func lerpPoint(_ a: CGPoint, _ b: CGPoint, _ e: CGFloat) -> CGPoint {
                        CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e)
                    }
                    let endPhase = back.endPhase
                    let k: CGFloat, center: CGPoint, angle: CGFloat, flip: CGFloat, scale: CGFloat
                    let pivot: CGPoint, pose: Animal.Pose
                    /// 縁と影の濃さ。丸に飛び込みながら消し、メニューバーの動物に溶け込ませる
                    let tint: CGFloat
                    if t < back.turn {
                        // ぶら下がった形から、足を道に下ろし、走る向きへ体を回す。
                        // 左へ走るときは、横幅を 1 → 0 → -1 と縮めて、くるりと振り返るように見せる
                        let e = Easing.smooth(t / back.turn)
                        let to = running(at: 1)
                        k = 1
                        center = lerpPoint(back.scruff, to.center, e)
                        angle = lerp(back.sway, to.angle, e)
                        // 今の向きから走る向きへ。逆向きなら横幅を縮めて、くるりと振り返るように見せる
                        flip = lerp(back.facing, to.mirror ? -1 : 1, e)
                        scale = lerp(back.scale, to.scale, e)
                        pivot = lerpPoint(animal.scruff, .zero, e)
                        pose = Animal.Pose.mix(animal.hold, animal.run[Int(animal.crouchIndex)], e)
                        tint = 1
                    } else if t < back.turn + back.run {
                        // 走り出しと丸の手前はゆっくり、途中は速く。足は進んだ道のりに合わせて動かす
                        let u = (t - back.turn) / back.run
                        let s = (1 - cos(.pi * u)) / 2
                        k = 1 - s
                        let at = running(at: k)
                        center = at.center
                        angle = at.angle
                        flip = at.mirror ? -1 : 1
                        scale = at.scale
                        pivot = .zero
                        pose = animal.runPose(phase: animal.crouchIndex + s * (endPhase - animal.crouchIndex))
                        tint = 1
                    } else if let offset = back.landing {
                        // タイマーが始まる: 走ったまま、メニューバーで走る所へ入る。右を向き、メニューバーの大きさと
                        // 置き方に合わせながら、メニューバーの色に溶け込む。入ったらメニューバーの動物がそのまま走り続ける
                        let hopTime = t - back.turn - back.run
                        let e = Easing.smooth(min(1, hopTime / back.hop))
                        let from = running(at: 0)
                        pose = animal.runPose(phase: endPhase + hopTime * AnimalReturn.hopSpeed)
                        let target = AnimalCarry.landing(animal, origin: origin, rootRadius: model.rootRadius,
                                                         offset: offset, pose: pose)
                        k = 0
                        center = lerpPoint(from.center, target.center, e)
                        angle = from.angle * (1 - e)
                        flip = lerp(from.mirror ? -1 : 1, 1, e)
                        scale = lerp(from.scale, target.scale, e)
                        // 床に足を付ける分だけ、少しずつ下ろす
                        pivot = CGPoint(x: 0, y: -target.drop * e)
                        tint = 1 - e
                    } else {
                        // 丸の縁から中へ。小さくなりながら座る向き(右)に振り返り、メニューバーの色に溶け込む
                        let e = Easing.smooth(min(1, (t - back.turn - back.run) / back.hop))
                        let hop = AnimalCarry.hopIn(animal, from: running(at: 0),
                                                    seat: AnimalCarry.seat(animal, origin: origin, base: base),
                                                    endPhase: endPhase, e: e)
                        k = 0
                        center = hop.center
                        angle = hop.angle
                        flip = hop.flip
                        scale = hop.scale
                        pivot = hop.pivot
                        pose = hop.pose
                        tint = 1 - e
                    }
                    AnimalCarry.drawPath(in: context, start, control, back.end, upTo: k, color: Color(nsColor: model.trailColor))
                    let transform = AnimalCarry.Frame(center: center, angle: angle, flip: flip, scale: scale,
                                                      pivot: pivot, pose: pose).transform
                    AnimalCarry.drawAnimal(in: context, animal.shape(pose, floor: .none, scale: scale), transform,
                                     fill: model.inkColor, edge: model.trailColor, amount: tint)
                    return
                }
            }

            // つまんで運ぶ。縁の近くでは座った形に近づけ、つまむ所も体の真ん中に寄せる。
            // 離れている間は、矢印に隠れないよう矢印の先の少し左下をつまみ、頭を引っ張った方(またはアイコンの方)へ向ける。
            // 丸から動物の足もとまで、薄い道が伸びる(離すと動物がここを駆け上がって戻る)
            let near = min(max(1 - shape.distance / 40, 0), 1)
            let blend = Easing.smooth(near)
            let pose = Animal.Pose.mix(animal.hold, animal.sit, blend)
            let anchor = CGPoint(x: animal.scruff.x * (1 - blend), y: animal.scruff.y * (1 - blend))
            let away = 1 - blend
            let hang = AnimalCarry.hang(animal, model: model, origin: origin, distance: shape.distance, angle: shape.angle, away: away)
            let scale = hang.scale
            let sway = model.swing(at: date) + 0.08 * CGFloat(sin(time * 3))
                + AnimalCarry.heading(from: hang.scruff, origin: origin, outward: Tuning.shared.animalHeadsOut)
            // 縁の近くでは、丸の中に座る形(右向き)へ戻していく
            let flip = 1 + (AnimalCarry.facing(model, at: date) - 1) * away
            let transform = AnimalCarry.hangTransform(scruff: hang.scruff, scale: scale, sway: sway * away, anchor: anchor,
                                                      flip: abs(flip) < 0.02 ? 0.02 : flip)
            if shape.distance > 14 {
                let end = animal.holdFeet.applying(transform)
                let start = AnimalCarry.ringPoint(center: origin, radius: model.rootRadius, toward: end)
                AnimalCarry.drawPath(in: context, start, AnimalCarry.control(start, end), end, upTo: 1,
                                  color: Color(nsColor: model.trailColor), opacity: min(1, (shape.distance - 14) / 20))
            }
            AnimalCarry.drawAnimal(in: context, animal.shape(pose, floor: .none, scale: scale), transform,
                             fill: model.inkColor, edge: model.trailColor, amount: away)
        }
    }
}

/// 動物スキンで、つまんだ動物と道の置き方(オーバーレイの座標、y は下向き)。
enum AnimalCarry {
    /// 待機中の丸の中に座る大きさ(1 単位が何ポイントか)
    static func base(_ animal: Animal, rootRadius: CGFloat) -> CGFloat {
        StatusIcon.ringMetrics(radius: rootRadius).inner / animal.ringInner
    }

    /// 離したあとの動物の置き方。単位の座標の pivot を center に置き、angle だけ回して scale 倍する。
    /// flip が負なら左右を返す(0 に近づけると横幅が縮み、くるりと振り返って見える)
    struct Frame {
        var center: CGPoint
        var angle: CGFloat
        var flip: CGFloat
        var scale: CGFloat
        var pivot: CGPoint
        var pose: Animal.Pose

        var transform: CGAffineTransform {
            CGAffineTransform(translationX: center.x, y: center.y)
                .rotated(by: angle)
                .scaledBy(x: scale * (abs(flip) < 0.02 ? 0.02 : flip), y: scale)
                .translatedBy(x: -pivot.x, y: -pivot.y)
        }
    }

    /// 丸の縁から中へ飛び込んで座る間(e は 0 → 1)。小さくなりながら座る向き(右)に振り返る
    static func hopIn(
        _ animal: Animal, from: (center: CGPoint, angle: CGFloat, mirror: Bool, scale: CGFloat),
        seat: (center: CGPoint, scale: CGFloat), endPhase: CGFloat, e: CGFloat
    ) -> Frame {
        let pose = Animal.Pose.mix(animal.runPose(phase: endPhase), animal.sit, e)
        return Frame(
            center: CGPoint(x: from.center.x + (seat.center.x - from.center.x) * e,
                            y: from.center.y + (seat.center.y - from.center.y) * e),
            angle: from.angle * (1 - e),
            flip: from.mirror ? -cos(.pi * e) : 1,
            scale: from.scale + (seat.scale - from.scale) * e,
            // 形は床なしで描くので、丸の底に足を付ける分を少しずつ下ろす。最後は丸の中に座った絵とぴったり重なる
            pivot: CGPoint(x: 0, y: -floorDrop(animal, pose: pose, floor: .ring) * e),
            pose: pose
        )
    }

    /// 床なしで置いた形を、floor に足を付けるために下ろす量(単位)
    static func floorDrop(_ animal: Animal, pose: Animal.Pose, floor: Animal.Floor) -> CGFloat {
        func box(_ parts: [CGPath]) -> CGRect { parts.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) } }
        return box(animal.parts(pose, floor: floor)).minY - box(animal.parts(pose, floor: .none)).minY
    }

    /// 待機中の丸の中に座る所と大きさ。座る大きさ(調整パネル)を変えても足もとは丸の底に付けたまま
    static func seat(_ animal: Animal, origin: CGPoint, base: CGFloat) -> (center: CGPoint, scale: CGFloat) {
        let sit = animal.tuning.sitSize
        return (CGPoint(x: origin.x, y: origin.y + base * animal.ringInner * (1 - sit)), base * sit)
    }

    /// 持ち上げると大きく見せる(丸から 70pt 離れるまでに 2.3 倍。つまんだときの大きさは調整パネルで変える)
    static func grow(_ animal: Animal, _ distance: CGFloat) -> CGFloat {
        1 + (2.3 * animal.tuning.carrySize - 1) * min(1, distance / 70)
    }

    /// つまんでいる所(動物の首の後ろ)の位置と大きさ。矢印の先の少し左下
    static func hang(
        _ animal: Animal, model: DragModel, origin: CGPoint? = nil, distance: CGFloat, angle: CGFloat, away: CGFloat = 1
    ) -> (scruff: CGPoint, scale: CGFloat) {
        let origin = origin ?? model.origin
        let scale = base(animal, rootRadius: model.rootRadius) * grow(animal, distance)
        let tip = CGPoint(x: origin.x + cos(angle) * distance, y: origin.y + sin(angle) * distance)
        return (CGPoint(x: tip.x - 1.1 * scale * away, y: tip.y + 0.6 * scale * away), scale)
    }

    /// メニューバーで走る動物の、オーバーレイでの置き方(単位の原点の位置と大きさ)。
    /// offset は画像の絵のずれ(`AnimalReturn.landing`)。drop は床に足を付けるために下ろす量(単位)
    static func landing(
        _ animal: Animal, origin: CGPoint, rootRadius: CGFloat, offset: CGFloat, pose: Animal.Pose
    ) -> (center: CGPoint, scale: CGFloat, drop: CGFloat) {
        let style = StatusIcon.Style(tuning: .shared, dark: false, water: Water.standardColors)
        let d = style.diameter
        let place = StatusIcon.animalRunPlacement(animal, pose: pose, in: CGRect(x: 0, y: 0, width: 1000, height: d), style: style)
        // 画像は丸と同じ所(左端が丸の左端)にあり、y は上向き
        let left = origin.x - d / 2 + offset
        let top = origin.y - d / 2
        return (CGPoint(x: left + place.origin.x, y: top + d - place.origin.y), place.scale,
                floorDrop(animal, pose: pose, floor: place.floor))
    }

    /// 丸の縁の、p の方向の点
    static func ringPoint(center: CGPoint, radius: CGFloat, toward p: CGPoint) -> CGPoint {
        let r = StatusIcon.ringMetrics(radius: radius).ring
        let dx = p.x - center.x, dy = p.y - center.y
        let length = max(hypot(dx, dy), 0.001)
        return CGPoint(x: center.x + dx / length * r, y: center.y + dy / length * r)
    }

    /// 頭の向きの回転(ラジアン。y は下向きなので正は時計回り)。つままれた形は頭が真上。
    /// - outward: 頭を引っ張った方(丸から離れる方)へ向ける。真下に引けば頭が下になる。
    ///   オフなら頭をアイコンの方へ向け、真下に引けば 0(まっすぐぶら下がる)。傾きは 65° まで
    static func heading(from scruff: CGPoint, origin: CGPoint, outward: Bool) -> CGFloat {
        let toward = outward
            ? atan2(scruff.y - origin.y, scruff.x - origin.x)
            : atan2(origin.y - scruff.y, origin.x - scruff.x)
        var r = toward + .pi / 2
        while r > .pi { r -= 2 * .pi }
        while r <= -.pi { r += 2 * .pi }
        return outward ? r : min(max(r, -1.13), 1.13)
    }

    /// 左右の向き(1: 右向き、-1: 左右を返して左向き)。向きが変わったときは 0.2 秒で振り返る(途中は横幅が縮む)
    static func facing(_ model: DragModel, at date: Date) -> CGFloat {
        let target: CGFloat = model.facesLeft ? -1 : 1
        let e = Easing.smooth(CGFloat(min(1, max(0, date.timeIntervalSince(model.facingChanged)) / 0.2)))
        return -target * cos(.pi * e)
    }

    /// 道(2 次曲線)のおおよその長さ
    static func length(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint) -> CGFloat {
        var total: CGFloat = 0
        var previous = a
        for i in 1...12 {
            let p = point(a, c, b, CGFloat(i) / 12)
            total += hypot(p.x - previous.x, p.y - previous.y)
            previous = p
        }
        return total
    }

    /// つままれた動物を描く変換: anchor(単位)を scruff に置き、sway だけ回す。flip が負なら左右を返す
    static func hangTransform(
        scruff: CGPoint, scale: CGFloat, sway: CGFloat, anchor: CGPoint, flip: CGFloat = 1
    ) -> CGAffineTransform {
        CGAffineTransform(translationX: scruff.x, y: scruff.y)
            .rotated(by: sway)
            .scaledBy(x: scale * flip, y: scale)
            .translatedBy(x: -anchor.x, y: -anchor.y)
    }

    /// 道を少しだけ曲げる点: 真ん中から、長さの 12% だけ下へふくらむ側へ
    static func control(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = hypot(dx, dy)
        guard length > 0.001 else { return a }
        var nx = -dy / length, ny = dx / length
        if ny < 0 { nx = -nx; ny = -ny }
        return CGPoint(x: (a.x + b.x) / 2 + nx * length * 0.12, y: (a.y + b.y) / 2 + ny * length * 0.12)
    }

    static func point(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
    }

    static func tangent(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: 2 * (1 - t) * (c.x - a.x) + 2 * t * (b.x - c.x), y: 2 * (1 - t) * (c.y - a.y) + 2 * t * (b.y - c.y))
    }

    /// 進む向き(ラジアン)へ走る形(右向き)を向ける回転と、左右を返すか。
    /// 真上や真下は走っているように見えないので、傾きは 65° まで
    static func orientation(heading: CGFloat) -> (angle: CGFloat, mirror: Bool) {
        let mirror = cos(heading) < 0
        return (orientation(heading: heading, mirror: mirror), mirror)
    }

    /// 左右を決めたまま、進む向きへ向ける回転。道が真上・真下をまたいでも左右は返さず、傾きは 65° で止める
    static func orientation(heading: CGFloat, mirror: Bool) -> CGFloat {
        let limit: CGFloat = 1.13
        let angle = mirror ? atan2(sin(heading), -cos(heading)) : atan2(sin(heading), cos(heading))
        let clamped = min(max(angle, -limit), limit)
        return mirror ? -clamped : clamped
    }

    /// 道を駆け上がるとき左を向くか。走り出す前に一度だけ決め、戻る間は変えない(曲がった道が途中で真上をまたいでも
    /// 左右に返らないように)。道がほぼ真上へ向かうときは、今向いている向きのまま走る
    static func runsLeft(from end: CGPoint, to start: CGPoint, facing: CGFloat) -> Bool {
        let dx = start.x - end.x
        let length = hypot(dx, start.y - end.y)
        guard abs(dx) > length * 0.25 else { return facing < 0 }
        return dx < 0
    }

    /// つまんだ動物。メニューバーと同じ色(白か黒)に、道と同じ色の細い縁と、狭くくっきりした影を付けて、
    /// 白いウィンドウの上でも暗いウィンドウの上でも形が見えるようにする。
    /// amount: 縁と影の濃さ(丸の近くや、丸へ飛び込むときは 0 に向かって消す)
    static func drawAnimal(
        in context: GraphicsContext, _ shape: Animal.Shape, _ transform: CGAffineTransform,
        fill: NSColor, edge: NSColor, amount: CGFloat
    ) {
        let paths = shape.fills.map { Path($0).applying(transform) }
        var shadowed = context
        if amount > 0.01 {
            shadowed.addFilter(.shadow(color: .black.opacity(0.55 * amount), radius: 0.3, x: 0, y: 1.2))
        }
        shadowed.drawLayer { layer in
            if amount > 0.01 {
                // 縁: 部品ごとに太い線を引いてから上を塗る(部品どうしの継ぎ目の線は塗りで隠れ、外側の 0.55pt だけ残る)
                var edges = layer
                edges.opacity = amount
                edges.drawLayer { edges in
                    for path in paths {
                        edges.stroke(path, with: .color(Color(nsColor: edge)), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
                    }
                }
            }
            for path in paths {
                layer.fill(path, with: .color(Color(nsColor: fill)))
            }
            // 目や線の所を、縁ごと切り抜く(後ろの色が透ける)
            layer.blendMode = .destinationOut
            for cut in shape.cuts {
                layer.fill(Path(cut).applying(transform), with: .color(.black))
            }
        }
    }

    /// 丸から t までの薄い道。丸の側は細く、動物の側は太い。道の色を薄く重ね、縁を少しぼかす
    static func drawPath(
        in context: GraphicsContext, _ a: CGPoint, _ c: CGPoint, _ b: CGPoint, upTo t: CGFloat,
        color: Color, opacity: CGFloat = 1
    ) {
        guard t > 0.01, opacity > 0.01 else { return }
        var band = context
        band.opacity = 0.4 * opacity
        band.addFilter(.blur(radius: 0.35))
        let steps = max(2, Int(hypot(b.x - a.x, b.y - a.y) * t / 0.5))
        band.drawLayer { layer in
            for i in 0...steps {
                let s = t * CGFloat(i) / CGFloat(steps)
                let p = point(a, c, b, s)
                let r = 0.7 + 1.3 * s
                layer.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color))
            }
        }
    }
}

/// 動物スキンで、離したあと動物が丸へ戻る動きの値。
struct AnimalReturn {
    /// 向きを変える時間、道を駆け上がる時間、丸へ飛び込む時間(秒)
    var turn: CGFloat
    var run: CGFloat
    var hop: CGFloat
    /// 道を駆け上がるとき左を向くか(戻る間は変えない)
    var runsLeft: Bool
    /// 道の終わりまで走ったときの、走る形の番号
    var endPhase: CGFloat
    /// タイマーが始まるなら、メニューバーで走る所へ走ったまま入る(値は絵のずれ。`DragController.end`)。nil なら丸の中に座る
    var landing: CGFloat?
    /// メニューバーに入ったときの走る形の番号。メニューバーではここから走り続ける
    var landingPhase: CGFloat
    /// 丸に飛び込む間に、1 秒に進む走る形の数(メニューバーで走り出す速さ)
    static let hopSpeed: CGFloat = 8
    /// 離したときにつまんでいた所、大きさ、傾き
    var scruff: CGPoint
    var scale: CGFloat
    var sway: CGFloat
    /// 離したときの左右の向き(1: 右向き、-1: 左向き)
    var facing: CGFloat
    /// 道の終わり(離したときの動物の後ろ足の先)
    var end: CGPoint
}
