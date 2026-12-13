import CoreGraphics
import Foundation

/// ねこスキン: 回し車の中のねこ。
///
/// 座る形も走る形も、同じ部品(胸・腰・頭・前足・後ろ足・しっぽ)の値(`Pose`)で表し、形の間を補間してつなぐ。
/// 座る → 引っ張られて伸びる → 飛び込む → かがむ → 走る、が同じ横向きの絵で続く。
/// 走りは 6 つの形(ロータリーギャロップ)を順に補間し、残り時間が減るほど速く回す。
///
/// 座標は回し車の半径 9pt のときの pt。回し車の中心が原点で、y は下向き。
/// 角度(度)は 0 が真下、+ が前(右)。描く側で大きさに合わせて拡大し、置く。
enum CatFigure {
    static let wheelRadius: CGFloat = 9
    static let rim: CGFloat = 0.8
    static var inner: CGFloat { wheelRadius - rim }
    static let paw: CGFloat = 0.72

    struct Pose {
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
    ].map { Pose($0).scaled(0.8) }

    /// 走り始める前にかがむ形(縮んで宙に浮く形)。走りはこの番号から数え始める
    static let crouchIndex: CGFloat = 3

    /// phase(0, 1, 2, … と進む)の所の走りの形。整数の間は補間する
    static func runPose(phase: CGFloat) -> Pose {
        let base = floor(phase)
        let i = ((Int(base) % run.count) + run.count) % run.count
        return Pose.mix(run[i], run[(i + 1) % run.count], phase - base)
    }

    // MARK: - 形を置く

    /// 形の値から、足先などが床(回し車の内側の弧)に付く位置を求めた、部品の位置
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

    private static func floorY(at x: CGFloat) -> CGFloat {
        sqrt(max(inner * inner - x * x, 0))
    }

    private static func leg(_ origin: CGPoint, _ angle: CGFloat, _ length: CGFloat) -> CGPoint {
        let a = angle * .pi / 180
        return CGPoint(x: origin.x + length * sin(a), y: origin.y + length * cos(a))
    }

    static func solve(_ p: Pose) -> Solved {
        let shoulder = CGPoint(x: p[.cx] + 0.25 * p[.crx], y: p[.cy] + 0.35 * p[.cry])
        let hipJoint = CGPoint(x: p[.hx] - 0.05 * p[.hrx], y: p[.hy] + 0.25 * p[.hry])
        let fronts = [leg(shoulder, p[.f1], p[.lf]), leg(shoulder, p[.f2], p[.lf])]
        let knees = [leg(hipJoint, p[.t1], p[.lt]), leg(hipJoint, p[.t2], p[.lt])]
        let backs = [leg(knees[0], p[.s1], p[.ls]), leg(knees[1], p[.s2], p[.ls])]
        // 一番低い所(足先・お尻・胸の下)が床にちょうど付く高さ
        var contacts = (fronts + backs).map { CGPoint(x: $0.x, y: $0.y + paw) }
        contacts.append(CGPoint(x: p[.hx], y: p[.hy] + p[.hry]))
        contacts.append(CGPoint(x: p[.cx], y: p[.cy] + p[.cry]))
        let oy = contacts.map { floorY(at: p[.x] + $0.x) - $0.y }.min()! - p[.lift]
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

    /// 座っている形の腰。引っ張るときは、ここを根元の丸にする
    static let sitSolved = solve(sit)
    static var sitHipRadius: CGFloat { (sitSolved.hip.rx + sitSolved.hip.ry) / 2 }

    /// ねこの部品の形。部品ごとに塗る(重なりで穴があかないように、1 つの形にまとめない)。
    /// - Parameter pulled: 引っ張っている間。腰・後ろ足・しっぽは描かない(引っ張る形と `pulledEnd` で描く)
    static func parts(_ s: Solved, pulled: Bool = false) -> [CGPath] {
        var parts: [CGPath] = []
        for f in s.fronts {
            parts += taper(s.shoulder, f, 1.35, 0.95)
            parts.append(circle(f, paw * 0.85))
        }
        if !pulled {
            for (knee, back) in zip(s.knees, s.backs) {
                parts += taper(s.hipJoint, knee, 1.9, 1.3)
                parts += taper(knee, back, 1.1, 0.9)
                parts.append(circle(back, paw * 0.85))
            }
        }
        let (cc, crx, cry) = s.chest
        let (hc, hrx, hry) = s.hip
        parts.append(ellipse(cc, crx, cry))
        if pulled {
            parts.append(polygon([
                CGPoint(x: cc.x, y: cc.y - cry * 0.92), CGPoint(x: hc.x, y: hc.y - hry * 0.5),
                CGPoint(x: hc.x, y: hc.y + hry * 0.3), CGPoint(x: cc.x, y: cc.y + cry * 0.6),
            ]))
        } else {
            parts.append(ellipse(hc, hrx, hry))
            // 胸と腰をつなぐ胴。背中はまっすぐ、おなかは少し上がる
            parts.append(polygon([
                CGPoint(x: cc.x, y: cc.y - cry * 0.92), CGPoint(x: hc.x, y: hc.y - hry * 0.92),
                CGPoint(x: hc.x, y: hc.y + hry * 0.6), CGPoint(x: cc.x, y: cc.y + cry * 0.6),
            ]))
        }
        let (hd, hr) = s.head
        parts.append(circle(hd, hr))
        parts += taper(hd, CGPoint(x: cc.x + crx * 0.3, y: cc.y - cry * 0.3), hr * 1.3, cry * 1.3)
        parts += ears(hd, hr)
        if !pulled {
            parts += tail(from: s.tailStart, angle: s.tail0, curl: s.curl, length: hr * 2.7)
        }
        return parts
    }

    /// 引っ張っている間の腰の先: 後ろ足 2 本としっぽ。
    /// - Parameters:
    ///   - tip: 先の丸の中心
    ///   - radius: 先の丸の今の半径
    ///   - direction: 引っ張る向き(単位ベクトル)
    ///   - grow: 伸びた割合(0 → 1)。伸びるほど足としっぽを大きくする
    ///   - sway: しっぽの揺れ(-1 → 1)
    static func pulledEnd(tip: CGPoint, radius: CGFloat, direction: CGPoint, grow: CGFloat, sway: CGFloat) -> [CGPath] {
        let perp = CGPoint(x: -direction.y, y: direction.x)
        var parts: [CGPath] = []
        for side: CGFloat in [-1, 1] {
            let paw = CGPoint(
                x: tip.x + direction.x * radius * 0.85 + perp.x * side * radius * 0.5,
                y: tip.y + direction.y * radius * 0.85 + perp.y * side * radius * 0.5
            )
            parts.append(circle(paw, 1.1 + 0.6 * grow))
        }
        let theta = atan2(perp.y, perp.x) * 180 / .pi + 30 * sway
        let start = CGPoint(x: tip.x + perp.x * radius * 0.7, y: tip.y + perp.y * radius * 0.7)
        parts += tail(from: start, angle: theta, curl: 70, length: 9.5 * grow + 1, width: 1.3 + 0.5 * grow)
        return parts
    }

    /// 座っているときのしっぽ(引っ張り始め、先の丸がまだ小さい間)
    static func sittingTail(hipCenter: CGPoint, sway: CGFloat) -> [CGPath] {
        let r = sitHipRadius
        let start = CGPoint(x: hipCenter.x - r * 0.85, y: hipCenter.y + r * 0.1)
        return tail(from: start, angle: sit[.tail0] + 6 * sway, curl: sit[.curl], length: sit[.headR] * 2.7)
    }

    /// 回し車の輪と、薄い輻(や)。輻が回って、走っているのが分かる
    static func wheel(rotation: CGFloat) -> (ring: CGPath, spokes: [CGPath]) {
        let r = wheelRadius - rim / 2
        let ring = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil)
        let spokes = (0..<4).flatMap { k -> [CGPath] in
            let a = rotation + CGFloat(k) * .pi / 2
            return taper(.zero, CGPoint(x: inner * cos(a), y: inner * sin(a)), 0.45, 0.45)
        }
        return (ring, spokes)
    }

    /// 回し車の内側(走るねこの足やしっぽが外へ出ないよう、ここで切る)
    static var innerClip: CGPath {
        let r = inner - 0.1
        return CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil)
    }

    /// 輻の濃さ
    static let spokeAlpha: CGFloat = 0.31

    // MARK: - 部品の形

    private static func circle(_ c: CGPoint, _ r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil)
    }

    private static func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2), transform: nil)
    }

    private static func polygon(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// 太さが w0 から w1 へ変わる棒。端は丸い
    private static func taper(_ a: CGPoint, _ b: CGPoint, _ w0: CGFloat, _ w1: CGFloat) -> [CGPath] {
        let dx = b.x - a.x, dy = b.y - a.y
        let n = max(hypot(dx, dy), 0.0001)
        let nx = -dy / n, ny = dx / n
        return [
            polygon([
                CGPoint(x: a.x + nx * w0 / 2, y: a.y + ny * w0 / 2), CGPoint(x: b.x + nx * w1 / 2, y: b.y + ny * w1 / 2),
                CGPoint(x: b.x - nx * w1 / 2, y: b.y - ny * w1 / 2), CGPoint(x: a.x - nx * w0 / 2, y: a.y - ny * w0 / 2),
            ]),
            circle(a, w0 / 2),
            circle(b, w1 / 2),
        ]
    }

    /// 横向きの頭に立つ 2 つの耳(手前と、少し後ろ)
    private static func ears(_ c: CGPoint, _ r: CGFloat) -> [CGPath] {
        [(CGFloat(0), CGFloat(1)), (CGFloat(-0.55), CGFloat(0.9))].map { back, size in
            let base = -CGFloat.pi / 2 + back
            func point(_ angle: CGFloat, _ length: CGFloat) -> CGPoint {
                CGPoint(x: c.x + length * cos(angle), y: c.y + length * sin(angle))
            }
            return polygon([point(base - 0.55, r * 0.95), point(base - 0.12, r * 1.85 * size), point(base + 0.5, r * 0.95)])
        }
    }

    /// 付け根から、だんだん向きを変えながら伸びるしっぽ。angle は普通の数学の向き(度、y は下向き)
    private static func tail(from start: CGPoint, angle: CGFloat, curl: CGFloat, length: CGFloat, width: CGFloat = 1.25) -> [CGPath] {
        let steps = 14
        var points = [start]
        var theta = angle * .pi / 180
        let step = length / CGFloat(steps)
        for _ in 0..<steps {
            theta += curl * .pi / 180 / CGFloat(steps)
            let last = points[points.count - 1]
            points.append(CGPoint(x: last.x + step * cos(theta), y: last.y + step * sin(theta)))
        }
        return (0..<steps).flatMap { i -> [CGPath] in
            let w = width * (1 - 0.35 * CGFloat(i) / CGFloat(steps + 1))
            return taper(points[i], points[i + 1], w, w)
        }
    }
}
