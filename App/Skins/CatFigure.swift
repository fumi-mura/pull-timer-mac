import CoreGraphics
import Foundation

/// ねこスキンのねこ。
///
/// 座る形・走る形・つままれた形を、同じ部品(胸・腰・頭・前足・後ろ足・しっぽ)の値(`Pose`)で表し、
/// 形の間を補間してつなぐ。走りは 6 つの形(ロータリーギャロップ)を順に補間して、速さを自由に変えられる。
///
/// 座標は「単位」で表す(待機中の丸の中に座る大きさで、内側の半径が 8.2)。原点は体の真ん中あたり、
/// y は下向き。角度(度)は 0 が真下、+ が前(右)。描く側で大きさに合わせて拡大し、置く。
enum CatFigure {
    /// 待機中の丸の内側の半径(単位)。座る形はこの丸の底に座る
    static let ringInner: CGFloat = 8.2
    static let paw: CGFloat = 0.72

    struct Pose: Equatable {
        enum Key: Int, CaseIterable {
            case x, cx, cy, crx, cry, hx, hy, hrx, hry, headX, headY, headR
            case lf, f1, f2, lt, ls, t1, s1, t2, s2, tail0, curl, lift
        }

        /// 大きさを表す値(全体を縮めるときに一緒に縮める)。角度は縮めない
        private static let lengths: Set<Key> = [
            .x, .cx, .cy, .crx, .cry, .hx, .hy, .hrx, .hry, .headX, .headY, .headR, .lf, .lt, .ls, .lift,
        ]

        var values: [CGFloat]

        init(_ values: [CGFloat]) {
            precondition(values.count == Key.allCases.count)
            self.values = values
        }

        subscript(_ key: Key) -> CGFloat { values[key.rawValue] }

        func scaled(_ k: CGFloat) -> Pose {
            Pose(Key.allCases.map { Self.lengths.contains($0) ? values[$0.rawValue] * k : values[$0.rawValue] })
        }

        static func mix(_ a: Pose, _ b: Pose, _ t: CGFloat) -> Pose {
            Pose(zip(a.values, b.values).map { $0 + ($1 - $0) * t })
        }
    }

    // 値の並び: x, 胸(x y 横 縦), 腰(x y 横 縦), 頭(x y 半径), 前足(長さ 角度 角度),
    // 後ろ足(太もも すね 太もも角度 すね角度 太もも角度 すね角度), しっぽ(向き 曲がり), 浮き
    /// 座っている形(横向き)。しっぽは背中に沿って上へ巻く
    static let sit = Pose([
        -0.4, 1.5, -2.6, 2.2, 3.0, -0.5, 0.4, 3.9, 3.7, 2.1, -6.4, 2.8,
        5.6, -2, 4, 1.6, 1.4, 70, -40, 60, -50, 175, 125, 0,
    ]).scaled(0.92)

    /// 走りの 6 つの形。0: 伸びきって宙に浮く 1: 前足が着く 2: 前足で蹴る
    /// 3: 縮んで宙に浮く 4: 後ろ足が着く 5: 後ろ足で蹴る
    static let run: [Pose] = [
        [-1.0, 3.2, 0.0, 2.7, 2.3, -3.0, 0.1, 2.6, 2.4, 5.9, -1.5, 2.5, 4.2, 50, 40, 2.7, 2.6, -45, -72, -34, -62, 205, 25, 0.3],
        [-1.0, 2.9, 0.2, 2.7, 2.3, -2.8, -0.1, 2.6, 2.4, 5.6, -1.0, 2.5, 4.2, 22, 6, 2.7, 2.6, -58, -84, -46, -74, 200, 10, 0],
        [-1.0, 2.5, 0.3, 2.6, 2.4, -2.3, -0.5, 2.7, 2.5, 5.1, -0.9, 2.5, 4.2, -18, -34, 2.7, 2.6, 8, -30, -4, -42, 192, -10, 0],
        [-1.0, 2.0, 0.0, 2.6, 2.5, -1.9, -0.7, 2.8, 2.6, 4.7, -1.3, 2.5, 4.2, -44, -32, 2.7, 2.6, 48, 6, 38, -6, 185, -25, 0.3],
        [-1.0, 2.3, -0.2, 2.6, 2.4, -2.2, -0.3, 2.7, 2.5, 5.0, -1.8, 2.5, 4.2, -22, -6, 2.7, 2.6, 34, -12, 22, -22, 195, -5, 0],
        [-1.0, 2.8, -0.3, 2.7, 2.3, -2.7, 0.0, 2.6, 2.4, 5.6, -2.0, 2.5, 4.2, 26, 14, 2.7, 2.6, -14, -46, -24, -58, 200, 15, 0],
    ].map { strengthened(Pose($0).scaled(0.8)) }

    /// 走る形を強める: 足を長く、開きを大きく。しっぽは胴とほぼ平行に後ろへ伸び、走りに遅れてしなる。頭は少し上げる
    private static func strengthened(_ p: Pose) -> Pose {
        var v = p.values
        func set(_ key: Pose.Key, _ f: (CGFloat) -> CGFloat) { v[key.rawValue] = f(v[key.rawValue]) }
        set(.lf) { $0 * 1.2 }
        set(.lt) { $0 * 1.15 }
        set(.ls) { $0 * 1.15 }
        for key in [Pose.Key.f1, .f2, .t1, .s1, .t2, .s2] { set(key) { $0 * 1.15 } }
        set(.tail0) { 180 + ($0 - 180) * 0.5 }
        set(.curl) { $0 * 1.5 }
        set(.headX) { $0 - 0.2 }
        set(.headY) { $0 - 0.5 }
        return Pose(v)
    }

    /// 首の後ろをつままれて、ぶら下がる形。体は縦、足としっぽは下へ垂れる
    static let hold = Pose([
        0.0, 0.4, -1.2, 2.0, 2.6, 0.0, 3.6, 2.3, 2.8, 1.0, -5.0, 2.4,
        3.6, 8, -4, 2.0, 2.0, 10, -6, -6, 4, 100, -40, 0,
    ])
    /// つまむ所(首の後ろ)。ぶら下がる形はここで吊る
    static let scruff = CGPoint(x: 0.4, y: -2.6)

    /// 走り始める前にかがむ形(縮んで宙に浮く形)。走りはこの番号から数え始める
    static let crouchIndex: CGFloat = 3

    /// 走る形が、しっぽを除いて収まる範囲(単位、床なし)。メニューバーではこれを動物の場所に合わせて大きさを決める
    /// (しっぽは後ろへはみ出して、カプセルの端で切れてよい)
    static let runBodyBounds: CGRect = bounds(of: run)

    /// 形が、しっぽを除いて収まる範囲(単位、床なし)
    static func bounds(of poses: [Pose]) -> CGRect {
        var box = CGRect.null
        for pose in poses {
            for part in bodyParts(solve(pose, floor: .none)) {
                box = box.union(part.boundingBoxOfPath)
            }
        }
        return box
    }

    /// phase(0, 1, 2, … と進む)の所の走りの形。整数の間は補間する
    static func runPose(phase: CGFloat) -> Pose {
        let base = floor(phase)
        let i = ((Int(base) % run.count) + run.count) % run.count
        return Pose.mix(run[i], run[(i + 1) % run.count], phase - base)
    }

    // MARK: - 形を置く

    /// 足を着く床
    enum Floor {
        /// 待機中の丸の底(半径 ringInner の円の内側)
        case ring
        /// 平らな床。原点からの y(単位)
        case flat(CGFloat)
        /// 床なし(つままれて宙にいる)。形の値のまま置く
        case none
    }

    /// 形の値から求めた、部品の位置
    struct Solved {
        var chest: (center: CGPoint, rx: CGFloat, ry: CGFloat)
        var hip: (center: CGPoint, rx: CGFloat, ry: CGFloat)
        var head: (center: CGPoint, radius: CGFloat)
        var shoulder: CGPoint
        var hipJoint: CGPoint
        var fronts: [CGPoint]
        var knees: [CGPoint]
        var backs: [CGPoint]
        var tail0: CGFloat
        var curl: CGFloat

        var tailStart: CGPoint {
            CGPoint(x: hip.center.x - hip.rx * 0.85, y: hip.center.y + hip.ry * 0.1)
        }
    }

    private static func leg(_ origin: CGPoint, _ angle: CGFloat, _ length: CGFloat) -> CGPoint {
        let a = angle * .pi / 180
        return CGPoint(x: origin.x + length * sin(a), y: origin.y + length * cos(a))
    }

    /// 足先などの一番低い所が床にちょうど付くように置く
    static func solve(_ p: Pose, floor: Floor = .ring) -> Solved {
        let shoulder = CGPoint(x: p[.cx] + 0.25 * p[.crx], y: p[.cy] + 0.35 * p[.cry])
        let hipJoint = CGPoint(x: p[.hx] - 0.05 * p[.hrx], y: p[.hy] + 0.25 * p[.hry])
        let fronts = [leg(shoulder, p[.f1], p[.lf]), leg(shoulder, p[.f2], p[.lf])]
        let knees = [leg(hipJoint, p[.t1], p[.lt]), leg(hipJoint, p[.t2], p[.lt])]
        let backs = [leg(knees[0], p[.s1], p[.ls]), leg(knees[1], p[.s2], p[.ls])]
        var contacts = (fronts + backs).map { CGPoint(x: $0.x, y: $0.y + paw) }
        contacts.append(CGPoint(x: p[.hx], y: p[.hy] + p[.hry]))
        contacts.append(CGPoint(x: p[.cx], y: p[.cy] + p[.cry]))
        let oy: CGFloat
        switch floor {
        case .ring:
            oy = contacts.map { point -> CGFloat in
                let x = p[.x] + point.x
                return sqrt(max(ringInner * ringInner - x * x, 0)) - point.y
            }.min()! - p[.lift]
        case .flat(let y):
            oy = contacts.map { y - $0.y }.min()! - p[.lift]
        case .none:
            oy = 0
        }
        let o = CGPoint(x: p[.x], y: oy)
        func a(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + o.x, y: point.y + o.y) }
        return Solved(
            chest: (a(CGPoint(x: p[.cx], y: p[.cy])), p[.crx], p[.cry]),
            hip: (a(CGPoint(x: p[.hx], y: p[.hy])), p[.hrx], p[.hry]),
            head: (a(CGPoint(x: p[.headX], y: p[.headY])), p[.headR]),
            shoulder: a(shoulder),
            hipJoint: a(hipJoint),
            fronts: fronts.map(a),
            knees: knees.map(a),
            backs: backs.map(a),
            tail0: p[.tail0],
            curl: p[.curl]
        )
    }

    // MARK: - 形

    /// 頭の大きさ(形の値の半径に対して)。小さく描いてもねこと分かるよう、頭は大きめ
    private static let headScale: CGFloat = 1.24

    /// ねこの形。部品を円・楕円の包み(凸包)でつなぎ、継ぎ目のない輪郭にする。
    /// 部品ごとに塗る(重なりで穴があかないように、1 つの形にまとめない)
    static func parts(_ s: Solved) -> [CGPath] {
        bodyParts(s) + tailParts(s)
    }

    /// しっぽ以外(足・胴・首・頭・耳)
    static func bodyParts(_ s: Solved) -> [CGPath] {
        var parts: [CGPath] = []
        // 足: 付け根が太く、先が細い。足先は少し横長の丸
        for f in s.fronts {
            parts.append(blob([(s.shoulder, 0.8, 0.8), (f, 0.45, 0.45)]))
            parts.append(blob([(CGPoint(x: f.x + 0.15, y: f.y + 0.05), 0.62, 0.42)]))
        }
        for (knee, back) in zip(s.knees, s.backs) {
            parts.append(blob([(s.hipJoint, 1.1, 1.1), (knee, 0.62, 0.62)]))
            parts.append(blob([(knee, 0.58, 0.58), (back, 0.42, 0.42)]))
            parts.append(blob([(CGPoint(x: back.x + 0.15, y: back.y + 0.05), 0.62, 0.42)]))
        }
        // 胴: 胸と腰を包む。丸みを出すため少しふくらませ、おなかにも丸を足す
        let (cc, chestRx, chestRy) = s.chest
        let (hc, hipRx, hipRy) = s.hip
        let crx = chestRx * 1.06, cry = chestRy * 1.2, hrx = hipRx * 1.06, hry = hipRy * 1.2
        let belly = CGPoint(x: (cc.x + hc.x) / 2, y: (cc.y + hc.y) / 2 + (cry + hry) * 0.18)
        parts.append(blob([(cc, crx, cry), (hc, hrx, hry), (belly, (crx + hrx) * 0.42, (cry + hry) * 0.4)]))
        // 首: 頭の下と胸の上を包む
        let (hd, radius) = s.head
        let hr = radius * headScale
        let neck = CGPoint(x: cc.x + crx * 0.35, y: cc.y - cry * 0.25)
        parts.append(blob([(hd, hr * 0.7, hr * 0.7), (neck, crx * 0.75, cry * 0.75)]))
        // 頭: 少し横長で、口もとが前へ少し出る
        parts.append(blob([(hd, hr * 1.04, hr * 0.94), (CGPoint(x: hd.x + hr * 0.5, y: hd.y + hr * 0.32), hr * 0.55, hr * 0.48)]))
        // 耳: 角の丸い三角。前の耳は立ち、後ろの耳は少し寝る
        for (back, size) in [(CGFloat(0.05), CGFloat(1)), (CGFloat(-0.6), CGFloat(0.86))] {
            let base = -CGFloat.pi / 2 + back
            func point(_ angle: CGFloat, _ length: CGFloat) -> CGPoint {
                CGPoint(x: hd.x + length * cos(angle), y: hd.y + length * sin(angle))
            }
            parts.append(blob([
                (point(base - 0.55, hr * 0.78), 0.3, 0.3),
                (point(base + 0.5, hr * 0.78), 0.3, 0.3),
                (point(base - 0.08, hr * 1.62 * size), 0.18, 0.18),
            ]))
        }
        return parts
    }

    /// しっぽ: 付け根から、だんだん向きを変えながら伸びる。付け根が太く、先へ細くなり、先は丸い。
    /// 向き(tail0)は普通の数学の向き(度、y は下向き)
    static func tailParts(_ s: Solved) -> [CGPath] {
        let steps = 14
        var points = [s.tailStart]
        var theta = s.tail0 * .pi / 180
        let step = s.head.radius * 3.0 / CGFloat(steps)
        for _ in 0..<steps {
            theta += s.curl * .pi / 180 / CGFloat(steps)
            let last = points[points.count - 1]
            points.append(CGPoint(x: last.x + step * cos(theta), y: last.y + step * sin(theta)))
        }
        return (0..<steps).map { i in
            let w0 = 0.78 - 0.4 * CGFloat(i) / CGFloat(steps)
            let w1 = 0.78 - 0.4 * CGFloat(i + 1) / CGFloat(steps)
            return blob([(points[i], w0, w0), (points[i + 1], w1, w1)])
        }
    }

    // MARK: - 部品の形

    /// 円・楕円(中心、横の半径、縦の半径)をまとめて包んだ形
    private static func blob(_ shapes: [(CGPoint, CGFloat, CGFloat)]) -> CGPath {
        var points: [CGPoint] = []
        points.reserveCapacity(shapes.count * 24)
        for (c, rx, ry) in shapes {
            for i in 0..<24 {
                let t = CGFloat(i) * 2 * .pi / 24
                points.append(CGPoint(x: c.x + rx * cos(t), y: c.y + ry * sin(t)))
            }
        }
        let path = CGMutablePath()
        path.addLines(between: convexHull(points))
        path.closeSubpath()
        return path
    }

    /// 点を包む凸多角形(反時計回り)
    private static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard sorted.count > 2 else { return sorted }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [CGPoint] = []
        for p in sorted {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        var upper: [CGPoint] = []
        for p in sorted.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }
}
