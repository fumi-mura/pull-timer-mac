import CoreGraphics
import Foundation

/// ペンギンスキンのペンギン。形の決め方とコツは `docs/mascot.md` の「ペンギン」。
///
/// 白黒の模様がペンギンの決め手なので、座る形(待機中・終わったとき)は正面、走る・つままれる・丸まる形は横向きにする。
/// どちらも、部品の値から作らず、輪郭を手で決めてある(見本は `build/mascot-proto/penguin/`)。
/// 形の値(`Pose`)のうち、ペンギンが使うのは次の値だけで、描くときにそこから手描きの形を組み立てる:
/// - `face`: 0 は正面、1 は横向き。間は振り向く: 正面の横幅を細めていき、いちばん細い所(0.5)で横向きに入れ替えて広げる。
///   目の最小の大きさの切り替えにも使う(`Animal.shape`)
/// - `waveSin`・`waveCos`: 足の運び。向きが歩く位置、長さが振れ幅(0 なら立つ)。体の前後の揺れ・上下・ひれの振りも同じ値から決める
/// - `hang`: ぶら下がり具合。ひれを前後に広げ、足を体の下に垂らす
/// - `ball`: 丸まり具合(0〜1)。半分までは今の形が縮んで前へ丸まり、そこから玉の形が膨らむ
/// - `size`: 全体の大きさ
/// - `x`・`lift`: 位置と、床からの持ち上がり
///
/// 座標は単位(待機中の丸の内側の半径が 8.2)で、y は下向き。床なしのとき体の真ん中のあたりが原点で、足の裏が y = 7.6。右が前。
/// 塗ったあとに切り抜く描き方なので、お腹や顔の白の上に重ねる部品(ひれ・目・くちばし)は、切り抜く形からその部品を除いておく
enum PenguinFigure {
    typealias Pose = CatFigure.Pose
    typealias Floor = CatFigure.Floor
    typealias Shape = CatFigure.Shape

    // MARK: - 形の値

    static func pose(face: CGFloat, gait: CGFloat? = nil, hang: CGFloat = 0, ball: CGFloat = 0, size: CGFloat = 1,
                     lift: CGFloat = 0) -> Pose {
        var p = Pose(Array(repeating: 0, count: Pose.Key.allCases.count))
        p[.face] = face
        if let gait {
            p[.waveSin] = sin(gait)
            p[.waveCos] = cos(gait)
        }
        p[.hang] = hang
        p[.ball] = ball
        p[.size] = size
        p[.lift] = lift
        return p
    }

    /// 座る形: 正面の全身で立つ(待機中はこれを大きくして、首を丸の真ん中に置く)
    static let sit = pose(face: 0, size: 0.9, lift: 0.2)
    /// つままれた形: 首の後ろをつままれて縦にぶら下がる
    static let hold = pose(face: 1, hang: 1)
    /// 丸まった形: 真ん丸の体から、くちばし・目・ひれ・しっぽの先を出す。丸の底から少し浮かせる
    static let curl = pose(face: 1, ball: 1, lift: 0.8)
    /// 走る形: 足の運びを 1 周 6 つに分けたもの
    static let run: [Pose] = (0..<6).map { pose(face: 1, gait: CGFloat($0) * .pi / 3) }
    /// 走り出す形の番号(かがむ形はないので、最初の形から走り出す)
    static let crouchIndex: CGFloat = 0

    static func runPose(phase: CGFloat) -> Pose {
        let base = floor(phase)
        let i = ((Int(base) % run.count) + run.count) % run.count
        return Pose.mix(run[i], run[(i + 1) % run.count], phase - base)
    }

    static let runBodyBounds: CGRect = bounds(of: run)

    static func bounds(of poses: [Pose]) -> CGRect {
        poses.reduce(CGRect.null) { box, pose in
            parts(pose, floor: .none).reduce(box) { $0.union($1.boundingBoxOfPath) }
        }
    }

    /// 待機中に丸から出すときの軸(首)と、頭の見た目の半径。座る形を丸の底に置いた座標
    static let sitHead: (center: CGPoint, radius: CGFloat) = {
        let s = sit[.size]
        let o = place(drawn(sit, scale: 3, eyeMinimum: .zero).fills, pose: sit, floor: .ring)
        return (CGPoint(x: o.x + Front.neck.x * s, y: o.y + Front.neck.y * s), Front.headRadius * s)
    }()

    /// つままれた形の足の先(一番下の点の少し下)。道はここで終わる
    static let holdFeet: CGPoint = {
        let points = parts(hold, floor: .none).flatMap { samples($0) }
        let low = points.max { $0.y < $1.y }!
        return CGPoint(x: low.x, y: low.y + 0.2)
    }()

    /// 走る形で、体の真ん中から足の先までの高さ(少しだけ道に沈める)
    static let runFeet: CGFloat = bounds(of: run).maxY - 0.1

    /// 走る形の手前のひれの、なかほどの点(床なし)。お腹の白の上に塗られているかを確かめるため
    static func nearFlipperMiddle(_ pose: Pose) -> CGPoint {
        let s = Side.motion(pose)
        let p = Side.flipperPoint(shoulder: Side.shoulder, deg: s.flipNear, len: Side.flipperLength, k: 0.5)
        return p.applying(Side.placement(s)).applying(finish(pose))
    }

    // MARK: - 描く

    /// 床に置いた塗る部品
    static func parts(_ pose: Pose, floor: Floor) -> [CGPath] {
        shape(pose, floor: floor, scale: 3, eyeMinimum: .zero).fills
    }

    /// 塗る部品と切り抜く部品。scale は 1 単位の大きさ(pt)。目は eyeMinimum(pt)で止める。
    /// 横向きと玉は最初の切り抜きが目。正面の目は、抜いた顔の中に塗る最後の 2 つの部品
    static func shape(_ pose: Pose, floor: Floor, scale: CGFloat, eyeMinimum: CGSize) -> Shape {
        let d = drawn(pose, scale: scale, eyeMinimum: eyeMinimum)
        let o = place(d.fills, pose: pose, floor: floor)
        var t = CGAffineTransform(translationX: o.x, y: o.y)
        return Shape(fills: d.fills.compactMap { $0.copy(using: &t) }, cuts: d.cuts.compactMap { $0.copy(using: &t) })
    }

    /// 振り向く途中で、いちばん細くなったときの横幅の割合
    private static let narrowest: CGFloat = 0.2
    /// 丸まり始め(tuck が 1 のとき)の縮みと、前へ丸める角度(度)
    private static let tuckShrink: CGFloat = 0.32
    private static let tuckRoll: CGFloat = 20

    /// 床なしの形(原点は体の真ん中のあたり)
    private static func drawn(_ pose: Pose, scale: CGFloat, eyeMinimum: CGSize) -> Shape {
        let size = max(pose[.size], 0.01)
        let k = scale * size
        let ball = min(max(pose[.ball], 0), 1)
        let face = min(max(pose[.face], 0), 1)
        var d: Shape
        if ball >= 0.5 {
            d = Curl.shape(scale: k, eyeMinimum: eyeMinimum, grow: (ball - 0.5) * 2)
        } else {
            d = face < 0.5 ? Front.shape(scale: k, eyeMinimum: eyeMinimum) : Side.shape(pose, scale: k, eyeMinimum: eyeMinimum)
            let tuck = ball * 2
            let shrink = 1 - tuckShrink * tuck
            var roll = CGAffineTransform(rotationAngle: tuckRoll * tuck * .pi / 180).scaledBy(x: shrink, y: shrink)
            d = Shape(fills: d.fills.compactMap { $0.copy(using: &roll) }, cuts: d.cuts.compactMap { $0.copy(using: &roll) })
        }
        var t = finish(pose)
        return Shape(fills: d.fills.compactMap { $0.copy(using: &t) }, cuts: d.cuts.compactMap { $0.copy(using: &t) })
    }

    /// 全体の大きさと、振り向く途中の横幅
    private static func finish(_ pose: Pose) -> CGAffineTransform {
        let size = max(pose[.size], 0.01)
        let face = min(max(pose[.face], 0), 1)
        let width = face < 0.5 ? 1 - (1 - narrowest) * face * 2 : narrowest + (1 - narrowest) * (face - 0.5) * 2
        return CGAffineTransform(scaleX: size * width, y: size)
    }

    /// 床に置くための原点の位置(x は形の値の x)
    private static func place(_ fills: [CGPath], pose: Pose, floor: Floor) -> CGPoint {
        let x = pose[.x]
        switch floor {
        case .none:
            return CGPoint(x: x, y: 0)
        case .flat(let y):
            let low = fills.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }.maxY
            return CGPoint(x: x, y: y - low - pose[.lift])
        case .ring:
            let r = CatFigure.ringInner
            let oy = fills.flatMap { samples($0) }.map { p -> CGFloat in
                let px = x + p.x
                return sqrt(max(r * r - px * px, 0)) - p.y
            }.min()!
            // 曲線の点を間引いて調べているので、その分だけ内側へ寄せる
            return CGPoint(x: x, y: oy - pose[.lift] - 0.03)
        }
    }

    /// 形の輪郭の上の点(曲線は 8 つに分けて取る)
    private static func samples(_ path: CGPath) -> [CGPoint] {
        var result: [CGPoint] = []
        var last = CGPoint.zero
        path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint, .addLineToPoint:
                last = e.points[0]
                result.append(last)
            case .addQuadCurveToPoint:
                let c = e.points[0], p = e.points[1]
                for i in 1...8 {
                    let t = CGFloat(i) / 8, u = 1 - t
                    result.append(CGPoint(x: u * u * last.x + 2 * u * t * c.x + t * t * p.x,
                                          y: u * u * last.y + 2 * u * t * c.y + t * t * p.y))
                }
                last = p
            case .addCurveToPoint:
                let c1 = e.points[0], c2 = e.points[1], p = e.points[2]
                for i in 1...8 {
                    let t = CGFloat(i) / 8, u = 1 - t
                    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                    result.append(CGPoint(x: a * last.x + b * c1.x + c * c2.x + d * p.x,
                                          y: a * last.y + b * c1.y + c * c2.y + d * p.y))
                }
                last = p
            default:
                break
            }
        }
        return result
    }

    // MARK: - 横向き(立つ・走る・ぶら下がる)

    private enum Side {
        static let groundY: CGFloat = 7.6
        /// 体を傾ける軸(足もと)
        static let pivot = CGPoint(x: 0.6, y: 7.6)
        /// ひれの付け根: 肩の高い所、背中の黒の中(お腹の白から生えて見えないように)
        static let shoulder = CGPoint(x: 0.7, y: -2.8)
        static let flipperLength: CGFloat = 6
        static let eye = CGPoint(x: 2.2, y: -4.5)
        /// 走り: 体の前後の揺れ(度)・前への傾き(度)・上下・足の振れ幅と上げる高さ
        static let sway: CGFloat = 6
        static let lean: CGFloat = 6
        static let bob: CGFloat = 0.7
        static let stride: CGFloat = 1.3
        static let footLift: CGFloat = 0.7

        struct Motion {
            var lean: CGFloat
            var bob: CGFloat
            var footA: CGPoint
            var footB: CGPoint
            var flipNear: CGFloat
            var flipFar: CGFloat
            var footTilt: CGFloat
            var footDrop: CGFloat
        }

        /// 形の値から、体の傾き・足・ひれを決める。立つ(振れ幅 0)・走る・ぶら下がるの間は値を混ぜてつなぐ
        static func motion(_ pose: Pose) -> Motion {
            let s = pose[.waveSin], c = pose[.waveCos]
            let amp = min(hypot(s, c), 1)
            let hang = min(max(pose[.hang], 0), 1)
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * hang }
            // 立つときは足を少し前後にずらし、ひれは体に沿わせる
            let standA: CGFloat = 0.8 * (1 - amp), standB: CGFloat = 0.6 * (1 - amp)
            let flip = 14 * (1 - amp) + 12 * amp
            return Motion(
                lean: mix(lean * amp + sway * s, 4),
                bob: -bob * abs(c) * (1 - hang),
                footA: CGPoint(x: mix(0.4 + standA + stride * s, 0.9), y: footLift * max(0, c) * (1 - hang)),
                footB: CGPoint(x: mix(0.4 - standB - stride * s, -0.3), y: footLift * max(0, -c) * (1 - hang)),
                flipNear: mix(flip + 14 * c, 80),
                flipFar: mix(flip - 14 * c, -40),
                footTilt: 50 * hang,
                footDrop: 1.0 * hang
            )
        }

        /// 体を足もとを軸に傾け、上下させる
        static func placement(_ m: Motion) -> CGAffineTransform {
            CGAffineTransform(translationX: pivot.x, y: pivot.y + m.bob)
                .rotated(by: m.lean * .pi / 180)
                .translatedBy(x: -pivot.x, y: -pivot.y)
        }

        static func flipperPoint(shoulder: CGPoint, deg: CGFloat, len: CGFloat, k: CGFloat) -> CGPoint {
            let f = deg * .pi / 180
            let bend = 0.6 * k * k
            return CGPoint(x: shoulder.x - sin(f) * len * k - cos(f) * bend, y: shoulder.y + cos(f) * len * k - sin(f) * bend)
        }

        static func shape(_ pose: Pose, scale: CGFloat, eyeMinimum: CGSize) -> Shape {
            let m = motion(pose)
            let body = placement(m)
            func t(_ p: CGPoint) -> CGPoint { p.applying(body) }
            // 足は体より先に塗る。脚はお腹の羽に隠れているので、体の下から出ている所だけが見える
            var fills = [foot(m.footB, m), foot(m.footA, m)]
            fills += Parts.flipper(t, shoulder: CGPoint(x: shoulder.x - 0.4, y: shoulder.y), deg: m.flipFar, len: flipperLength)
            fills.append(Parts.blob([
                (t(CGPoint(x: 0.3, y: -0.5)), 3.8, 4.5),
                (t(CGPoint(x: 0.1, y: 2.9)), 4.4, 4.3),
                (t(CGPoint(x: 0.9, y: -3.9)), 3.3, 3.3),
            ], rotation: m.lean))
            fills.append(Parts.tail(t))
            fills.append(Parts.beak(t))
            let near = Parts.flipper(t, shoulder: shoulder, deg: m.flipNear, len: flipperLength)
            fills += near
            let belly = Parts.blob([(t(CGPoint(x: 0.6, y: 2.3)), 2.7, 4.1), (t(CGPoint(x: 1.8, y: -1.3)), 0.8, 0.8)], rotation: m.lean)
            let eyeAt = t(eye)
            let cuts = [
                ellipse(eyeAt, max(0.5, eyeMinimum.width / 2 / scale), max(0.5, eyeMinimum.height / 2 / scale)),
                belly.subtracting(Parts.union(near)),
            ]
            return Shape(fills: fills, cuts: cuts)
        }

        /// 足。足先は前へ長くして、体の前からのぞかせる。ぶら下がるときは下げて、足先を下へ向ける
        static func foot(_ f: CGPoint, _ m: Motion) -> CGPath {
            let heel = CGPoint(x: f.x, y: groundY - 0.55 - f.y + m.footDrop)
            let a = m.footTilt * .pi / 180
            let toe = CGPoint(x: heel.x + 1.1 * cos(a), y: heel.y + 1.1 * sin(a))
            return Parts.blob([(CGPoint(x: heel.x + 0.1, y: heel.y - 0.7 + m.bob), 0.75, 0.75), (toe, 1.7, 0.6)], rotation: m.footTilt)
        }
    }

    // MARK: - 正面(座る)

    private enum Front {
        /// 待機中に丸の真ん中に置く所(首)と、頭の半径
        static let neck = CGPoint(x: 0, y: -1.05)
        static let headRadius: CGFloat = 3.7

        static func shape(scale: CGFloat, eyeMinimum: CGSize) -> Shape {
            var fills: [CGPath] = []
            for sx in [-1.0, 1.0] as [CGFloat] {
                fills.append(Parts.blob([(CGPoint(x: sx * 4.7, y: 1.2), 0.95, 3.0)], rotation: -sx * 20))
            }
            fills.append(Parts.blob([(CGPoint(x: 0, y: 1.7), 4.8, 5.5), (CGPoint(x: 0, y: -3.8), headRadius, headRadius)]))
            for sx in [-1.0, 1.0] as [CGFloat] {
                fills.append(Parts.blob([(CGPoint(x: sx * 1.7, y: 7.0), 1.5, 0.6)]))
            }
            let beak = Parts.blob([(CGPoint(x: 0, y: -2.6), 0.75, 0.4), (CGPoint(x: 0, y: -1.7), 0.18, 0.18)])
            let eyes = [-1.0, 1.0].map { (sx: CGFloat) in
                ellipse(CGPoint(x: sx * 1.25, y: -3.6), max(0.45, eyeMinimum.width / 2 / scale), max(0.45, eyeMinimum.height / 2 / scale))
            }
            fills.append(beak)
            fills += eyes
            // 顔(目のまわりの 2 つのふくらみ)とお腹を抜く。目とくちばしはその中に塗るので、抜く形から除く
            let mask = Parts.union([
                Parts.blob([(CGPoint(x: 0, y: 2.6), 3.3, 4.1)]),
                Parts.blob([(CGPoint(x: -1.2, y: -3.4), 1.45, 1.45), (CGPoint(x: 0, y: -1.0), 0.6, 0.6)]),
                Parts.blob([(CGPoint(x: 1.2, y: -3.4), 1.45, 1.45), (CGPoint(x: 0, y: -1.0), 0.6, 0.6)]),
                Parts.blob([(CGPoint(x: 0, y: -1.2), 1.4, 1.0), (CGPoint(x: 0, y: 1.0), 2.4, 1.0)]),
            ])
            return Shape(fills: fills, cuts: [mask.subtracting(Parts.union(eyes + [beak]))])
        }
    }

    // MARK: - 丸まる

    /// 丸まった形(玉の中心が原点、右が前)。くちばし・ひれは横向きと同じ部品を使い、置く所と向きだけを変える
    private enum Curl {
        static let radius: CGFloat = 5.0
        /// 玉全体を回す角度(度、時計回り)。くちばしの生え方の釣り合いを取る
        static let turn: CGFloat = 15
        /// くちばしを付け根を軸に上へ向ける角度(度)
        static let beakLift: CGFloat = 6
        /// 膨らみ始め(grow が 0 のとき)の大きさ
        static let start: CGFloat = 0.85

        static func shape(scale: CGFloat, eyeMinimum: CGSize, grow: CGFloat) -> Shape {
            let k = start + (1 - start) * grow
            let r = radius
            let spin = CGAffineTransform(rotationAngle: turn * .pi / 180)
            func rot(_ p: CGPoint) -> CGPoint { p.applying(spin) }
            // 頭の部品は、横向きの頭の前の端(4.2, -4.0)が玉の前上の縁に来るようにずらす
            let headFront = CGPoint(x: 4.2, y: -4.0)
            let edge = -35 * CGFloat.pi / 180
            let head = CGPoint(x: r * cos(edge) - headFront.x, y: r * sin(edge) - headFront.y)
            func h(_ p: CGPoint) -> CGPoint { rot(CGPoint(x: p.x + head.x, y: p.y + head.y)) }
            let lift = CGAffineTransform(translationX: headFront.x, y: headFront.y)
                .rotated(by: -beakLift * .pi / 180)
                .translatedBy(x: -headFront.x, y: -headFront.y)
            // しっぽ: 玉の縁から接線の向きに出る 2 本の曲線が、後ろの 1 点でとがって合わさる(玉と継ぎ目なくつながる)
            let dir: CGFloat = 150 * .pi / 180, length: CGFloat = 1.7, spread: CGFloat = 20 * .pi / 180, pull: CGFloat = 0.9
            let tip = CGPoint(x: (r + length) * cos(dir), y: (r + length) * sin(dir))
            let a1 = dir - spread, a2 = dir + spread
            let b1 = CGPoint(x: r * cos(a1), y: r * sin(a1)), b2 = CGPoint(x: r * cos(a2), y: r * sin(a2))
            let tail = CGMutablePath()
            tail.move(to: rot(b1))
            tail.addQuadCurve(to: rot(tip), control: rot(CGPoint(x: b1.x - sin(a1) * pull, y: b1.y + cos(a1) * pull)))
            tail.addQuadCurve(to: rot(b2), control: rot(CGPoint(x: b2.x + sin(a2) * pull, y: b2.y - cos(a2) * pull)))
            tail.addLine(to: .zero)
            tail.closeSubpath()
            let flipper = Parts.flipper(rot, shoulder: CGPoint(x: 1.1, y: -1.9), deg: 8, len: 5)
            var fills: [CGPath] = [tail, ellipse(.zero, r, r), Parts.beak { h($0.applying(lift)) }]
            fills += flipper
            let s = scale * k
            let cuts = [
                ellipse(h(CGPoint(x: Side.eye.x - 0.5, y: Side.eye.y + 0.1)), max(0.5, eyeMinimum.width / 2 / s),
                        max(0.5, eyeMinimum.height / 2 / s)),
                ellipse(rot(CGPoint(x: 1.3, y: 0.9)), 2.8, 2.8).subtracting(Parts.union(flipper)),
            ]
            var t = CGAffineTransform(scaleX: k, y: k)
            return Shape(fills: fills.compactMap { $0.copy(using: &t) }, cuts: cuts.compactMap { $0.copy(using: &t) })
        }
    }

    // MARK: - 部品(横向きと玉で同じものを使う。t で置く所へ写す)

    private enum Parts {
        /// くちばし。付け根は太く、先は細く少し下を向く。付け根は頭の中まで伸ばしておく
        /// (頭の丸みが違う玉でも、付け根にすき間ができないように)
        static func beak(_ t: (CGPoint) -> CGPoint) -> CGPath {
            let p = CGMutablePath()
            p.move(to: t(CGPoint(x: 2.2, y: -5.0)))
            p.addLine(to: t(CGPoint(x: 3.4, y: -5.0)))
            p.addQuadCurve(to: t(CGPoint(x: 6.3, y: -3.75)), control: t(CGPoint(x: 5.5, y: -4.85)))
            p.addQuadCurve(to: t(CGPoint(x: 5.95, y: -3.45)), control: t(CGPoint(x: 6.3, y: -3.4)))
            p.addQuadCurve(to: t(CGPoint(x: 3.4, y: -3.3)), control: t(CGPoint(x: 4.8, y: -3.45)))
            p.addLine(to: t(CGPoint(x: 2.2, y: -3.3)))
            p.closeSubpath()
            return p
        }

        /// ひれ。付け根から幅がほぼ変わらない長い板で、後ろへ少し反り、先は丸く細くする(なかほどで急に細るとひし形に見える)
        static func flipper(_ t: (CGPoint) -> CGPoint, shoulder: CGPoint, deg: CGFloat, len: CGFloat) -> [CGPath] {
            let ks: [CGFloat] = [0, 0.2, 0.4, 0.6, 0.75, 0.88, 1]
            let widths: [CGFloat] = [1.2, 1.25, 1.2, 1.1, 0.95, 0.75, 0.5]
            let points = ks.map { t(Side.flipperPoint(shoulder: shoulder, deg: deg, len: len, k: $0)) }
            return (0..<ks.count - 1).map { i in
                blob([(points[i], widths[i], widths[i]), (points[i + 1], widths[i + 1], widths[i + 1])])
            }
        }

        /// しっぽ。背中の線が下で外へ反って広がり、地面の高さで後ろへとがる。下の縁は地面に沿って前へ伸び、体の底へなめらかに上がる
        static func tail(_ t: (CGPoint) -> CGPoint) -> CGPath {
            let p = CGMutablePath()
            p.move(to: t(CGPoint(x: -4.3, y: 2.9)))
            p.addQuadCurve(to: t(CGPoint(x: -6.1, y: 7.4)), control: t(CGPoint(x: -4.3, y: 6.5)))
            p.addLine(to: t(CGPoint(x: -1.5, y: 7.4)))
            p.addQuadCurve(to: t(CGPoint(x: 1.2, y: 7.1)), control: t(CGPoint(x: 0.0, y: 7.38)))
            p.addLine(to: t(CGPoint(x: 1.2, y: 3.0)))
            p.closeSubpath()
            return p
        }

        /// 楕円をまとめて包んだ形。rotation(度)は楕円の向き
        static func blob(_ shapes: [(CGPoint, CGFloat, CGFloat)], rotation: CGFloat = 0) -> CGPath {
            let a = rotation * .pi / 180
            let points = shapes.flatMap { c, rx, ry in
                (0..<36).map { i -> CGPoint in
                    let u = CGFloat(i) * 2 * .pi / 36
                    let x = rx * cos(u), y = ry * sin(u)
                    return CGPoint(x: c.x + x * cos(a) - y * sin(a), y: c.y + x * sin(a) + y * cos(a))
                }
            }
            let path = CGMutablePath()
            path.addLines(between: hull(points))
            path.closeSubpath()
            return path
        }

        /// 点を包む凸多角形(反時計回り)
        static func hull(_ points: [CGPoint]) -> [CGPoint] {
            let p = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
            func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
            var lower: [CGPoint] = [], upper: [CGPoint] = []
            for q in p {
                while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], q) <= 0 { lower.removeLast() }
                lower.append(q)
            }
            for q in p.reversed() {
                while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], q) <= 0 { upper.removeLast() }
                upper.append(q)
            }
            return Array(lower.dropLast() + upper.dropLast())
        }

        static func union(_ paths: [CGPath]) -> CGPath {
            paths.dropFirst().reduce(paths[0]) { $0.union($1) }
        }
    }

    private static func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2), transform: nil)
    }
}
