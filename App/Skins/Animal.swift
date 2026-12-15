import CoreGraphics
import Foundation

/// 動物スキンの動物。メニューバー・引っ張る形・終わる動きは、ここにある形と寸法だけを使って描く。
///
/// 今の骨組みは `CatFigure`(胸・腰・頭・足・しっぽの値で形を表す)の 1 つで、ポーズと部品の形を動物ごとに持つ。
/// 2 匹目を足すときは、ここに動物を足して `Skin.animal` で返し、`Tuning.skins` に大きさの初期値を足す。
struct Animal {
    typealias Pose = CatFigure.Pose
    typealias Floor = CatFigure.Floor
    /// 塗る部品と、切り抜く部品(目・鼻・口・体の中の線)
    typealias Shape = CatFigure.Shape

    /// 大きさの調整値(`Tuning.skins`)を引く鍵
    let skin: Skin
    /// 座る形(待機中・終わったとき)、つままれた形、走る形(1 周分)
    let sit: Pose
    let hold: Pose
    let run: [Pose]
    /// 走る形のうち、かがんだ形の番号。走り出すときはここから数える
    let crouchIndex: CGFloat
    /// つまむ所(首の後ろ、単位)
    let scruff: CGPoint
    /// 待機中に座る丸の内側の半径(単位)。描く側はこれを丸の内側に合わせて拡大する
    let ringInner: CGFloat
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
    private let shapeOf: (Pose, Floor, CGFloat) -> Shape

    /// phase(0, 1, 2, … と進む)の所の走りの形。整数の間は補間する
    func runPose(phase: CGFloat) -> Pose { runPoseAt(phase) }
    /// 形が、しっぽを除いて収まる範囲(単位、床なし)
    func bounds(of poses: [Pose]) -> CGRect { boundsOf(poses) }
    /// 形を床に置いた部品(単位、y は下向き)
    func parts(_ pose: Pose, floor: Floor = .ring) -> [CGPath] { partsOf(pose, floor) }
    /// 形を床に置いて描く部品。scale は 1 単位の大きさ(pt)で、小さいときは顔の細かい所を省く。
    /// 塗ったあと、切り抜く部品の所を透明にする(後ろの色が透けて、目や線に見える)
    func shape(_ pose: Pose, floor: Floor = .ring, scale: CGFloat) -> Shape { shapeOf(pose, floor, scale) }
    /// 調整パネルで変える大きさと位置
    var tuning: SkinTuning { Tuning.shared.skin(skin) }

    static let cat = Animal(
        skin: .cat,
        sit: CatFigure.sit,
        hold: CatFigure.hold,
        run: CatFigure.run,
        crouchIndex: CatFigure.crouchIndex,
        scruff: CatFigure.scruff,
        ringInner: CatFigure.ringInner,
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
        shapeOf: { CatFigure.shape(CatFigure.solve($0, floor: $1), scale: $2) }
    )
}

extension Skin {
    /// このスキンの動物(水のスキンなら nil)
    var animal: Animal? {
        switch self {
        case .none: return nil
        case .cat: return .cat
        }
    }
}
