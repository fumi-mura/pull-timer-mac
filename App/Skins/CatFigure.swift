import CoreGraphics
import Foundation

/// ねこスキンのねこ。形の決め方とコツは `docs/mascot.md`。
///
/// 座る形・走る形・つままれた形を、同じ部品(胸・腰・頭・前足・後ろ足・しっぽ)の値(`Pose`)で表し、
/// 形の間を補間してつなぐ。走りは 6 つの形(ロータリーギャロップ)を順に補間して、速さを自由に変えられる。
/// 頭は大きく丸く、体も丸い。座って待つときは正面を向き、走るときとつままれたときは進む方へ斜め前を向く(`face`)。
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
            /// 顔の向き。0 は正面(座って待つ)、1 は進む方へ斜め前(走る・つままれる)。
            /// 目・鼻・口・耳の位置、座るときの手足、しっぽと後ろ足の付け根をまとめて切り替える
            case face
            /// しっぽのしなり(度)。振れ幅 × sin(波の位置)と × cos(波の位置)で持ち、補間しても波の位置が跳ばないようにする
            case waveSin, waveCos
            /// 丸まったときの玉の半径。0 なら玉はない。補間すると、体の真ん中から玉がふくらむ
            case ball
            /// ハリネズミだけが使う値(`HedgehogFigure`)。ぶら下がり具合(0 は横向き、1 は縦にぶら下がる)と、全体の大きさ
            case hang, size
        }

        /// 大きさを表す値(全体を縮めるときに一緒に縮める)。角度は縮めない
        private static let lengths: Set<Key> = [
            .x, .cx, .cy, .crx, .cry, .hx, .hy, .hrx, .hry, .headX, .headY, .headR, .lf, .lt, .ls, .lift, .ball,
        ]

        var values: [CGFloat]

        init(_ values: [CGFloat]) {
            precondition(values.count == Key.allCases.count)
            self.values = values
        }

        /// 体の値(face より前)に、顔の向きと玉の半径を足す。しっぽは波打たせない
        init(body: [CGFloat], face: CGFloat, ball: CGFloat = 0) {
            self.init(body + [face, 0, 0, ball, 0, 1])
        }

        subscript(_ key: Key) -> CGFloat {
            get { values[key.rawValue] }
            set { values[key.rawValue] = newValue }
        }

        func scaled(_ k: CGFloat) -> Pose {
            Pose(Key.allCases.map { Self.lengths.contains($0) ? values[$0.rawValue] * k : values[$0.rawValue] })
        }

        static func mix(_ a: Pose, _ b: Pose, _ t: CGFloat) -> Pose {
            Pose(zip(a.values, b.values).map { $0 + ($1 - $0) * t })
        }
    }

    // MARK: - 形

    // 値の並び: x, 胸(x y 横 縦), 腰(x y 横 縦), 頭(x y 半径), 前足(長さ 角度 角度),
    // 後ろ足(太もも すね 太もも角度 すね角度 太もも角度 すね角度), しっぽ(向き 曲がり), 浮き

    /// 座っている形(正面を向く)。手足は `sitLimbs` で足す。体は頭の真下に置き、背中がふくらまないよう腰を細くする
    static let sit: Pose = {
        var p = rounder(Pose(body: [
            -0.4, 1.5, -2.6, 2.2, 3.0, -0.5, 0.4, 3.9, 3.7, 2.1, -6.4, 2.8,
            5.6, -2, 4, 1.6, 1.4, 70, -40, 60, -50, 175, 125, 0,
        ], face: 0).scaled(0.92)).scaled(0.86)
        p[.headX] -= 0.6
        p[.headY] += 0.2
        p[.cx] += 0.4
        p[.hx] += 0.7
        p[.hrx] *= 0.88
        p[.lift] = 1.6
        return p
    }()

    /// 走りの 6 つの形。0: 伸びきって宙に浮く 1: 前足が着く 2: 前足で蹴る
    /// 3: 縮んで宙に浮く 4: 後ろ足が着く 5: 後ろ足で蹴る
    static let run: [Pose] = {
        let base: [Pose] = [
            [-1.0, 3.2, 0.0, 2.7, 2.3, -3.0, 0.1, 2.6, 2.4, 5.9, -1.5, 2.5, 4.2, 50, 40, 2.7, 2.6, -45, -72, -34, -62, 205, 25, 0.3],
            [-1.0, 2.9, 0.2, 2.7, 2.3, -2.8, -0.1, 2.6, 2.4, 5.6, -1.0, 2.5, 4.2, 22, 6, 2.7, 2.6, -58, -84, -46, -74, 200, 10, 0],
            [-1.0, 2.5, 0.3, 2.6, 2.4, -2.3, -0.5, 2.7, 2.5, 5.1, -0.9, 2.5, 4.2, -18, -34, 2.7, 2.6, 8, -30, -4, -42, 192, -10, 0],
            [-1.0, 2.0, 0.0, 2.6, 2.5, -1.9, -0.7, 2.8, 2.6, 4.7, -1.3, 2.5, 4.2, -44, -32, 2.7, 2.6, 48, 6, 38, -6, 185, -25, 0.3],
            [-1.0, 2.3, -0.2, 2.6, 2.4, -2.2, -0.3, 2.7, 2.5, 5.0, -1.8, 2.5, 4.2, -22, -6, 2.7, 2.6, 34, -12, 22, -22, 195, -5, 0],
            [-1.0, 2.8, -0.3, 2.7, 2.3, -2.7, 0.0, 2.6, 2.4, 5.6, -2.0, 2.5, 4.2, 26, 14, 2.7, 2.6, -14, -46, -24, -58, 200, 15, 0],
        ].map { strengthened(Pose(body: $0, face: 1).scaled(0.8)) }
        // 4 本足に見えるよう、前足・後ろ足とも対の 2 本目を 1 コマ遅らせる
        let staggered = base.indices.map { i -> Pose in
            var p = base[i]
            let next = base[(i + 1) % base.count]
            p[.f2] = next[.f1]
            p[.t2] = next[.t1]
            p[.s2] = next[.s1]
            return p
        }
        let poses = amplified(staggered.map(rounder), 1.3, keys: [.f1, .f2, .t1, .s1, .t2, .s2, .curl, .cy, .hy, .headY])
        return poses.enumerated().map { i, pose in
            var p = pose
            // 頭を少し前へ出し、しっぽは少し上げる
            p[.headX] += 0.35
            p[.tail0] += 12
            // しっぽのしなり: 波の位置は 1 周で 1 回り
            let phase = CGFloat(i) / CGFloat(poses.count) * 2 * .pi
            p[.waveSin] = tailWave * sin(phase)
            p[.waveCos] = tailWave * cos(phase)
            return p
        }
    }()

    /// 首の後ろをつままれて、ぶら下がる形。体は縦、前足は胸の前に下ろし、後ろ足としっぽは下へ垂れる
    static let hold = longerLegs(rounder(Pose(body: [
        0.0, 0.6, -1.4, 1.7, 2.4, 0.0, 2.8, 2.0, 2.4, 1.3, -5.1, 2.4,
        4.4, 30, 16, 2.4, 2.3, 14, -6, -8, 6, 96, -70, 0,
    ], face: 1)))

    /// 丸まった形(タイマーが始まるとき、回りながらこの形になって丸に入る)。
    /// 体の部品をどう組んでも卵の形になるので、真ん丸の玉(`ball`)を重ね、体と足はその中にしまう。
    /// 外に出るのは、頭の上の耳と、後ろへ出て先が上へ巻くしっぽだけ。丸の中に座る形と同じ大きさで描いて、丸に収まる
    static let curl = Pose(body: [
        -0.24, 0.2, 0.3, 3.2, 2.8, -0.2, 0.3, 3.2, 2.8, 0.9, -1.9, 1.9,
        0.5, 100, 90, 0.5, 0.4, 90, -100, 80, -110, 185, 120, 0.3,
    ], face: 1, ball: 4.7).scaled(1.25)

    /// 走るしっぽのしなりの振れ幅(度)
    private static let tailWave: CGFloat = 55

    /// 走る形を強める: 足を長く、開きを大きく。しっぽは胴とほぼ平行に後ろへ伸び、走りに遅れてしなる。頭は少し上げる
    private static func strengthened(_ p: Pose) -> Pose {
        var p = longerLegs(p)
        p[.lf] *= 1.2
        p[.lt] *= 1.15
        p[.ls] *= 1.15
        for key in [Pose.Key.f1, .f2, .t1, .s1, .t2, .s2] { p[key] *= 1.15 }
        p[.tail0] = 180 + (p[.tail0] - 180) * 0.5
        p[.curl] *= 1.5
        p[.headX] -= 0.2
        p[.headY] -= 0.5
        return p
    }

    /// 走る形とつままれた形の足を長くする(丸くしたときに短くしすぎた分を戻す。座る形の手足は `sitLimbs` で別に描く)
    private static func longerLegs(_ p: Pose) -> Pose {
        var p = p
        for key in [Pose.Key.lf, .lt, .ls] { p[key] *= 1.25 }
        return p
    }

    /// 丸いねこにする: 足を短く、頭と体を大きく、胸と腰を寄せる
    private static func rounder(_ p: Pose) -> Pose {
        var p = p
        for key in [Pose.Key.lf, .lt, .ls] { p[key] *= 0.8 }
        p[.headR] *= 1.12
        for key in [Pose.Key.crx, .cry, .hrx, .hry] { p[key] *= 1.06 }
        let mid = (p[.cx] + p[.hx]) / 2
        p[.cx] = mid + (p[.cx] - mid) * 0.8
        p[.hx] = mid + (p[.hx] - mid) * 0.8
        p[.headX] += (p[.cx] - p[.headX]) * 0.18
        p[.headY] += (p[.cy] - p[.headY]) * 0.12
        return p
    }

    /// 形の違いを強める(形どうしの平均からのずれを広げる)
    private static func amplified(_ poses: [Pose], _ amount: CGFloat, keys: [Pose.Key]) -> [Pose] {
        let n = CGFloat(poses.count)
        return poses.map { pose in
            var p = pose
            for key in keys {
                let mean = poses.map { $0[key] }.reduce(0, +) / n
                p[key] = mean + (pose[key] - mean) * amount
            }
            return p
        }
    }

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
        var face: CGFloat
        var waveSin: CGFloat
        var waveCos: CGFloat
        /// 丸まったときの玉(半径 0 ならない)
        var ball: (center: CGPoint, radius: CGFloat)

        /// しっぽの付け根。正面を向いて座るときは、背中ではなくお尻から生やす
        var tailStart: CGPoint {
            let sitting = 1 - face
            return CGPoint(x: hip.center.x - hip.rx * (0.85 - 0.15 * sitting), y: hip.center.y + hip.ry * (0.1 + 0.45 * sitting))
        }
    }

    /// 玉の中心: 胸と腰の真ん中から、少し前の上(耳が頭の上に出て、しっぽの付け根が玉の中に入る所)
    private static func ballCenter(_ p: Pose) -> CGPoint {
        CGPoint(x: (p[.cx] + p[.hx]) / 2 + 0.085 * p[.ball], y: (p[.cy] + p[.hy]) / 2 - 0.043 * p[.ball])
    }

    private static func leg(_ origin: CGPoint, _ angle: CGFloat, _ length: CGFloat) -> CGPoint {
        let a = angle * .pi / 180
        return CGPoint(x: origin.x + length * sin(a), y: origin.y + length * cos(a))
    }

    /// 足先などの一番低い所が床にちょうど付くように置く
    static func solve(_ p: Pose, floor: Floor = .ring) -> Solved {
        let shoulder = CGPoint(x: p[.cx] + 0.25 * p[.crx], y: p[.cy] + 0.35 * p[.cry])
        // 斜め前を向くとき(走る・つままれる)は、後ろ足を腰の後ろ寄りから生やす
        let hipJoint = CGPoint(x: p[.hx] - (0.05 + 0.38 * p[.face]) * p[.hrx], y: p[.hy] + 0.25 * p[.hry])
        let fronts = [leg(shoulder, p[.f1], p[.lf]), leg(shoulder, p[.f2], p[.lf])]
        let knees = [leg(hipJoint, p[.t1], p[.lt]), leg(hipJoint, p[.t2], p[.lt])]
        let backs = [leg(knees[0], p[.s1], p[.ls]), leg(knees[1], p[.s2], p[.ls])]
        let ball = ballCenter(p)
        var contacts = (fronts + backs).map { CGPoint(x: $0.x, y: $0.y + paw) }
        if p[.ball] > 0 { contacts.append(CGPoint(x: ball.x, y: ball.y + p[.ball])) }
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
            curl: p[.curl],
            face: p[.face],
            waveSin: p[.waveSin],
            waveCos: p[.waveCos],
            ball: (a(ball), p[.ball])
        )
    }

    // MARK: - 描く部品

    /// 塗る部品と、切り抜く部品(目・鼻・口と、座るときの足の境目の線)
    struct Shape {
        var fills: [CGPath]
        var cuts: [CGPath]
    }

    /// 座る形(丸の底に座る)の頭の中心と、見た目の半径。待機中に丸い穴から顔を出すとき、ここを軸に大きくする
    static let sitHead: (center: CGPoint, radius: CGFloat) = {
        let s = solve(sit, floor: .ring)
        return (s.head.center, s.head.radius * headScale)
    }()

    /// 頭の大きさ(形の値の半径に対して)。小さく描いてもねこと分かるよう、頭は大きく丸い
    private static let headScale: CGFloat = 1.33
    /// 顔が一番横を向いたときの向き(ラジアン、0 が正面)
    private static let faceTurn: CGFloat = 0.5
    /// 奥の目(斜め前を向くときの、進む方の端の目)の最小の幅(手前の目の最小の幅に対して)。奥の目は細いままにする
    private static let farEyeMinimum: CGFloat = 0.7

    /// 塗る部品と切り抜く部品。scale は 1 単位の大きさ(pt)。小さいときは、つぶれる鼻・口・線を描かない。
    /// eyeMinimum は目の最小の幅と高さ(pt)。比率のままだとメニューバーでは目が 1 画素ほどになり、
    /// 周りとにじんで見えないので、小さく描くときだけここで止める(大きく描くときの顔は変わらない)
    static func shape(_ s: Solved, scale: CGFloat, eyeMinimum: CGSize = .zero) -> Shape {
        Shape(fills: parts(s), cuts: faceCuts(s, scale: scale, eyeMinimum: eyeMinimum) + limbCuts(s, scale: scale))
    }

    /// 塗る部品。部品ごとに塗る(重なりで穴があかないように、1 つの形にまとめない)
    static func parts(_ s: Solved) -> [CGPath] {
        bodyParts(s) + tailParts(s)
    }

    /// しっぽ以外(足・胴・首・頭・耳、座るときの手足)
    static func bodyParts(_ s: Solved) -> [CGPath] {
        let core = coreParts(s)
        var parts = core + sitLimbs(s, bodyBottom: lowest(core))
        if s.ball.radius > 0.01 {
            let r = s.ball.radius
            parts.append(CGPath(ellipseIn: CGRect(x: s.ball.center.x - r, y: s.ball.center.y - r, width: r * 2, height: r * 2),
                                transform: nil))
        }
        return parts
    }

    private static func lowest(_ parts: [CGPath]) -> CGFloat {
        parts.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }.maxY
    }

    /// 座るときの手足を除いた体(足・胴・首・頭・耳)
    private static func coreParts(_ s: Solved) -> [CGPath] {
        var parts: [CGPath] = []
        // 足: 付け根を太くして体から自然に生やし、先へ細くする。足先は少し横長の丸
        for f in s.fronts {
            parts.append(blob([(s.shoulder, 1.2, 1.2), (f, 0.45, 0.45)]))
            parts.append(blob([(CGPoint(x: f.x + 0.15, y: f.y + 0.05), 0.62, 0.42)]))
        }
        for (knee, back) in zip(s.knees, s.backs) {
            parts.append(blob([(s.hipJoint, 1.75, 1.75), (knee, 0.62, 0.62)]))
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
        // 頭: 少し横長の丸。斜め前を向くほど、口もとを進む方へ出す
        let turn = 0.55 * s.face
        parts.append(blob([(hd, hr * 1.1, hr * 0.96), (CGPoint(x: hd.x + hr * 0.62 * turn, y: hd.y + hr * 0.3), hr * 0.5, hr * 0.42)]))
        for ear in ears(face: s.face) {
            parts.append(earPath(head: hd, radius: hr, ear: ear))
        }
        return parts
    }

    /// 耳の付け根の向き(ラジアン、0 が真上、+ が前)・大きさ・先の傾き
    private struct Ear {
        var angle: CGFloat
        var size: CGFloat
        var lean: CGFloat
    }

    /// 耳。正面では頭の上の左右に離して置き、斜め前を向くと前の耳を前へ、後ろの耳を上へずらす。
    /// 先はほぼまっすぐ斜め上(外へ開くと飛行機耳、付け根を寄せると中央に寄って見える)
    private static func ears(face: CGFloat) -> [Ear] {
        func mix(_ a: Ear, _ b: Ear) -> Ear {
            Ear(angle: a.angle + (b.angle - a.angle) * face, size: a.size + (b.size - a.size) * face,
                lean: a.lean + (b.lean - a.lean) * face)
        }
        return [
            mix(Ear(angle: 0.6, size: 1, lean: -0.02), Ear(angle: 0.76, size: 0.97, lean: -0.04)),
            mix(Ear(angle: -0.6, size: 1, lean: 0.02), Ear(angle: -0.34, size: 0.97, lean: 0)),
        ]
    }

    /// 耳: 三角を載せた形にしない。付け根は広く、外側の辺は頭の横から続いてふくらみ、
    /// 内側の辺は少しへこんで両耳の間で頭へ沈む。先は少し丸い
    private static func earPath(head c: CGPoint, radius r: CGFloat, ear: Ear) -> CGPath {
        let side: CGFloat = ear.angle >= 0 ? 1 : -1
        let axis = -CGFloat.pi / 2 + ear.angle
        func on(_ angle: CGFloat, _ length: CGFloat) -> CGPoint {
            CGPoint(x: c.x + length * cos(angle), y: c.y + length * sin(angle))
        }
        let inner = on(axis - side * 0.32, r * 0.9)
        let outer = on(axis + side * 0.5, r * 0.9)
        let tip = on(axis + ear.lean, r * 1.82 * ear.size)
        func toward(_ a: CGPoint, _ b: CGPoint, _ d: CGFloat) -> CGPoint {
            let dx = b.x - a.x, dy = b.y - a.y, l = max(hypot(dx, dy), 0.0001)
            return CGPoint(x: a.x + dx / l * d, y: a.y + dy / l * d)
        }
        // a→b の中点を、耳の外側へ amount だけ押し出す(負なら内側へへこませる)
        func bend(_ a: CGPoint, _ b: CGPoint, _ amount: CGFloat) -> CGPoint {
            let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let dx = b.x - a.x, dy = b.y - a.y, l = max(hypot(dx, dy), 0.0001)
            var n = CGPoint(x: -dy / l, y: dx / l)
            if n.x * (m.x - c.x) + n.y * (m.y - c.y) < 0 { n = CGPoint(x: -n.x, y: -n.y) }
            return CGPoint(x: m.x + n.x * amount, y: m.y + n.y * amount)
        }
        let length = hypot(tip.x - c.x, tip.y - c.y)
        let innerControl = bend(inner, tip, -length * 0.04)
        let outerControl = bend(outer, tip, length * 0.1)
        let round: CGFloat = 0.45
        let path = CGMutablePath()
        path.move(to: c)
        path.addLine(to: inner)
        path.addQuadCurve(to: toward(tip, innerControl, round), control: innerControl)
        path.addQuadCurve(to: toward(tip, outerControl, round), control: tip)
        path.addQuadCurve(to: outer, control: outerControl)
        path.closeSubpath()
        return path
    }

    /// 正面を向いて座る形の手足: 前足 2 本と、両側のももと後ろ足の先。顔が横を向くほど小さくし、
    /// 半分向いたところで消す(部品の数は変えない)。体は頭の真下にあるので、頭を軸に左右対称に置く
    private static func sitLimbs(_ s: Solved, bodyBottom bottom: CGFloat) -> [CGPath] {
        let v = min(max(1 - 2 * s.face, 0), 1)
        let ax = s.head.center.x
        // 足もと(頭の真下)を中心に v 倍する
        var t = CGAffineTransform(translationX: ax, y: bottom).scaledBy(x: v, y: v).translatedBy(x: -ax, y: -bottom)
        var parts: [CGPath] = []
        for side in [CGFloat(-1), 1] {
            // もも: 体の脇の高い所と一緒に包んで、体からなめらかにふくらませる
            let thigh = blob([
                (CGPoint(x: ax + side * 1.95, y: bottom - 1.45), 1.45, 1.45),
                (CGPoint(x: ax + side * 1.25, y: bottom - 3.7), 1.0, 1.0),
            ])
            parts.append(thigh.copy(using: &t) ?? thigh)
            // 後ろ足の先: 左右で同じ向き(少し外へ向ける)
            var foot = CGAffineTransform(translationX: ax + side * 2.36, y: bottom - 0.44).rotated(by: side * 0.12)
                .concatenating(t)
            parts.append(CGPath(ellipseIn: CGRect(x: -0.9, y: -0.46, width: 1.8, height: 0.92), transform: &foot))
            // 前足と足先
            let leg = CGRect(x: ax + side * 0.68 - 0.6, y: bottom - 3.9, width: 1.2, height: 3.6)
            parts.append(CGPath(roundedRect: leg, cornerWidth: 0.6, cornerHeight: 0.6, transform: &t))
            parts.append(CGPath(ellipseIn: CGRect(x: ax + side * 0.72 - 0.72, y: bottom - 0.8, width: 1.44, height: 0.96), transform: &t))
        }
        return parts
    }

    /// しっぽ: 付け根から、だんだん向きを変えながら伸びる。付け根が太く、先へ細くなり、先は丸い。
    /// 走るときは先へ行くほど大きく、走りに遅れて波打つ(しなり)。向き(tail0)は普通の数学の向き(度、y は下向き)
    static func tailParts(_ s: Solved) -> [CGPath] {
        let steps = 14
        var points = [s.tailStart]
        let step = s.head.radius * 2.4 / CGFloat(steps)
        for i in 0..<steps {
            let u = (CGFloat(i) + 0.5) / CGFloat(steps)
            let a = 2 * CGFloat.pi * 0.7 * u
            let wave = u * (s.waveCos * sin(a) - s.waveSin * cos(a))
            let theta = (s.tail0 + s.curl * u + wave) * .pi / 180
            let last = points[points.count - 1]
            points.append(CGPoint(x: last.x + step * cos(theta), y: last.y + step * sin(theta)))
        }
        return (0..<steps).map { i in
            let w0 = 0.95 - 0.4 * CGFloat(i) / CGFloat(steps)
            let w1 = 0.95 - 0.4 * CGFloat(i + 1) / CGFloat(steps)
            return blob([(points[i], w0, w0), (points[i + 1], w1, w1)])
        }
    }

    // MARK: - 切り抜く部品

    /// 目・鼻・ω の口。顔の向きに合わせて、球の上の点を回したように横へずらす。奥の目は細く端へ寄る。
    /// 1 単位が小さいとき(メニューバーの大きさ)は、つぶれる鼻と口を描かず、目だけにして、目は eyeMinimum より小さくしない
    private static func faceCuts(_ s: Solved, scale: CGFloat, eyeMinimum: CGSize) -> [CGPath] {
        let h = s.head.center
        let r = s.head.radius * headScale
        let yaw = faceTurn * s.face
        var cuts: [CGPath] = []
        for side in [CGFloat(-1), 1] {
            let a = yaw + side * 0.42
            let far = side * yaw > 0
            let rx = max(0.09 * r * cos(a), 0.045 * r, eyeMinimum.width * (far ? farEyeMinimum : 1) / 2 / scale)
            let ry = max(0.14 * r, eyeMinimum.height / 2 / scale)
            cuts.append(CGPath(ellipseIn: CGRect(x: h.x + sin(a) * 0.95 * r - rx, y: h.y + 0.06 * r - ry,
                                                 width: rx * 2, height: ry * 2), transform: nil))
        }
        guard r * scale >= 4.5 else { return cuts }
        let nx = h.x + sin(yaw) * 0.98 * r + 0.2 * yaw * r
        cuts.append(CGPath(ellipseIn: CGRect(x: nx - 0.07 * r, y: h.y + 0.25 * r, width: 0.14 * r, height: 0.1 * r), transform: nil))
        let w = 0.19 * r * (1 - 0.3 * yaw)
        let mouth = CGMutablePath()
        mouth.move(to: CGPoint(x: nx - w, y: h.y + 0.42 * r))
        mouth.addQuadCurve(to: CGPoint(x: nx, y: h.y + 0.38 * r), control: CGPoint(x: nx - w / 2, y: h.y + 0.52 * r))
        mouth.addQuadCurve(to: CGPoint(x: nx + w, y: h.y + 0.42 * r), control: CGPoint(x: nx + w / 2, y: h.y + 0.52 * r))
        cuts.append(mouth.copy(strokingWithWidth: 0.05 * r, lineCap: .round, lineJoin: .round, miterLimit: 1))
        return cuts
    }

    /// 座るときの足の境目の線(前足の間と、前足とももの間)。正面を向いて座っているときだけ、大きいときだけ描く
    private static func limbCuts(_ s: Solved, scale: CGFloat) -> [CGPath] {
        guard s.face < 0.01, scale >= 1.5 else { return [] }
        let ax = s.head.center.x
        let bottom = lowest(coreParts(s))
        var lines: [CGMutablePath] = []
        let middle = CGMutablePath()
        middle.move(to: CGPoint(x: ax, y: bottom - 2.8))
        middle.addLine(to: CGPoint(x: ax, y: bottom - 0.05))
        lines.append(middle)
        for side in [CGFloat(-1), 1] {
            // 足先の上から、ももを包んで上へ
            let thigh = CGMutablePath()
            thigh.move(to: CGPoint(x: ax + side * 1.42, y: bottom - 0.75))
            thigh.addQuadCurve(to: CGPoint(x: ax + side * 2.7, y: bottom - 2.6), control: CGPoint(x: ax + side * 1.45, y: bottom - 2.8))
            lines.append(thigh)
        }
        return lines.map { $0.copy(strokingWithWidth: 0.17, lineCap: .round, lineJoin: .round, miterLimit: 1) }
    }

    // MARK: - 部品の形

    /// 円・楕円(中心、横の半径、縦の半径)をまとめて包んだ形(ハリネズミの鼻先にも使う)
    static func blob(_ shapes: [(CGPoint, CGFloat, CGFloat)]) -> CGPath {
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
