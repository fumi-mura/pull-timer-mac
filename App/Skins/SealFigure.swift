import CoreGraphics
import Foundation

/// アザラシスキンのアザラシ。形の決め方とコツは `docs/mascot.md` の「アザラシ」。
///
/// 体の形と尾びれで何の動物かがわかるので、待機中の座る形は正面の全身(尾びれを右の脇から V の字にのぞかせる)、
/// 走る・つままれる・丸まる形は横向き(しずくの形の体と、床に沿って後ろへ伸びる二股の尾びれ)にする。
/// 輪郭は部品を継ぎ足さず、背骨に沿って丸を並べてまとめ、その輪郭をならして 1 本の曲線にする
/// (継ぎ足すと首の後ろやお腹に角や出っ張りが残るため)。見本は `build/mascot-proto/seal/`。
/// 形の値(`Pose`)のうち、アザラシが使うのは次の値だけ:
/// - `face`: 0 は正面、1 は横向き。間は振り向く(ペンギンと同じく、いちばん細い所 0.5 で入れ替える)
/// - `waveSin`・`waveCos`: 進み方。向きが 1 周の位置、長さが動きの大きさ(0 なら止まる)。
///   前半は前びれの先を床に着けたまま胸を持ち上げて体を引き、後半は胸を下ろして腹を持ち上げ(しゃくとり)、前びれを前へ戻す
/// - `hang`: ぶら下がり具合。横向きの体を回して、頭を上・尾を下にする(仮の形)
/// - `ball`: 丸まり具合。横向きの体を縮めて少し立てる(仮の形)
/// - `size`・`x`・`lift`: 大きさ、位置、床からの持ち上がり
///
/// 座標は単位(待機中の丸の内側の半径が 8.2)で、y は下向き。床なしのとき体の真ん中のあたりが原点。右が前。
/// 塗ったあとに切り抜く描き方なので、目・ひげ・線は切り抜く形にする。目はいつも最初の切り抜き(正面は最初の 2 つ)
enum SealFigure {
    typealias Pose = CatFigure.Pose
    typealias Floor = CatFigure.Floor
    typealias Shape = CatFigure.Shape

    // MARK: - 形の値

    static func pose(face: CGFloat, gait: CGFloat? = nil, hang: CGFloat = 0, ball: CGFloat = 0, size: CGFloat = 1,
                     lift: CGFloat = 0) -> Pose {
        var p = Pose(Array(repeating: 0, count: Pose.Key.allCases.count))
        p[.face] = face
        if let gait {
            p[.waveSin] = sin(2 * .pi * gait)
            p[.waveCos] = cos(2 * .pi * gait)
        }
        p[.hang] = hang
        p[.ball] = ball
        p[.size] = size
        p[.lift] = lift
        return p
    }

    /// 座る形: 正面を向いて座り、尾びれを右の脇から出す(待機中はこれを大きくして、顔と尾びれの先を丸に映す)
    static let sit = pose(face: 0)
    /// つままれた形(仮): 横向きの体を回して、頭を上にぶら下がる
    static let hold = pose(face: 1, hang: 1)
    /// 丸まった形(仮): 横向きの体を縮めて少し立てる。丸の底から少し浮かせる
    static let curl = pose(face: 1, ball: 1, lift: 0.4)
    /// 走る形: 進み方の 1 周を 8 つに分けたもの
    static let run: [Pose] = (0..<8).map { pose(face: 1, gait: CGFloat($0) / 8) }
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

    /// 待機中に丸から出すときの軸(頭の中心)と、頭の見た目の半径。座る形を丸の底に置いた座標
    static let sitHead: (center: CGPoint, radius: CGFloat) = {
        let s = sit[.size]
        let o = place(drawn(sit, scale: 3, eyeMinimum: .zero).fills, pose: sit, floor: .ring)
        let head = Front.head.applying(Front.origin)
        return (CGPoint(x: o.x + head.x * s, y: o.y + head.y * s), Front.headRadius * s)
    }()

    /// つままれた形の尾の先(一番下の点の少し下)。道はここで終わる
    static let holdFeet: CGPoint = {
        let points = parts(hold, floor: .none).flatMap { Draw.samples($0) }
        let low = points.max { $0.y < $1.y }!
        return CGPoint(x: low.x, y: low.y + 0.2)
    }()

    /// 走る形で、体の真ん中から床までの高さ(少しだけ道に沈める)
    static let runFeet: CGFloat = bounds(of: run).maxY - 0.1

    // MARK: - 描く

    /// 床に置いた塗る部品
    static func parts(_ pose: Pose, floor: Floor) -> [CGPath] {
        shape(pose, floor: floor, scale: 3, eyeMinimum: .zero).fills
    }

    /// 塗る部品と切り抜く部品。scale は 1 単位の大きさ(pt)。目は eyeMinimum(pt)で止める
    static func shape(_ pose: Pose, floor: Floor, scale: CGFloat, eyeMinimum: CGSize) -> Shape {
        let d = drawn(pose, scale: scale, eyeMinimum: eyeMinimum)
        let o = place(d.fills, pose: pose, floor: floor)
        var t = CGAffineTransform(translationX: o.x, y: o.y)
        return Shape(fills: d.fills.compactMap { $0.copy(using: &t) }, cuts: d.cuts.compactMap { $0.copy(using: &t) })
    }

    /// 振り向く途中で、いちばん細くなったときの横幅の割合
    private static let narrowest: CGFloat = 0.2
    /// 丸まったときの縮みと、回す角度(度。負で頭が上がる。正面から振り向くときに高さが跳ばないよう、横向きの体を立て気味にする)
    private static let curlShrink: CGFloat = 0.42
    private static let curlRoll: CGFloat = -20
    /// ぶら下がったときに回す角度(度。y は下向きなので負で頭が上へ回る)
    private static let hangTurn: CGFloat = -80

    /// 床なしの形(原点は体の真ん中のあたり)
    private static func drawn(_ pose: Pose, scale: CGFloat, eyeMinimum: CGSize) -> Shape {
        let size = max(pose[.size], 0.01)
        let face = min(max(pose[.face], 0), 1)
        let ball = min(max(pose[.ball], 0), 1)
        let hang = min(max(pose[.hang], 0), 1)
        let shrink = 1 - curlShrink * ball
        // 縮める分も含めた 1 単位の大きさで描き、目と線が最小の大きさより小さくならないようにする
        let k = scale * size * shrink
        var d: Shape
        if face < 0.5 {
            d = Front.shape(scale: k, eyeMinimum: eyeMinimum)
        } else {
            let amount = min(hypot(pose[.waveSin], pose[.waveCos]), 1)
            var phase = atan2(pose[.waveSin], pose[.waveCos]) / (2 * .pi)
            if phase < 0 { phase += 1 }
            d = Side.shape(phase: phase, amount: amount, scale: k, eyeMinimum: eyeMinimum)
        }
        let turn = (curlRoll * ball + hangTurn * hang) * .pi / 180
        let width = face < 0.5 ? 1 - (1 - narrowest) * face * 2 : narrowest + (1 - narrowest) * (face - 0.5) * 2
        var t = CGAffineTransform(rotationAngle: turn).scaledBy(x: shrink, y: shrink)
            .concatenating(CGAffineTransform(scaleX: size * width, y: size))
        return Shape(fills: d.fills.compactMap { $0.copy(using: &t) },
                     cuts: d.cuts.compactMap { $0.copy(using: &t) }.filter { !$0.boundingBoxOfPath.isEmpty })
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
            let oy = fills.flatMap { Draw.samples($0) }.map { p -> CGFloat in
                let px = x + p.x
                return sqrt(max(r * r - px * px, 0)) - p.y
            }.min()!
            // 曲線の点を間引いて調べているので、その分だけ内側へ寄せる
            return CGPoint(x: x, y: oy - pose[.lift] - 0.03)
        }
    }

    // MARK: - 横向き(走る・ぶら下がる・丸まる)

    /// 見本の座標(床が y = 0、体は上)。体の真ん中が原点に来るよう、描いたあとで動かす
    private enum Side {
        static let origin = CGAffineTransform(translationX: 1.9, y: 3)

        /// 背骨(しっぽ → 腰 → 腹 → 胸 → 首 → 頭)と半径。lift は前半の胸の持ち上がり、hump は後半の腹の持ち上がり
        static func spine(lift: CGFloat, hump: CGFloat) -> [(CGPoint, CGFloat)] {
            let squeeze = 1 - 0.14 * hump
            func at(_ x: CGFloat, _ y: CGFloat, chest: CGFloat = 0, belly: CGFloat = 0) -> CGPoint {
                CGPoint(x: x * squeeze, y: y - chest * lift - belly * hump)
            }
            let base: [(CGPoint, CGFloat)] = [
                (at(-6.2, -0.95, belly: 0.5), 0.5), (at(-4.4, -1.3, belly: 0.4), 1.2), (at(-1.6, -1.9, chest: 0.15, belly: 1.4), 1.85),
                (at(1.4, -2.0, chest: 0.7, belly: 0.2), 1.95), (at(3.0, -2.9, chest: 0.8, belly: 0.1), 1.75), (at(4.0, -3.9, chest: 0.75), 2.05),
            ]
            // 胸と肩が一番太く、尾へ向かってだんだん細くなる(しずくの形)。太くした所は中心を上げて床に沈ませない
            let fat: [CGFloat] = [0.85, 1.08, 1.2, 1.1, 1.04, 1]
            let raise: [CGFloat] = [0.1, 0.05, 0.2, 0.03, 0, 0]
            return base.enumerated().map { i, n in (CGPoint(x: n.0.x, y: n.0.y - raise[i]), n.1 * fat[i]) }
        }

        static func shape(phase p: CGFloat, amount: CGFloat, scale: CGFloat, eyeMinimum: CGSize) -> Shape {
            let small = scale < 2
            func minW(_ pt: CGFloat) -> CGFloat { pt / scale }
            // 前半だけ・後半だけ 0 → 1 → 0 になる山(端で速さが 0 なので、切り替わりでカクッとしない)
            let lift = (p < 0.5 ? pow(sin(2 * .pi * p), 2) : 0) * amount
            let hump = (p >= 0.5 ? pow(sin(2 * .pi * p), 2) : 0) * amount
            let sp = spine(lift: lift, hump: hump)
            let line = Draw.subdivide(sp, steps: 8)
            var sweep: CGPath = Draw.circle(line[0].c, line[0].r)
            // 腰から腹の間(一番後ろの模様の真上)だけ背中を持ち上げる。お尻からまっすぐな坂になると、へこんで見えるため
            for (k, q) in line.enumerated().dropFirst() {
                let u = CGFloat(k - 8) / 8, bump = k > 8 && k < 16 ? 0.16 * sin(.pi * u) : 0
                sweep = sweep.union(Draw.circle(CGPoint(x: q.c.x, y: q.c.y - bump), q.r + bump))
            }
            var body = Draw.smoothOutline(sweep, spacing: 0.1, passes: 14)
            let head = (p: sp[5].0, r: sp[5].1)
            let snout = CGPoint(x: head.p.x + head.r * 0.95, y: head.p.y + 0.45)
            body = body.union(Draw.ellipse(snout, 1.0, 0.8))
            // 尾びれ: 細くなった尾の先から、細長い葉の形のひれ 2 枚が床に沿って後ろへ伸びる
            let tail = sp[0].0
            let fin = forkFin(tail, deg: -180 + 5 * hump, small: small)
            body = Draw.smoothOutline(body.union(fin.intersection(Draw.circle(tail, 1.0))), spacing: 0.08, passes: 8).union(fin)
            // 前びれ: 前半は先を床に着けたまま前から後ろへ傾け(体を引く)、後半は浮かせて前へ戻す
            var shear: CGFloat = 0, raise: CGFloat = 0
            let front: CGFloat = 0.6, back: CGFloat = -0.9
            if p < 0.5 {
                shear = front + (back - front) * Easing.smooth(p / 0.5)
            } else {
                let t = (p - 0.5) / 0.5
                shear = back + (front - back) * Easing.smooth(t)
                raise = 0.7 * sin(.pi * t)
            }
            let (flipper, edge) = paddle(chest: sp[3], shear: shear * amount, lift: raise * amount, small: small)
            let trunk = body
            body = body.union(flipper)
            // 目: 最初の切り抜き。ひげが目にかからないよう、目の周りに体の色の縁を残す
            let rx = max(0.36, eyeMinimum.width / 2 / scale), ry = max(0.41, eyeMinimum.height / 2 / scale)
            let eyeAt = CGPoint(x: head.p.x + 0.75, y: head.p.y - 0.45)
            var cuts: [CGPath] = [Draw.ellipse(eyeAt, rx, ry)]
            let keep = Draw.ellipse(eyeAt, rx + max(0.25, minW(0.6)), ry + max(0.25, minW(0.6)))
            // ひげ 2 本: 鼻先から後ろへ(進む方と逆)
            let wl: CGFloat = 1.4, ww = max(0.2, minW(0.7))
            for (dy, ang) in [(-0.12, 181.0), (0.2, 171.0)] as [(CGFloat, CGFloat)] {
                let w = CGMutablePath(), a = ang * .pi / 180
                let o = CGPoint(x: snout.x - 0.1, y: snout.y + dy)
                w.move(to: o)
                w.addQuadCurve(to: CGPoint(x: o.x + wl * cos(a), y: o.y + wl * sin(a)),
                               control: CGPoint(x: o.x + wl * 0.5 * cos(a), y: o.y + wl * 0.5 * sin(a) - 0.12))
                cuts.append(Draw.stroke(w, ww).intersection(body).subtracting(keep))
            }
            // お腹の白い線: 胸の下から腰へ、ゆるく波打つ横の線(前びれの所は抜かない)
            let from = 10, to = 24
            let wave = CGMutablePath()
            for k in from...to {
                let q = line[k]
                let w = 0.16 * sin(CGFloat(k - from) / CGFloat(to - from) * .pi * 2.2)
                let pt = CGPoint(x: q.c.x - q.n.x * q.r * (0.5 + w), y: q.c.y - q.n.y * q.r * (0.5 + w))
                if k == from { wave.move(to: pt) } else { wave.addLine(to: pt) }
            }
            let lineWidth = max(0.16, minW(0.55))
            cuts.append(Draw.stroke(wave, lineWidth).intersection(trunk)
                .subtracting(Draw.stroke(flipper, max(0.5, minW(1.0))).union(flipper)))
            // 前びれの縁: 体の上に重なる所だけ白い線(一周は囲まない)
            cuts.append(Draw.stroke(edge, lineWidth).intersection(trunk))
            if !small {
                cuts.append(Draw.ellipse(CGPoint(x: snout.x + 0.5, y: snout.y - 0.18), 0.3, 0.25))
                let m = CGMutablePath()
                m.move(to: CGPoint(x: snout.x + 0.45, y: snout.y + 0.3))
                m.addQuadCurve(to: CGPoint(x: snout.x - 0.05, y: snout.y + 0.5), control: CGPoint(x: snout.x + 0.25, y: snout.y + 0.8))
                cuts.append(Draw.stroke(m, 0.14))
                for (i, t, up, r) in [(1, 0.2, 0.7, 0.16), (1, 0.75, 1.0, 0.2), (2, 0.15, 1.3, 0.26), (2, 0.55, 0.75, 0.2),
                                      (2, 0.9, 1.5, 0.24), (3, 0.35, 1.1, 0.22)] as [(Int, CGFloat, CGFloat, CGFloat)] {
                    let a = sp[i].0, b = sp[i + 1].0
                    let c = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t - up)
                    cuts.append(Draw.ellipse(c, r * 1.3, r, rotation: 0.3))
                }
            }
            var t = origin
            return Shape(fills: [body].compactMap { $0.copy(using: &t) }, cuts: cuts.compactMap { $0.copy(using: &t) })
        }

        /// 横向きの尾びれ: 細長い葉の形のひれ 2 枚が、床に沿ってほぼ水平に後ろへ伸びる。
        /// 下の 1 枚は先を床へ少し下げ、上の 1 枚は少しだけ上を向く。小さいときは切れ込みが潰れないよう少し広く開く
        static func forkFin(_ base: CGPoint, deg td: CGFloat, small: Bool) -> CGPath {
            let len: CGFloat = small ? 3.1 : 3.0, w: CGFloat = small ? 1.45 : 1.5
            let half: [(CGFloat, CGFloat)] = [(0, 0.16), (0.25, 0.3), (0.5, 0.34), (0.72, 0.28), (0.9, 0.16)]
            var fin: CGPath = Draw.circle(base, 0.3)
            for deg in (small ? [td - 14, td + 20] : [td - 11, td + 15]) {
                let d = CGPoint(x: cos(deg * .pi / 180), y: sin(deg * .pi / 180)), sd = CGPoint(x: -d.y, y: d.x)
                func q(_ t: CGFloat, _ side: CGFloat) -> CGPoint {
                    CGPoint(x: base.x + d.x * len * t + sd.x * side * w, y: base.y + d.y * len * t + sd.y * side * w)
                }
                fin = fin.union(Draw.smoothClosed(half.map { q($0.0, $0.1) } + [q(1, 0)] + half.reversed().map { q($0.0, -$0.1) }))
            }
            return fin
        }

        /// 前びれ(手前の 1 本): 胴体の下の方から生えて先を床に着く、付け根が少し細く下で広がって、先が床で後ろへ丸く伸びる形。
        /// shear で先を前後へ傾け、lift で先を床から浮かせる。縁の線は前の縁 → 先 → 後ろの縁(付け根は開ける)
        static func paddle(chest: (CGPoint, CGFloat), shear: CGFloat, lift: CGFloat, small: Bool) -> (CGPath, CGPath) {
            let (c, r) = chest
            let top = CGPoint(x: c.x + r * 0.2, y: c.y + 0.1)
            let height = max(0.5, -top.y - 0.02 - lift)
            let wide: CGFloat = small ? 1.3 : 1.15
            let outline: [(CGFloat, CGFloat)] = [(0.5, 0), (0.7, 0.8), (0.8, 1.6), (0.6, 2.25), (-0.1, 2.5), (-0.9, 2.48),
                                                 (-1.45, 2.3), (-1.4, 1.95), (-0.85, 1.55), (-0.6, 0.8), (-0.5, 0)]
            let pts = outline.map { q -> CGPoint in
                let y = q.1 / 2.5 * height
                return CGPoint(x: top.x + q.0 * wide + shear * y / height, y: top.y + y)
            }
            return (Draw.smoothClosed(pts), Draw.smoothOpen(pts))
        }
    }

    // MARK: - 正面(座る)

    /// 正面を向いて座り、腰から先を体の後ろへ回して、尾びれを右の脇から斜め上へ出す。
    /// 前びれは左右とも床に平たく寝かせて体の外へ出し、輪郭だけで見せる(線を引くと靴や手に見える)
    private enum Front {
        static let origin = CGAffineTransform(translationX: -1, y: 4.3)
        static let head = CGPoint(x: 0, y: -6.3)
        static let headRadius: CGFloat = 2.5

        static func shape(scale: CGFloat, eyeMinimum: CGSize) -> Shape {
            let small = scale < 2
            func minW(_ pt: CGFloat) -> CGFloat { pt / scale }
            let line = Draw.subdivide([(CGPoint(x: 0, y: -4.4), 2.25), (CGPoint(x: 0, y: -2.6), 2.65)], steps: 8)
            var sweep: CGPath = Draw.ellipse(head, 2.5, 2.2)
            for q in line { sweep = sweep.union(Draw.circle(q.c, q.r)) }
            // しっぽ: 右の脇から外へ斜め上に。尾の先の太さは尾びれの茎とそろえる(細いと境の下側がこぶになる)
            let tailSpine: [(CGPoint, CGFloat)] = [(CGPoint(x: 1.8, y: -2.3), 1.15), (CGPoint(x: 2.45, y: -2.85), 0.98),
                                                   (CGPoint(x: 2.9, y: -3.3), 0.88)]
            for q in Draw.subdivide(tailSpine, steps: 8) { sweep = sweep.union(Draw.circle(q.c, q.r)) }
            var body = Draw.smoothOutline(sweep, spacing: 0.1, passes: 10)
            let tip = tailSpine[2].0
            let (fin, finLines) = fluke(tip, mid: -42, small: small)
            body = Draw.smoothOutline(body.union(fin.intersection(Draw.circle(tip, 1.1))), spacing: 0.08, passes: 5).union(fin)
            let flat: [(CGFloat, CGFloat)] = [(-1.4, -1.3), (-2.6, -1.0), (-3.7, -0.5), (-4.25, -0.12), (-3.95, 0), (-2.5, 0), (-1.2, 0)]
            for k in [-1, 1] as [CGFloat] {
                body = body.union(Draw.smoothClosed(flat.map { CGPoint(x: -k * $0.0, y: $0.1) }))
            }
            // 目: 最初の 2 つの切り抜き。黒目がちで大きく、少し離す
            let rx = max(0.41, eyeMinimum.width / 2 / scale), ry = max(0.47, eyeMinimum.height / 2 / scale)
            let ex: CGFloat = small ? 1.05 : 0.95
            var cuts: [CGPath] = [-1, 1].map { (k: CGFloat) in Draw.ellipse(CGPoint(x: head.x + k * ex, y: head.y - 0.25), rx, ry) }
            // 左右にひげ。メニューバーの大きさでは 1 本ずつ短く(2 本だと顔を横切る帯に、長いと頭が上下に切れて見える)
            let muzzle = CGPoint(x: head.x, y: head.y + 0.75)
            let ww = max(0.18, minW(0.65)), wl: CGFloat = small ? 0.8 : 1.3
            for k in [-1, 1] as [CGFloat] {
                for (dy, ang) in (small ? [(0.15, 2.0)] : [(-0.05, -6.0), (0.3, 8.0)]) as [(CGFloat, CGFloat)] {
                    let w = CGMutablePath(), a = ang * .pi / 180
                    let o = CGPoint(x: muzzle.x + k * 0.75, y: muzzle.y + dy)
                    w.move(to: o)
                    w.addLine(to: CGPoint(x: o.x + k * wl * cos(a), y: o.y + wl * sin(a)))
                    cuts.append(Draw.stroke(w, ww).intersection(body))
                }
            }
            cuts += finLines
            if !small {
                cuts.append(Draw.ellipse(CGPoint(x: muzzle.x, y: muzzle.y - 0.2), 0.38, 0.27))
                for k in [-1, 1] as [CGFloat] {
                    let m = CGMutablePath()
                    m.move(to: CGPoint(x: muzzle.x, y: muzzle.y + 0.15))
                    m.addQuadCurve(to: CGPoint(x: muzzle.x + k * 0.55, y: muzzle.y + 0.3), control: CGPoint(x: muzzle.x + k * 0.2, y: muzzle.y + 0.65))
                    cuts.append(Draw.stroke(m, 0.14))
                }
            }
            var t = origin
            return Shape(fills: [body].compactMap { $0.copy(using: &t) }, cuts: cuts.compactMap { $0.copy(using: &t) })
        }

        /// 正面の尾びれ: 太い茎から 2 枚へなめらかに広がる。1 枚は先の近くが一番広く、外側の角がとがる。
        /// 間は細く深い V。筋は大きいときだけ
        static func fluke(_ base: CGPoint, mid: CGFloat, small: Bool) -> (CGPath, [CGPath]) {
            let open: CGFloat = small ? 72 : 62, len: CGFloat = small ? 2.6 : 2.5, w: CGFloat = small ? 1.85 : 2.1, stalk: CGFloat = 0.95
            func dir(_ deg: CGFloat) -> CGPoint { CGPoint(x: cos(deg * .pi / 180), y: sin(deg * .pi / 180)) }
            let dm = dir(mid)
            let end = CGPoint(x: base.x + dm.x * stalk, y: base.y + dm.y * stalk)
            var fin: CGPath = Draw.hull([(base, 0.88), (end, 0.7)])
            var lines: [CGPath] = []
            // (長さの割合, 外側へのずれ。負なら内側)。外側の縁 → とがった角 → 広い先の端 → まっすぐに近い内側の縁
            let shape: [(CGFloat, CGFloat)] = [(0, 0.2), (0.3, 0.36), (0.6, 0.46), (0.82, 0.51), (0.95, 0.5), (1.02, 0.44),
                                               (1.02, 0.28), (0.97, 0.1), (0.88, -0.05), (0.65, -0.14), (0.35, -0.15), (0, -0.12)]
            for (sgn, k) in [(-1, 1.12), (1, 0.88)] as [(CGFloat, CGFloat)] {
                let d = dir(mid + sgn * open / 2), sd = CGPoint(x: -d.y * sgn, y: d.x * sgn), l = len * k
                func q(_ t: CGFloat, _ side: CGFloat) -> CGPoint {
                    CGPoint(x: end.x + d.x * l * t + sd.x * side * w, y: end.y + d.y * l * t + sd.y * side * w)
                }
                fin = fin.union(Draw.smoothClosed(shape.map { q($0.0, $0.1 - (small ? max(0, -$0.1) * 0.3 : 0)) }))
                if !small {
                    for off in [0.16, 0.32] as [CGFloat] {
                        let line = CGMutablePath()
                        line.move(to: q(0.92, off + 0.04))
                        line.addLine(to: q(0.55, off * 0.55))
                        lines.append(Draw.stroke(line, 0.1))
                    }
                }
            }
            return (Draw.smoothOutline(fin, spacing: 0.05, passes: 2), lines)
        }
    }

    // MARK: - 形の道具

    private enum Draw {
        static func circle(_ c: CGPoint, _ r: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil)
        }

        /// 楕円(rotation はラジアン)。曲線のまま持つ(多角形だと、体ごと回したときに外枠が縮み、目が最小の大きさを割る)
        static func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, rotation: CGFloat = 0) -> CGPath {
            var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: rotation)
            return CGPath(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2), transform: &t)
        }

        static func ellipsePoints(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, rotation: CGFloat = 0) -> [CGPoint] {
            (0..<36).map { i in
                let t = CGFloat(i) * 2 * .pi / 36
                let x = rx * cos(t), y = ry * sin(t)
                return CGPoint(x: c.x + x * cos(rotation) - y * sin(rotation), y: c.y + x * sin(rotation) + y * cos(rotation))
            }
        }

        /// 丸をいくつか包んだ形(凸包)
        static func hull(_ circles: [(CGPoint, CGFloat)]) -> CGPath {
            polygon(convexHull(circles.flatMap { ellipsePoints($0.0, $0.1, $0.1) }))
        }

        static func polygon(_ pts: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: pts)
            path.closeSubpath()
            return path
        }

        static func convexHull(_ pts: [CGPoint]) -> [CGPoint] {
            let p = pts.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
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

        static func stroke(_ p: CGPath, _ w: CGFloat) -> CGPath {
            p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 1)
        }

        /// 点を通るなめらかな閉じた曲線
        static func smoothClosed(_ pts: [CGPoint]) -> CGPath {
            let path = CGMutablePath(), n = pts.count
            path.move(to: pts[0])
            for i in 0..<n {
                let p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n]
                path.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                              control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
            }
            path.closeSubpath()
            return path
        }

        /// 点を通るなめらかな開いた曲線
        static func smoothOpen(_ pts: [CGPoint]) -> CGPath {
            let path = CGMutablePath(), n = pts.count
            path.move(to: pts[0])
            for i in 0..<(n - 1) {
                let p0 = pts[max(i - 1, 0)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[min(i + 2, n - 1)]
                path.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                              control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
            }
            return path
        }

        /// 背骨をなめらかに細かく分ける(中心は曲線でつなぎ、半径はなめらかに移す)。n は上を向いた法線
        static func subdivide(_ sp: [(CGPoint, CGFloat)], steps: Int) -> [(c: CGPoint, r: CGFloat, n: CGPoint)] {
            func cr(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
                func f(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                    0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t * t * t)
                }
                return CGPoint(x: f(p0.x, p1.x, p2.x, p3.x), y: f(p0.y, p1.y, p2.y, p3.y))
            }
            var out: [(CGPoint, CGFloat)] = []
            for i in 0..<(sp.count - 1) {
                let p0 = sp[max(i - 1, 0)].0, p1 = sp[i].0, p2 = sp[i + 1].0, p3 = sp[min(i + 2, sp.count - 1)].0
                for k in 0..<steps {
                    let t = CGFloat(k) / CGFloat(steps)
                    out.append((cr(p0, p1, p2, p3, t), sp[i].1 + (sp[i + 1].1 - sp[i].1) * Easing.smooth(t)))
                }
            }
            out.append(sp[sp.count - 1])
            return out.enumerated().map { i, q in
                let a = out[max(i - 3, 0)].0, b = out[min(i + 3, out.count - 1)].0
                let len = max(hypot(b.x - a.x, b.y - a.y), 0.0001)
                var n = CGPoint(x: (b.y - a.y) / len, y: -(b.x - a.x) / len)
                if n.y > 0 { n = CGPoint(x: -n.x, y: -n.y) }
                return (q.0, q.1, n)
            }
        }

        /// 形の外側の輪郭を等間隔の点にし、[0.25, 0.5, 0.25] で passes 回ならした多角形にする
        static func smoothOutline(_ path: CGPath, spacing: CGFloat, passes: Int) -> CGPath {
            var loops: [[CGPoint]] = [], current: [CGPoint] = []
            var last = CGPoint.zero
            path.applyWithBlock { e in
                let el = e.pointee
                switch el.type {
                case .moveToPoint:
                    if current.count > 2 { loops.append(current) }
                    current = [el.points[0]]
                    last = el.points[0]
                default:
                    for p in samples(of: el, from: last) { current.append(p) }
                    if el.type != .closeSubpath { last = current.last ?? last }
                }
            }
            if current.count > 2 { loops.append(current) }
            func area(_ q: [CGPoint]) -> CGFloat {
                abs(zip(q, q.dropFirst() + [q[0]]).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
            }
            guard let outer = loops.max(by: { area($0) < area($1) }) else { return path }
            var pts: [CGPoint] = [], carry: CGFloat = 0
            let ring = outer + [outer[0]]
            for (a, b) in zip(ring, ring.dropFirst()) {
                let len = hypot(b.x - a.x, b.y - a.y)
                var t = carry
                while t < len {
                    pts.append(CGPoint(x: a.x + (b.x - a.x) * t / len, y: a.y + (b.y - a.y) * t / len))
                    t += spacing
                }
                carry = t - len
            }
            let n = pts.count
            for _ in 0..<passes {
                pts = (0..<n).map { i in
                    let p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n]
                    return CGPoint(x: p0.x * 0.25 + p1.x * 0.5 + p2.x * 0.25, y: p0.y * 0.25 + p1.y * 0.5 + p2.y * 0.25)
                }
            }
            return polygon(pts)
        }

        /// 輪郭の上の点(曲線は 8 つに分けて取る)
        static func samples(_ path: CGPath) -> [CGPoint] {
            var result: [CGPoint] = []
            var last = CGPoint.zero
            path.applyWithBlock { e in
                let el = e.pointee
                if el.type == .moveToPoint { last = el.points[0]; result.append(last); return }
                let pts = samples(of: el, from: last)
                result += pts
                if let p = pts.last { last = p }
            }
            return result
        }

        private static func samples(of el: CGPathElement, from last: CGPoint) -> [CGPoint] {
            switch el.type {
            case .addLineToPoint:
                return [el.points[0]]
            case .addQuadCurveToPoint:
                let c = el.points[0], p = el.points[1]
                return (1...8).map { i in
                    let t = CGFloat(i) / 8, u = 1 - t
                    return CGPoint(x: u * u * last.x + 2 * u * t * c.x + t * t * p.x, y: u * u * last.y + 2 * u * t * c.y + t * t * p.y)
                }
            case .addCurveToPoint:
                let c1 = el.points[0], c2 = el.points[1], p = el.points[2]
                return (1...8).map { i in
                    let t = CGFloat(i) / 8, u = 1 - t
                    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                    return CGPoint(x: a * last.x + b * c1.x + c * c2.x + d * p.x, y: a * last.y + b * c1.y + c * c2.y + d * p.y)
                }
            default:
                return []
            }
        }
    }
}
