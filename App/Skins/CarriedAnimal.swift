import AppKit
import SwiftUI

/// 動物スキンの引っ張る形。動物だけをつまんで運び、器の縁(空の丸)はメニューバーの位置に残る。
/// 動物は矢印に隠れないよう矢印の先の少しアイコン寄りにいて、頭は引っ張った方(矢印の方)を向き、体はアイコンの方へ伸びる
/// (調整パネルでオフなら、頭をアイコンの方へ向ける)。
/// 左右は鏡写しに同じ動き。動かした向きと逆に揺れる。デスクトップでは大きく見せる。
/// 丸から動物の足もとまで薄い道が伸び、離すと動物は向きを変えて道を駆け上がり、縁の中へ飛び込んで座る。
/// タイマーが始まるときは、ぴょんと飛び込んでかがんだ形で入り、メニューバーでカプセルが開くとそのまま走り出す。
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
            let landed = !model.isDragging && model.release != nil && shape.distance <= 0.5
            // 縁。飛び込んだあとは引っ張った向きに沿って弾む
            let wobble = landed ? 1 + (shape.stretch - 1) * 0.3 : 1
            let ringRadius = (metrics.ring - metrics.line / 2) * wobble
            // 器の形はメニューバーのアイコンと同じ(角の丸みは調整パネル)
            let corner = Tuning.shared.iconCorner, diameter = model.rootRadius * 2 * wobble
            func container(_ half: CGFloat, radius: CGFloat? = nil) -> Path {
                let rect = CGRect(x: origin.x - half, y: origin.y - half, width: half * 2, height: half * 2)
                return Path(roundedRect: rect, cornerRadius: radius ?? StatusIcon.containerRadius(rect, diameter: diameter, corner: corner),
                            style: .circular)
            }
            let ring = container(ringRadius)
            context.stroke(ring, with: .color(ink), lineWidth: metrics.line)

            let base = metrics.inner / animal.ringInner * wobble
            if landed {
                // 縁の中に座る(メニューバーの待機中のアイコンと同じ形)。タイマーが始まるならかがんだ形のまま、
                // メニューバーに入れ替わってカプセルが開くのを待つ
                var inside = context
                inside.clip(to: container(metrics.inner * wobble))
                let starting = model.animalReturn?.landing != nil
                // 取り消して飛び込んだときは、全身で座ってから、顔を出す(メニューバーの待機中の絵へつなぐ)
                let sinceLanding = model.release.map { CGFloat(date.timeIntervalSince($0.date)) - model.impactTime } ?? 0
                let face = starting ? 0 : AnimalCarry.faceAmount(afterLanding: sinceLanding)
                let seat = AnimalCarry.seat(animal, origin: origin, base: base, face: face)
                let transform = CGAffineTransform(translationX: seat.center.x, y: seat.center.y).scaledBy(x: seat.scale, y: seat.scale)
                let shape = animal.shape(AnimalCarry.landingPose(animal, starting: starting, face: face), scale: seat.scale)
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
                if t < back.turn + back.run + back.hop {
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
                        center = lerpPoint(back.at, to.center, e)
                        angle = lerp(back.sway, to.angle, e)
                        // 今の向きから走る向きへ。逆向きなら横幅を縮めて、くるりと振り返るように見せる
                        flip = lerp(back.facing, to.mirror ? -1 : 1, e)
                        scale = lerp(back.scale, to.scale, e)
                        pivot = lerpPoint(back.anchor, .zero, e)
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
                    } else if back.landing != nil {
                        // タイマーが始まる: 器の手前からぴょんと飛び込み、かがんだ形で着地する(そのまま走り出す形)
                        let e = Easing.smooth(min(1, (t - back.turn - back.run) / back.hop))
                        let hop = AnimalCarry.crouchIn(animal, from: running(at: 0),
                                                       seat: AnimalCarry.seat(animal, origin: origin, base: base),
                                                       endPhase: endPhase, arc: back.arc, e: e)
                        k = 0
                        center = hop.center
                        angle = hop.angle
                        flip = hop.flip
                        scale = hop.scale
                        pivot = hop.pivot
                        pose = hop.pose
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

            // 運ぶ。縁の近くでは座った形に近づけ、矢印とのすき間も 0 に寄せる。
            // 丸から動物の足もとまで、薄い道が伸びる(離すと動物がここを駆け上がって戻る)
            let near = min(max(1 - shape.distance / 40, 0), 1)
            let blend = Easing.smooth(near)
            // 引っ張り始めは、メニューバーの顔を出した絵から始めて、穴から引き抜くように全身へ引いていく
            let face = AnimalCarry.faceAmount(distance: shape.distance)
            let pose = Animal.Pose.mix(animal.hold, animal.sit(face: face), blend)
            let away = 1 - blend
            // 縁の近くでは、丸の中に座る形(右向き)へ戻していく
            let flip = 1 + (AnimalCarry.facing(model, at: date) - 1) * away
            let carry = AnimalCarry.carry(animal, model: model, origin: origin, distance: shape.distance, angle: shape.angle,
                                          swing: model.swing(at: date) + 0.08 * CGFloat(sin(time * 3)),
                                          facing: abs(flip) < 0.02 ? 0.02 : flip, away: away)
            let scale = carry.scale
            let transform = AnimalCarry.emerge(animal, pose: pose, carry: carry.transform, origin: origin, base: base, face: face)
            var carried = context
            if let clip = AnimalCarry.faceClip(inner: metrics.inner, face: face) {
                // 穴を広げるときは、角の丸みも同じ割合で大きくする
                let inner = container(metrics.inner).boundingRect
                let radius = StatusIcon.containerRadius(inner, diameter: diameter, corner: corner) * clip / metrics.inner
                carried.clip(to: container(clip, radius: radius))
            }
            if shape.distance > 14 {
                let end = animal.holdFeet.applying(transform)
                let start = AnimalCarry.ringPoint(center: origin, radius: model.rootRadius, toward: end)
                AnimalCarry.drawPath(in: carried, start, AnimalCarry.control(start, end), end, upTo: 1,
                                  color: Color(nsColor: model.trailColor), opacity: min(1, (shape.distance - 14) / 20))
            }
            // 顔を出している間は、描く大きさに合わせて目の最小の大きさを決める(メニューバーの絵と同じ目にする)
            let drawnScale = face > 0 ? hypot(transform.a, transform.b) : scale
            AnimalCarry.drawAnimal(in: carried, animal.shape(pose, floor: .none, scale: drawnScale), transform,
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

    /// 器の縁から中へ、ぴょんと飛び込んでかがむ間(e は 0 → 1)。回らずに少し上へ弧を描き、小さくなりながら
    /// 右向きに振り返って、最後は器の中でかがんだ絵とぴったり重なる(メニューバーではこの形から走り出す)。
    /// 体のまま回すと宙返りになり、ペンギンなどには不自然なので回さない
    static func crouchIn(
        _ animal: Animal, from: (center: CGPoint, angle: CGFloat, mirror: Bool, scale: CGFloat),
        seat: (center: CGPoint, scale: CGFloat), endPhase: CGFloat, arc lift: CGFloat = 1, e: CGFloat
    ) -> Frame {
        let crouch = animal.runPose(phase: animal.crouchIndex)
        let pose = Animal.Pose.mix(animal.runPose(phase: endPhase), crouch, Easing.smooth(min(1, e * 1.4)))
        // 縁を早めに越えて、残りは器の中で弧の頂上から下りる
        let arc = sin(.pi * e) * seat.scale * 3 * lift
        let move = 1 - (1 - e) * (1 - e)
        return Frame(
            center: CGPoint(x: from.center.x + (seat.center.x - from.center.x) * move,
                            y: from.center.y + (seat.center.y - from.center.y) * move - arc),
            angle: from.angle * (1 - e),
            flip: from.mirror ? -cos(.pi * e) : 1,
            scale: from.scale + (seat.scale - from.scale) * e,
            pivot: CGPoint(x: 0, y: -floorDrop(animal, pose: pose, floor: .ring) * e),
            pose: pose
        )
    }

    /// 飛び込んだあと器の中で待つ形。タイマーが始まるなら走り出す前のかがんだ形、取り消しなら座る形(face は顔の出し具合)
    static func landingPose(_ animal: Animal, starting: Bool, face: CGFloat) -> Animal.Pose {
        starting ? animal.runPose(phase: animal.crouchIndex) : animal.sit(face: face)
    }

    /// 床なしで置いた形を、floor に足を付けるために下ろす量(単位)
    static func floorDrop(_ animal: Animal, pose: Animal.Pose, floor: Animal.Floor) -> CGFloat {
        func box(_ parts: [CGPath]) -> CGRect { parts.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) } }
        return box(animal.parts(pose, floor: floor)).minY - box(animal.parts(pose, floor: .none)).minY
    }

    /// 待機中の丸の中に座る所と大きさ(丸の底に座らせた形の単位の原点を置く所と、1 単位の大きさ)。
    /// face が 0 なら全身で座る: 座る大きさ(調整パネル)を変えても足もとは丸の底に付けたまま。
    /// face が 1 なら丸い穴から顔を出す: 頭の中心を調整パネルの位置へ動かし、顔の大きさの倍率で描く
    /// (丸の内側で切り抜くので、体は丸の底で切れる)。間は 2 つの置き方の間
    static func seat(_ animal: Animal, origin: CGPoint, base: CGFloat, face: CGFloat = 0) -> (center: CGPoint, scale: CGFloat) {
        let tuning = animal.tuning
        let r = animal.ringInner
        let sit = tuning.sitSize
        let plain = (center: CGPoint(x: origin.x, y: origin.y + base * r * (1 - sit)), scale: base * sit)
        guard face > 0 else { return plain }
        let head = animal.sitHead.center
        let zoom = tuning.faceSize
        let target = CGPoint(x: head.x + tuning.faceX * r, y: head.y + tuning.faceY * r)
        let center = CGPoint(x: origin.x + base * (target.x - zoom * head.x), y: origin.y + base * (target.y - zoom * head.y))
        return (CGPoint(x: plain.center.x + (center.x - plain.center.x) * face,
                        y: plain.center.y + (center.y - plain.center.y) * face),
                plain.scale + (base * zoom - plain.scale) * face)
    }

    /// 引っ張り始めに、顔を出した絵から全身へ引き終えるまでの距離(pt)
    static let faceRelease: CGFloat = 8
    /// 取り消して丸に飛び込んだあと、全身で座った絵から顔を出すまでの時間(秒)
    static let faceReturn: CGFloat = 0.25

    /// 引っ張った距離での、顔を出している度合い(1 は顔を出す、0 は全身)
    static func faceAmount(distance: CGFloat) -> CGFloat {
        1 - Easing.smooth(distance / faceRelease)
    }

    /// 丸に飛び込んでからの時間での、顔を出している度合い
    static func faceAmount(afterLanding t: CGFloat) -> CGFloat {
        Easing.smooth(t / faceReturn)
    }

    /// 引っ張り始めの置き方。face が 1 なら、床なしの形を、メニューバーの顔を出した絵とぴったり重ねる。
    /// 0 なら運ぶ置き方(carry)のまま。間は 2 つの変換の間
    static func emerge(
        _ animal: Animal, pose: Animal.Pose, carry: CGAffineTransform, origin: CGPoint, base: CGFloat, face: CGFloat
    ) -> CGAffineTransform {
        guard face > 0 else { return carry }
        let seat = seat(animal, origin: origin, base: base, face: 1)
        let f = CGAffineTransform(translationX: seat.center.x, y: seat.center.y)
            .scaledBy(x: seat.scale, y: seat.scale)
            .translatedBy(x: 0, y: floorDrop(animal, pose: pose, floor: .ring))
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * face }
        return CGAffineTransform(a: mix(carry.a, f.a), b: mix(carry.b, f.b), c: mix(carry.c, f.c), d: mix(carry.d, f.d),
                                 tx: mix(carry.tx, f.tx), ty: mix(carry.ty, f.ty))
    }

    /// 引っ張り始めに切り抜く丸の半径。顔を出している間は丸の内側(inner)で、引くにつれて広げ(体が穴から出てくる)、
    /// 全身になったら切り抜かない(nil)
    static func faceClip(inner: CGFloat, face: CGFloat) -> CGFloat? {
        face > 0 ? inner / face : nil
    }

    /// 持ち上げると大きく見せる(丸から 70pt 離れるまでに 2.3 倍。つまんだときの大きさは調整パネルで変える)
    static func grow(_ animal: Animal, _ distance: CGFloat) -> CGFloat {
        1 + (2.3 * animal.tuning.carrySize - 1) * min(1, distance / 70)
    }

    /// 運んでいる動物の置き方。矢印は先から右下へ伸びるので、動物は矢印の先よりアイコン寄り(引っ張った線の上)に置き、
    /// 矢印の側の端(`lead`)を先から調整パネルのすき間だけ離す。体はそこからアイコンの方へ伸びるので、どの向きに引いても
    /// 矢印に重ならない。揺れ(swing)と向き(`heading`)はその端を軸に回す。
    /// - Parameters:
    ///   - facing: 左右の向き(負なら左右を返す)
    ///   - away: 丸から離れた度合い。丸の近くでは座る形へ戻すので、0 に近いほど端・すき間・傾きを 0 に寄せる
    /// - Returns: 描く変換と、端を置いた所・端(単位)・大きさ・傾き
    static func carry(
        _ animal: Animal, model: DragModel, origin: CGPoint? = nil, distance: CGFloat, angle: CGFloat,
        swing: CGFloat, facing: CGFloat, away: CGFloat = 1
    ) -> (transform: CGAffineTransform, at: CGPoint, anchor: CGPoint, scale: CGFloat, sway: CGFloat) {
        let origin = origin ?? model.origin
        let scale = base(animal, rootRadius: model.rootRadius) * grow(animal, distance)
        let outward = Tuning.shared.animalHeadsOut
        let u = CGPoint(x: cos(angle), y: sin(angle))
        let clearance = arrowClearance(toward: u, halfWidth: animal.holdBounds.width / 2 * scale)
        let reach = distance - (animal.tuning.carryGap + clearance) * away
        let at = CGPoint(x: origin.x + cos(angle) * reach, y: origin.y + sin(angle) * reach)
        let end = lead(animal, outward: outward)
        let anchor = CGPoint(x: end.x * away, y: end.y * away)
        let sway = (swing + heading(from: at, origin: origin, outward: outward)) * away
        let transform = hangTransform(scruff: at, scale: scale, sway: sway, anchor: anchor, flip: facing)
        return (transform, at, anchor, scale, sway)
    }

    /// macOS の矢印の形(先からの pt、y は下向き。白い縁は含まない)。先から右下へ伸びる
    static let arrow: [CGPoint] = [(0, 0), (0, 16.5), (3.9, 12.8), (6.6, 18.8), (9.3, 17.6), (6.7, 11.8), (11.9, 11.8)]
        .map { CGPoint(x: $0.0, y: $0.1) }

    /// 動物が矢印に重ならないよう、端を矢印の先からアイコンの方へさらに離す長さ(pt)。
    /// 動物は引っ張った向き u の線の上に、幅 halfWidth × 2 で伸びるので、その帯に入る矢印の点のうち、
    /// 一番アイコン寄りの点より先へ離す。右や下へ引くときは矢印が帯の外か先にあるので 0、真横の左へ引くときに効く
    static func arrowClearance(toward u: CGPoint, halfWidth: CGFloat) -> CGFloat {
        // 矢印の白い縁(約 1pt)の分
        let margin: CGFloat = 1.2
        var result: CGFloat = 0
        for (a, b) in zip(arrow, arrow.dropFirst() + arrow.prefix(1)) {
            let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y).rounded(.up)))
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let v = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                let along = -(v.x * u.x + v.y * u.y)
                let across = abs(v.x * u.y - v.y * u.x)
                if across < halfWidth + margin { result = max(result, along + margin) }
            }
        }
        return result
    }

    /// 運ぶとき矢印の側に来る端(単位)。頭を引っ張った方へ向けるなら耳の先、アイコンの方へ向けるなら足もと
    static func lead(_ animal: Animal, outward: Bool) -> CGPoint {
        let box = animal.holdBounds
        return CGPoint(x: box.midX, y: outward ? box.minY : box.maxY)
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
    /// タイマーが始まるなら、かがんで器に入る(値はメニューバーの画像の絵のずれ。`DragController.end`)。
    /// nil なら器の中に座る
    var landing: CGFloat?
    /// かがんで入るときに描く弧の高さの割合(視差効果を減らすなら 0)
    var arc: CGFloat
    /// 離したときの置き方: 矢印の側の端(`AnimalCarry.lead`、単位)を置いた所と、その端、大きさ、傾き
    var at: CGPoint
    var anchor: CGPoint
    var scale: CGFloat
    var sway: CGFloat
    /// 離したときの左右の向き(1: 右向き、-1: 左向き)
    var facing: CGFloat
    /// 道の終わり(離したときの動物の後ろ足の先)
    var end: CGPoint
}
