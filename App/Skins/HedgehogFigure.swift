import CoreGraphics
import Foundation

/// ハリネズミスキンのハリネズミ。形の決め方とコツは `docs/mascot.md` の「トゲのある動物」。
///
/// ねこと違い、部品の値から形を作らず、横向きの輪郭(背中・顔・腹・足・葉の形のトゲ)を手で決めてある。
/// 形の値(`Pose`)のうち、ハリネズミが使うのは次の値だけで、描くときにそこから手描きの形を組み立てる:
/// - `face`: 0 は待機中、1 は走る・つままれる(目の最小の大きさの切り替え。`Animal.shape`)
/// - `waveSin`・`waveCos`: 足の運び。向きが歩く位置、長さが振れ幅(0 なら立つ)。補間すると立つ ↔ 走るがつながる
/// - `hang`: ぶら下がり具合。体を起こし、足を付け根を軸に回して真下へ垂らす
/// - `ball`: 丸まり具合(0〜1)。半分までは横向きの形が縮んで足をしまい、そこから玉の形が膨らむ
///   (丸まるときも玉から伸びるときも回っている間なので、切り替えは目立たない)
/// - `size`: 全体の大きさ。横向きの全身は丸の内側いっぱいの幅なので、座る形は小さくする
/// - `x`・`lift`: 位置と、床からの持ち上がり
///
/// 座標は単位(待機中の丸の内側の半径が 8.2)で、y は下向き。横向きの形は、床なしのとき体の真ん中が原点、
/// 足の先が y = 4(手で決めた輪郭は床が y = 0 なので、描くときに 4 下げる)。右が前
enum HedgehogFigure {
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

    /// 座る形(待機中は丸から大きく出す。終わる動きと取り消したあとは全身で丸の底に立つ)
    static let sit = pose(face: 0, size: 0.85, lift: 0.2)
    /// つままれた形(縦にぶら下がり、鼻先が上)
    static let hold = pose(face: 1, hang: 1)
    /// 丸まった形(背中側だけトゲで包み、鼻先と目をのぞかせる)。丸の底から少し浮かせる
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

    /// 待機中に丸から出すときの軸(目と耳のあたり)。座る形を丸の底に置いた座標
    static let sitHead: (center: CGPoint, radius: CGFloat) = {
        let s = sit[.size]
        let o = place(drawn(sit, scale: 3, eyeMinimum: .zero).fills, pose: sit, floor: .ring)
        return (CGPoint(x: o.x + focus.x * s, y: o.y + focus.y * s), 3 * s)
    }()
    private static let focus = CGPoint(x: 3.2, y: -0.4)

    /// つままれた形の後ろ足の先(一番下の点の少し下)。道はここで終わる
    static let holdFeet: CGPoint = {
        let points = parts(hold, floor: .none).flatMap { samples($0) }
        let low = points.max { $0.y < $1.y }!
        return CGPoint(x: low.x, y: low.y + 0.2)
    }()

    /// 走る形で、体の真ん中から足の先までの高さ(少しだけ道に沈める)
    static let runFeet: CGFloat = bounds(of: run).maxY - 0.1

    // MARK: - 描く

    /// 床に置いた塗る部品
    static func parts(_ pose: Pose, floor: Floor) -> [CGPath] {
        shape(pose, floor: floor, scale: 3, eyeMinimum: .zero).fills
    }

    /// 塗る部品と切り抜く部品(最初が目)。scale は 1 単位の大きさ(pt)。小さいとき(メニューバー)は、
    /// トゲを少なく大きくし、毛は内側の列を省いて最小の太さと長さで止め、耳の細い弧は描かない。目は eyeMinimum(pt)で止める
    static func shape(_ pose: Pose, floor: Floor, scale: CGFloat, eyeMinimum: CGSize) -> Shape {
        let d = drawn(pose, scale: scale, eyeMinimum: eyeMinimum)
        let o = place(d.fills, pose: pose, floor: floor)
        var t = CGAffineTransform(translationX: o.x, y: o.y)
        return Shape(fills: d.fills.compactMap { $0.copy(using: &t) }, cuts: d.cuts.compactMap { $0.copy(using: &t) })
    }

    /// 床なしの形(原点は体の真ん中)
    private static func drawn(_ pose: Pose, scale: CGFloat, eyeMinimum: CGSize) -> Shape {
        let size = max(pose[.size], 0.01)
        let k = scale * size
        let ball = min(max(pose[.ball], 0), 1)
        var d: Shape
        if ball < 0.5 {
            d = side(pose, scale: k, eyeMinimum: eyeMinimum, tuck: ball * 2)
        } else {
            d = Curl.shape(scale: k, eyeMinimum: eyeMinimum, grow: (ball - 0.5) * 2)
        }
        var t = CGAffineTransform(scaleX: size, y: size)
        d = Shape(fills: d.fills.compactMap { $0.copy(using: &t) }, cuts: d.cuts.compactMap { $0.copy(using: &t) })
        return d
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

    /// 小さく描くとき(1 単位がこれより小さい pt)は、トゲ・足・毛をメニューバー向けにする
    private static let smallScale: CGFloat = 2
    /// 手で決めた輪郭(床が y = 0)を、体の真ん中が原点の座標へ下げる量
    private static let floorY: CGFloat = 4
    /// ぶら下がるときに体を起こす角度(度)と、その軸(手で決めた輪郭の座標)
    private static let hangAngle: CGFloat = -62
    private static let hangPivot = CGPoint(x: -0.5, y: -3.5)
    /// ぶら下がるとき、足を真下より少し前へ向ける角度(度)と、伸ばす割合
    private static let dangleForward: CGFloat = 12
    private static let dangleStretch: CGFloat = 0.3
    /// 丸まり始め(tuck が 1 のとき)の縮み、前へ丸める角度(度)、足をしまう高さ
    private static let tuckShrink: CGFloat = 0.25
    private static let tuckRoll: CGFloat = 20
    private static let tuckLegs: CGFloat = 1.2

    private static func side(_ pose: Pose, scale: CGFloat, eyeMinimum: CGSize, tuck: CGFloat) -> Shape {
        let small = scale < smallScale
        let hang = min(max(pose[.hang], 0), 1)
        let body = Side.body(scale: scale, eyeMinimum: eyeMinimum, small: small)
        // 足の運び: 長さが振れ幅、向きが位置
        let amp = min(hypot(pose[.waveSin], pose[.waveCos]), 1)
        let theta = amp > 0.001 ? atan2(pose[.waveSin], pose[.waveCos]) : 0
        let w: CGFloat = small ? 1.25 : 1
        let gap: CGFloat = small ? 2.0 : 1.75
        var legs: [CGPath] = []
        // 対角の 2 本が組(手前の前足と奥の後ろ足、奥の前足と手前の後ろ足)。奥の足は少し上げる
        for (x, far, pair) in [(-2.8 - gap, true, 1), (2.4 - gap, true, 0), (-2.8, false, 0), (2.4, false, 1)] as [(CGFloat, Bool, Int)] {
            let m = Side.step(theta + CGFloat(pair) * .pi)
            let leg = Side.leg(x, lift: (far ? 0.15 : 0) + m.lift * amp + tuckLegs * tuck, w: w, dx: m.dx * amp)
            // ぶら下がるときは、付け根を軸に回して、体を起こしても足が下を向くようにする
            let top = CGPoint(x: x, y: -1.6)
            var turn = CGAffineTransform(translationX: top.x, y: top.y)
                .rotated(by: (-hangAngle - dangleForward) * hang * .pi / 180)
                .scaledBy(x: 1, y: 1 + dangleStretch * hang)
                .translatedBy(x: -top.x, y: -top.y)
            legs.append(leg.copy(using: &turn) ?? leg)
        }
        // 1 歩ごとに体が上がり(1 周で 2 回)、少し前後に傾く
        let up = Side.bob * (1 - cos(2 * theta)) / 2 * amp
        let tilt = Side.tilt * sin(2 * theta) * amp * .pi / 180
        let pivot = CGPoint(x: -0.5, y: -2.5)
        var bodyMove = CGAffineTransform(translationX: pivot.x, y: pivot.y - up).rotated(by: tilt).translatedBy(x: -pivot.x, y: -pivot.y)
        let fills = legs + body.fills.compactMap { $0.copy(using: &bodyMove) }
        let cuts = body.cuts.compactMap { $0.copy(using: &bodyMove) }
        // ぶら下がり(体を起こす)と丸まり始め(縮んで前へ丸める)を、体の真ん中のあたりを軸にまとめて回す
        let shrink = 1 - tuckShrink * tuck
        var whole = CGAffineTransform(translationX: 0, y: floorY)
            .translatedBy(x: hangPivot.x, y: hangPivot.y)
            .rotated(by: (hangAngle * hang + tuckRoll * tuck) * .pi / 180)
            .scaledBy(x: shrink, y: shrink)
            .translatedBy(x: -hangPivot.x, y: -hangPivot.y)
        return Shape(fills: fills.compactMap { $0.copy(using: &whole) }, cuts: cuts.compactMap { $0.copy(using: &whole) })
    }

    /// 横向きの輪郭(手で決めた値。床が y = 0、右が前)
    private enum Side {
        struct Spike {
            /// 背中の楕円の角度(度。-90 が真上、小さいほど後ろ)
            var at: CGFloat
            var length: CGFloat
            /// 法線から後ろへ倒す角度(度)
            var sweep: CGFloat
            /// 付け根の幅(角度、度)
            var width: CGFloat
        }

        static let back = (c: CGPoint(x: -0.9, y: -4.1), rx: CGFloat(5.5), ry: CGFloat(4.2))

        /// 大きく描くときのトゲ。額の上(耳の上)から始め、背中の上で長く、両端で短い
        static let large: [Spike] = [
            Spike(at: -38, length: 1.2, sweep: 56, width: 16),
            Spike(at: -50, length: 1.5, sweep: 50, width: 16),
            Spike(at: -63, length: 1.4, sweep: 46, width: 16),
            Spike(at: -78, length: 1.7, sweep: 44, width: 18),
            Spike(at: -95, length: 1.9, sweep: 42, width: 20),
            Spike(at: -112, length: 2.1, sweep: 40, width: 20),
            Spike(at: -129, length: 2.2, sweep: 39, width: 20),
            Spike(at: -146, length: 2.1, sweep: 39, width: 20),
            Spike(at: -163, length: 1.9, sweep: 36, width: 20),
            Spike(at: -180, length: 1.6, sweep: 32, width: 19),
            Spike(at: -197, length: 1.2, sweep: 26, width: 17),
        ]

        /// メニューバーの大きさのトゲ(少なく大きく。細かいとにじんで灰色の毛に見える)
        static let small: [Spike] = [
            Spike(at: -44, length: 1.2, sweep: 48, width: 20),
            Spike(at: -66, length: 1.7, sweep: 44, width: 22),
            Spike(at: -90, length: 2.2, sweep: 41, width: 26),
            Spike(at: -116, length: 2.6, sweep: 39, width: 26),
            Spike(at: -142, length: 2.6, sweep: 38, width: 26),
            Spike(at: -168, length: 2.2, sweep: 34, width: 25),
            Spike(at: -192, length: 1.5, sweep: 28, width: 22),
        ]

        /// 走り: 足の振れ幅(前後)・上げる高さ・体の上下・体の前後の傾き(度)
        static let stride: CGFloat = 0.55
        static let footLift: CGFloat = 0.4
        static let bob: CGFloat = 0.22
        static let tilt: CGFloat = 2.5

        /// 体の毛: 背中の輪郭を胸の下(furAnchor)へ向けて縮めた列。1 列目と 2 列目は互い違いで、内側の列ほど小さい。
        /// 向きはその位置のトゲと同じ(散らしたり体の中心を回る向きにしたりすると、規則がなく見える)
        static let furAnchor = CGPoint(x: 2.0, y: -1.6)
        static let furRows: [(scale: CGFloat, angles: [CGFloat], size: CGFloat)] = [
            (0.86, [-70, -97, -124, -151, -178], 1.0),
            (0.68, [-83.5, -110.5, -137.5, -164.5], 0.92),
            (0.5, [-97, -124, -151], 0.84),
        ]
        /// 小さく描くときの毛: 使う列の数、筋の最小の太さと長さ(pt。細い筋を 3 列並べると汚れに見える)
        static let furSmallRows = 2
        static let furMinWidth: CGFloat = 0.7
        static let furMinLength: CGFloat = 2.0

        static func onBack(_ deg: CGFloat) -> (p: CGPoint, n: CGPoint, t: CGPoint) {
            let a = deg * .pi / 180
            let p = CGPoint(x: back.c.x + back.rx * cos(a), y: back.c.y + back.ry * sin(a))
            let n = unit(CGPoint(x: cos(a) / back.rx, y: sin(a) / back.ry))
            // 後ろ向きの接線(角度が小さくなる向き)
            let t = unit(CGPoint(x: back.rx * sin(a), y: -back.ry * cos(a)))
            return (p, n, t)
        }

        /// 葉の形のトゲ: 前の縁はふくらみ、後ろの縁はほぼまっすぐ、先は少し丸い
        static func spike(_ s: Spike) -> CGPath {
            let mid = onBack(s.at)
            let front = onBack(s.at + s.width / 2), rear = onBack(s.at - s.width / 2)
            let sw = s.sweep * .pi / 180
            let dir = CGPoint(x: mid.n.x * cos(sw) + mid.t.x * sin(sw), y: mid.n.y * cos(sw) + mid.t.y * sin(sw))
            let tip = add(mid.p, dir, s.length + 0.5)
            let r = s.length * 0.12
            let path = CGMutablePath()
            path.move(to: add(front.p, front.n, -0.5))
            path.addCurve(to: add(tip, dir, -r),
                          control1: add(front.p, front.n, s.length * 0.75),
                          control2: add(add(tip, dir, -s.length * 0.35), mid.n, s.length * 0.12))
            path.addQuadCurve(to: add(add(tip, dir, -r * 1.2), mid.t, -r * 0.2), control: tip)
            path.addCurve(to: add(rear.p, rear.n, -0.5),
                          control1: add(tip, dir, -s.length * 0.45),
                          control2: add(rear.p, rear.n, s.length * 0.15))
            path.addLine(to: add(mid.p, mid.n, -1.5))
            path.closeSubpath()
            return path
        }

        /// 頭から胸: 額 → 鼻筋 → 少し上向きの細い鼻先 → あご → のど → 胸
        static let face: CGPath = {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 1.2, y: -7.7))
            p.addCurve(to: CGPoint(x: 5.6, y: -5.0), control1: CGPoint(x: 3.4, y: -7.9), control2: CGPoint(x: 4.9, y: -6.6))
            p.addCurve(to: CGPoint(x: 7.4, y: -4.55), control1: CGPoint(x: 6.3, y: -4.35), control2: CGPoint(x: 6.9, y: -4.35))
            p.addCurve(to: CGPoint(x: 7.3, y: -4.05), control1: CGPoint(x: 7.6, y: -4.45), control2: CGPoint(x: 7.55, y: -4.1))
            p.addCurve(to: CGPoint(x: 4.6, y: -2.35), control1: CGPoint(x: 6.5, y: -3.6), control2: CGPoint(x: 5.4, y: -2.75))
            p.addCurve(to: CGPoint(x: 3.0, y: -1.4), control1: CGPoint(x: 3.9, y: -2.05), control2: CGPoint(x: 3.3, y: -1.7))
            p.addLine(to: CGPoint(x: -1.0, y: -1.4))
            p.addLine(to: CGPoint(x: -1.0, y: -6.0))
            p.closeSubpath()
            return p
        }()

        /// 腹から尻(腹の前の端はあごの線の内側に入れる。はみ出すと出っ張りに見える)
        static let belly: CGPath = {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 2.6, y: -2.6))
            p.addCurve(to: CGPoint(x: 2.4, y: -1.3), control1: CGPoint(x: 2.7, y: -1.8), control2: CGPoint(x: 2.6, y: -1.4))
            p.addCurve(to: CGPoint(x: -4.6, y: -1.3), control1: CGPoint(x: 0.4, y: -1.1), control2: CGPoint(x: -2.6, y: -1.1))
            p.addCurve(to: CGPoint(x: -6.0, y: -2.8), control1: CGPoint(x: -5.4, y: -1.4), control2: CGPoint(x: -5.9, y: -2.0))
            p.addLine(to: CGPoint(x: -2.0, y: -4.5))
            p.closeSubpath()
            return p
        }()

        /// 背中(楕円の、腹より上だけ。下まで描くと足が隠れる)
        static let dome: CGPath = {
            let path = CGMutablePath()
            path.addLines(between: (0..<72).map { i in
                let a = CGFloat(i) * .pi * 2 / 72
                return CGPoint(x: back.c.x + back.rx * cos(a), y: min(back.c.y + back.ry * sin(a), -2.2))
            })
            path.closeSubpath()
            return path
        }()

        static let largeSpikes = large.map(spike)
        static let smallSpikes = small.map(spike)

        /// 足 1 本の前後のずれと上げる高さ。θ は 1 周を 2π とする角度。前へ出す間だけ上げる
        static func step(_ theta: CGFloat) -> (dx: CGFloat, lift: CGFloat) {
            (-stride * cos(theta), footLift * max(0, sin(theta)))
        }

        /// 短い足: 付け根(y = -1.6)が太く、先は前へ丸い。付け根は動かさず、足先ほど dx だけずらす
        static func leg(_ x: CGFloat, lift: CGFloat, w: CGFloat, dx: CGFloat) -> CGPath {
            let p = CGMutablePath()
            let y = -lift
            let s = dx / max(1.6 - lift, 0.2)
            let t = CGAffineTransform(translationX: x, y: 0).scaledBy(x: w, y: 1).translatedBy(x: -x, y: 0)
                .concatenating(CGAffineTransform(a: 1, b: 0, c: s, d: 1, tx: s * 1.6, ty: 0))
            p.move(to: CGPoint(x: x - 0.55, y: -1.6))
            p.addCurve(to: CGPoint(x: x - 0.45, y: y - 0.25), control1: CGPoint(x: x - 0.6, y: -1.0), control2: CGPoint(x: x - 0.55, y: y - 0.5))
            p.addCurve(to: CGPoint(x: x + 0.75, y: y), control1: CGPoint(x: x - 0.3, y: y + 0.02), control2: CGPoint(x: x + 0.4, y: y + 0.02))
            p.addCurve(to: CGPoint(x: x + 0.6, y: y - 0.55), control1: CGPoint(x: x + 1.0, y: y - 0.02), control2: CGPoint(x: x + 0.95, y: y - 0.45))
            p.addCurve(to: CGPoint(x: x + 0.55, y: -1.6), control1: CGPoint(x: x + 0.45, y: y - 0.8), control2: CGPoint(x: x + 0.5, y: -1.1))
            p.closeSubpath()
            var transform = t
            return p.copy(using: &transform) ?? p
        }

        /// 背中の角度 deg でのトゲの向き(前後のトゲの倒し方を補間)
        static func spikeDir(_ deg: CGFloat) -> CGPoint {
            var sweep = deg <= large.last!.at ? large.last!.sweep : large.first!.sweep
            for (a, b) in zip(large, large.dropFirst()) where deg <= a.at && deg >= b.at {
                sweep = a.sweep + (b.sweep - a.sweep) * (a.at - deg) / (a.at - b.at)
            }
            let o = onBack(deg)
            let sw = sweep * .pi / 180
            return CGPoint(x: o.n.x * cos(sw) + o.t.x * sin(sw), y: o.n.y * cos(sw) + o.t.y * sin(sw))
        }

        static func fur(scale: CGFloat, small: Bool) -> [CGPath] {
            furRows.prefix(small ? furSmallRows : furRows.count).flatMap { row in
                row.angles.map { deg -> CGPath in
                    let o = onBack(deg)
                    let c = CGPoint(x: furAnchor.x + (o.p.x - furAnchor.x) * row.scale,
                                    y: furAnchor.y + (o.p.y - furAnchor.y) * row.scale)
                    return streak(at: c, dir: spikeDir(deg),
                                  length: max(0.72 * row.size, small ? furMinLength / 1.6 / scale : 0),
                                  width: max(0.12 * row.size, small ? furMinWidth / 2 / scale : 0))
                }
            }
        }

        /// 胴(背中・顔・腹・トゲ・鼻)と、切り抜き(目・毛・耳)。足は含まない
        static func body(scale: CGFloat, eyeMinimum: CGSize, small: Bool) -> Shape {
            let fills = [dome, face, belly] + (small ? smallSpikes : largeSpikes)
                + [ellipse(CGPoint(x: 7.45, y: -4.35), 0.58, 0.55)]
            var cuts = [ellipse(CGPoint(x: 4.0, y: -5.2), max(0.3, eyeMinimum.width / 2 / scale),
                                max(0.36, eyeMinimum.height / 2 / scale))]
            cuts += fur(scale: scale, small: small)
            if !small { cuts.append(ear(CGPoint(x: 2.2, y: -6.0), radius: 0.55)) }
            return Shape(fills: fills, cuts: cuts)
        }
    }

    // MARK: - 丸まる

    /// 丸まった形(玉の中心が原点、右が前)
    private enum Curl {
        static let radius: CGFloat = 5.0
        /// 背中側のトゲ(玉の角度。0 が右、90 が下)
        static let largeAngles: [CGFloat] = [105, 128, 151, 174, 197, 220, 243, 266, 289, 312, 335]
        static let largeLengths: [CGFloat] = [1.0, 1.3, 1.6, 1.8, 1.9, 1.9, 1.9, 1.8, 1.6, 1.3, 1.0]
        static let smallAngles: [CGFloat] = [115, 150, 185, 220, 255, 290, 325]
        static let smallLengths: [CGFloat] = [1.4, 1.9, 2.1, 2.2, 2.1, 1.9, 1.4]
        static let lean: CGFloat = 38
        /// 右下(あごからおなか)のふくらみ: 玉の角度、丸の半径、玉の輪郭から外へ出す量
        static let cheekAt: CGFloat = 60
        static let cheekR: CGFloat = 2.4
        static let cheekOut: CGFloat = 0.4
        /// 膨らみ始め(grow が 0 のとき)の大きさ
        static let start: CGFloat = 0.85

        static func onBall(_ deg: CGFloat) -> (p: CGPoint, n: CGPoint) {
            let a = deg * .pi / 180
            let n = CGPoint(x: cos(a), y: sin(a))
            return (add(.zero, n, radius), n)
        }

        static func shape(scale: CGFloat, eyeMinimum: CGSize, grow: CGFloat) -> Shape {
            let k = start + (1 - start) * grow
            let small = scale * k < smallScale
            let angles = small ? smallAngles : largeAngles
            let lengths = small ? smallLengths : largeLengths
            var fills = [ellipse(.zero, radius, radius)]
            fills += angles.enumerated().map { i, deg in
                let o = onBall(deg)
                return leaf(at: o.p, normal: o.n, lean: lean, width: small ? 3.4 : 2.2, length: lengths[i])
            }
            // 鼻先: 玉の右下から少し上向きにのぞく。玉の内側の大きな丸から先の小さな丸までを包んで、付け根に段差を作らない
            let base = onBall(30)
            let tip = CGPoint(x: base.p.x + (small ? 2.1 : 1.7), y: base.p.y - 0.3)
            let tipR: CGFloat = small ? 0.45 : 0.35
            fills.append(CatFigure.blob([(add(base.p, base.n, -1.2), 1.5, 1.5), (tip, tipR, tipR)]))
            let cheek = onBall(cheekAt)
            fills.append(ellipse(add(cheek.p, cheek.n, -cheekR + cheekOut), cheekR, cheekR))
            fills.append(ellipse(CGPoint(x: tip.x + 0.1, y: tip.y - 0.1), small ? 0.75 : 0.6, small ? 0.7 : 0.56))
            // 目は鼻先の付け根の上。耳は目の斜め後ろ上の細い弧(大きいときだけ)
            let eye = CGPoint(x: 3.2, y: 0.5)
            let s = scale * k
            var cuts = [ellipse(eye, max(0.3, eyeMinimum.width / 2 / s), max(0.36, eyeMinimum.height / 2 / s))]
            if !small { cuts.append(ear(add(eye, CGPoint(x: -1.5, y: -1.0)), radius: 0.5)) }
            cuts += fur(small ? [160, 215, 270] : [140, 180, 220, 260, 300], inset: 1.3, scale: s, small: small)
            if !small { cuts += fur([160, 200, 240, 280], inset: 2.6, scale: s, small: small) }
            var t = CGAffineTransform(scaleX: k, y: k)
            return Shape(fills: fills.compactMap { $0.copy(using: &t) }, cuts: cuts.compactMap { $0.copy(using: &t) })
        }

        /// 毛の筋: 玉の内側の輪に、トゲと同じ向きで
        static func fur(_ angles: [CGFloat], inset: CGFloat, scale: CGFloat, small: Bool) -> [CGPath] {
            angles.map { deg in
                let a = deg * .pi / 180
                let n = CGPoint(x: cos(a), y: sin(a)), t = CGPoint(x: -n.y, y: n.x)
                let b = lean * .pi / 180
                let dir = CGPoint(x: n.x * cos(b) + t.x * sin(b), y: n.y * cos(b) + t.y * sin(b))
                return streak(at: add(.zero, n, radius - inset), dir: dir,
                              length: max(0.62, small ? Side.furMinLength / 1.6 / scale : 0),
                              width: max(0.11, small ? Side.furMinWidth / 2 / scale : 0))
            }
        }

        /// 葉の形のトゲ(横向きのトゲと同じ形を、玉の上の位置と向きで)
        static func leaf(at p: CGPoint, normal n: CGPoint, lean: CGFloat, width: CGFloat, length: CGFloat) -> CGPath {
            let t = CGPoint(x: -n.y, y: n.x)
            let a = lean * .pi / 180
            let dir = CGPoint(x: n.x * cos(a) + t.x * sin(a), y: n.y * cos(a) + t.y * sin(a))
            let lead = add(p, t, -width / 2), trail = add(p, t, width / 2)
            let tip = add(p, dir, length + 0.4)
            let path = CGMutablePath()
            path.move(to: add(lead, n, -0.4))
            path.addCurve(to: tip, control1: add(lead, n, length * 0.75),
                          control2: add(add(tip, dir, -length * 0.35), t, -length * 0.12))
            path.addCurve(to: add(trail, n, -0.4), control1: add(tip, dir, -length * 0.45),
                          control2: add(trail, n, length * 0.15))
            path.addLine(to: add(p, n, -1.2))
            path.closeSubpath()
            return path
        }
    }

    // MARK: - 部品

    /// 毛の筋: 付け根が太く、先(dir の向き)がとがる
    private static func streak(at c: CGPoint, dir: CGPoint, length l: CGFloat, width w: CGFloat) -> CGPath {
        let side = CGPoint(x: -dir.y, y: dir.x)
        let tip = add(c, dir, l), f = add(c, dir, -l * 0.6)
        let path = CGMutablePath()
        path.move(to: tip)
        path.addQuadCurve(to: add(f, side, w), control: add(c, side, w * 1.1))
        path.addQuadCurve(to: add(f, dir, -w), control: add(add(f, side, w), dir, -w))
        path.addQuadCurve(to: add(f, side, -w), control: add(add(f, side, -w), dir, -w))
        path.addQuadCurve(to: tip, control: add(c, side, -w * 1.1))
        path.closeSubpath()
        return path
    }

    /// 耳: 細い弧の切り抜き。欠けを前へ向ける
    private static func ear(_ center: CGPoint, radius: CGFloat) -> CGPath {
        let arc = CGMutablePath()
        arc.addArc(center: center, radius: radius, startAngle: .pi * 0.3, endAngle: .pi * 1.7, clockwise: false)
        return arc.copy(strokingWithWidth: 0.16, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }

    private static func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2), transform: nil)
    }

    private static func add(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat = 1) -> CGPoint {
        CGPoint(x: a.x + b.x * k, y: a.y + b.y * k)
    }

    private static func unit(_ v: CGPoint) -> CGPoint {
        let l = hypot(v.x, v.y)
        return CGPoint(x: v.x / l, y: v.y / l)
    }
}
