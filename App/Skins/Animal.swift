import CoreGraphics
import Foundation

/// 動物スキンの動物。メニューバー・引っ張る形・終わる動きは、ここにある形と寸法だけを使って描く。
///
/// 形の値(`Pose`)を補間して場面の間を動かし、描くときは動物ごとの描き方に渡す。ねこ(`CatFigure`)は部品の値から形を作り、
/// ハリネズミ(`HedgehogFigure`)は手で決めた輪郭を、同じ値の一部(足の運び・ぶら下がり・丸まり・大きさ)から組み立てる。
/// ペンギン(`PenguinFigure`)も手で決めた輪郭で、座る形だけが正面、ほかは横向き(間は顔の向きの値で振り向く)。
/// アザラシ(`SealFigure`)も座る形だけが正面で、輪郭は背骨に沿って並べた丸をまとめてならして作る。
/// 動物を足すときは、ここに動物を足して `Skin.animal` で返し、`Tuning.skins` に大きさの初期値を足す。
struct Animal {
    typealias Pose = CatFigure.Pose
    typealias Floor = CatFigure.Floor
    /// 塗る部品と、切り抜く部品(目・鼻・口・体の中の線)
    typealias Shape = CatFigure.Shape

    /// 大きさの調整値(`Tuning.skins`)を引く鍵
    let skin: Skin
    /// 座る形(待機中・終わったとき)、つままれた形、丸まった形(タイマーが始まるとき丸に入る)、走る形(1 周分)
    let sit: Pose
    let hold: Pose
    let curl: Pose
    let run: [Pose]
    /// 走る形のうち、かがんだ形の番号。走り出すときはここから数える
    let crouchIndex: CGFloat
    /// つままれた形が、しっぽを除いて収まる範囲(単位、床なし)。運ぶときは、矢印の側の端をここから決める
    let holdBounds: CGRect
    /// 待機中に座る丸の内側の半径(単位)。描く側はこれを丸の内側に合わせて拡大する
    let ringInner: CGFloat
    /// 座る形(丸の底に座る)の頭の中心と見た目の半径(単位)。待機中は、ここを軸に頭を大きくして穴から顔を出す
    let sitHead: (center: CGPoint, radius: CGFloat)
    /// つままれた形の後ろ足の先(単位)。道はここで終わる
    let holdFeet: CGPoint
    /// 走る形で、体の真ん中から足の先までの高さ(単位)。道を駆け上がるとき、足が道に乗るよう体を上げる
    let runFeet: CGFloat
    /// 走る形が 1 つ進む間に進む道のり(単位)。足の速さを進む速さに合わせる
    let stride: CGFloat
    /// 走る形が、しっぽを除いて収まる範囲(単位、床なし)。メニューバーではこれを動物の場所に合わせて大きさを決める
    let runBodyBounds: CGRect
    private let runPoseAt: (CGFloat) -> Pose
    private let boundsOf: ([Pose]) -> CGRect
    private let partsOf: (Pose, Floor) -> [CGPath]
    private let shapeOf: (Pose, Floor, CGFloat, CGSize) -> Shape

    /// phase(0, 1, 2, … と進む)の所の走りの形。整数の間は補間する
    func runPose(phase: CGFloat) -> Pose { runPoseAt(phase) }
    /// 形が、しっぽを除いて収まる範囲(単位、床なし)
    func bounds(of poses: [Pose]) -> CGRect { boundsOf(poses) }
    /// 形を床に置いた部品(単位、y は下向き)
    func parts(_ pose: Pose, floor: Floor = .ring) -> [CGPath] { partsOf(pose, floor) }
    /// 形を床に置いて描く部品。scale は 1 単位の大きさ(pt)で、小さいときは顔の細かい所を省き、
    /// 目は調整パネルの最小の大きさより小さくしない(座るときと走るときの間は、顔の向きに合わせて移す。
    /// 丸まった玉は頭が小さいので座る目にし、丸まり具合に合わせて移す)。
    /// 塗ったあと、切り抜く部品の所を透明にする(後ろの色が透けて、目や線に見える)
    func shape(_ pose: Pose, floor: Floor = .ring, scale: CGFloat) -> Shape {
        let tuning = tuning
        let curled = curl[.ball] > 0 ? min(max(pose[.ball] / curl[.ball], 0), 1) : 0
        let t = min(max(pose[.face], 0), 1) * (1 - curled)
        let eye = CGSize(width: tuning.sitEyeWidth + (tuning.runEyeWidth - tuning.sitEyeWidth) * t,
                         height: tuning.sitEyeHeight + (tuning.runEyeHeight - tuning.sitEyeHeight) * t)
        return shapeOf(pose, floor, scale, eye)
    }
    /// 調整パネルで変える大きさと位置
    var tuning: SkinTuning { Tuning.shared.skin(skin) }

    /// 座る形。丸い穴から顔を出す度合い(face)に合わせて、しっぽの付け根の向きを調整パネルの角度だけ上げる
    /// (体は丸の底で切れるので、しっぽの先が丸の内側に少し見えるように)
    func sit(face: CGFloat) -> Pose {
        guard face > 0 else { return sit }
        var pose = sit
        pose[.tail0] += tuning.faceTail * face
        return pose
    }

    static let cat = Animal(
        skin: .cat,
        sit: CatFigure.sit,
        hold: CatFigure.hold,
        curl: CatFigure.curl,
        run: CatFigure.run,
        crouchIndex: CatFigure.crouchIndex,
        holdBounds: CatFigure.bounds(of: [CatFigure.hold]),
        ringInner: CatFigure.ringInner,
        sitHead: CatFigure.sitHead,
        // つままれた形の後ろ足の先(道が足の下で終わるよう、少し右下)
        holdFeet: {
            let backs = CatFigure.solve(CatFigure.hold, floor: .none).backs
            return CGPoint(x: backs.map(\.x).reduce(0, +) / CGFloat(backs.count) + 0.6, y: backs.map(\.y).max()! + 1.3)
        }(),
        // 走る形で一番低い足先(少しだけ道に沈める)
        runFeet: CatFigure.run.map { pose in
            let s = CatFigure.solve(pose, floor: .none)
            return (s.fronts + s.backs).map { $0.y + CatFigure.paw }.max()!
        }.max()! - 0.1,
        stride: 4,
        runBodyBounds: CatFigure.runBodyBounds,
        runPoseAt: CatFigure.runPose(phase:),
        boundsOf: CatFigure.bounds(of:),
        partsOf: { CatFigure.parts(CatFigure.solve($0, floor: $1)) },
        shapeOf: { CatFigure.shape(CatFigure.solve($0, floor: $1), scale: $2, eyeMinimum: $3) }
    )

    static let hedgehog = Animal(
        skin: .hedgehog,
        sit: HedgehogFigure.sit,
        hold: HedgehogFigure.hold,
        curl: HedgehogFigure.curl,
        run: HedgehogFigure.run,
        crouchIndex: HedgehogFigure.crouchIndex,
        holdBounds: HedgehogFigure.bounds(of: [HedgehogFigure.hold]),
        ringInner: CatFigure.ringInner,
        sitHead: HedgehogFigure.sitHead,
        holdFeet: HedgehogFigure.holdFeet,
        runFeet: HedgehogFigure.runFeet,
        // 足の振れ幅は小さいが、そのまま進む道のりにすると道を駆け上がる間に足が回りすぎるので、大きめにする
        stride: 1.6,
        runBodyBounds: HedgehogFigure.runBodyBounds,
        runPoseAt: HedgehogFigure.runPose(phase:),
        boundsOf: HedgehogFigure.bounds(of:),
        partsOf: { HedgehogFigure.parts($0, floor: $1) },
        shapeOf: { HedgehogFigure.shape($0, floor: $1, scale: $2, eyeMinimum: $3) }
    )

    static let penguin = Animal(
        skin: .penguin,
        sit: PenguinFigure.sit,
        hold: PenguinFigure.hold,
        curl: PenguinFigure.curl,
        run: PenguinFigure.run,
        crouchIndex: PenguinFigure.crouchIndex,
        holdBounds: PenguinFigure.bounds(of: [PenguinFigure.hold]),
        ringInner: CatFigure.ringInner,
        sitHead: PenguinFigure.sitHead,
        holdFeet: PenguinFigure.holdFeet,
        runFeet: PenguinFigure.runFeet,
        // 足の振れ幅(前後 1.3)は短い歩幅なので、道を駆け上がる間に足が回りすぎないよう少し大きめにする
        stride: 1.6,
        runBodyBounds: PenguinFigure.runBodyBounds,
        runPoseAt: PenguinFigure.runPose(phase:),
        boundsOf: PenguinFigure.bounds(of:),
        partsOf: { PenguinFigure.parts($0, floor: $1) },
        shapeOf: { PenguinFigure.shape($0, floor: $1, scale: $2, eyeMinimum: $3) }
    )

    static let seal = Animal(
        skin: .seal,
        sit: SealFigure.sit,
        hold: SealFigure.hold,
        curl: SealFigure.curl,
        run: SealFigure.run,
        crouchIndex: SealFigure.crouchIndex,
        holdBounds: SealFigure.bounds(of: [SealFigure.hold]),
        ringInner: CatFigure.ringInner,
        sitHead: SealFigure.sitHead,
        holdFeet: SealFigure.holdFeet,
        runFeet: SealFigure.runFeet,
        // 走る形は 1 周 8 コマなので、1 周で進む道のりがペンギン(6 コマ × 1.6)と同じになるようにする
        stride: 1.2,
        runBodyBounds: SealFigure.runBodyBounds,
        runPoseAt: SealFigure.runPose(phase:),
        boundsOf: SealFigure.bounds(of:),
        partsOf: { SealFigure.parts($0, floor: $1) },
        shapeOf: { SealFigure.shape($0, floor: $1, scale: $2, eyeMinimum: $3) }
    )
}

extension Skin {
    /// このスキンの動物(水のスキンなら nil)
    var animal: Animal? {
        switch self {
        case .none: return nil
        case .cat: return .cat
        case .hedgehog: return .hedgehog
        case .penguin: return .penguin
        case .seal: return .seal
        }
    }
}
