import XCTest
@testable import PullTimerMac

final class AnimalTests: XCTestCase {
    private let animal = Animal.cat

    func testSkinAnimal() {
        XCTAssertNil(Skin.none.animal)
        XCTAssertEqual(Skin.cat.animal?.skin, .cat)
        XCTAssertEqual(Skin.animals, [.cat, .hedgehog, .penguin])
    }

    /// 形はどれも同じ部品の数で、走りは 1 周で元に戻る
    func testPoses() {
        XCTAssertFalse(animal.run.isEmpty)
        XCTAssertFalse(animal.parts(animal.sit).isEmpty)
        XCTAssertEqual(animal.parts(animal.hold, floor: .none).count, animal.parts(animal.sit).count)
        XCTAssertEqual(animal.runPose(phase: 0), animal.runPose(phase: CGFloat(animal.run.count)))
        XCTAssertFalse(animal.runBodyBounds.isEmpty)
    }

    /// 動物スキンのカプセルは、動物の場所の分だけ水のカプセルより広く、文字が長いほど広い
    func testCapsuleWidth() {
        let style = StatusIcon.Style(diameter: 18, fontSize: 10, dark: true, whiteRim: false)
        let short = StatusIcon.Running(text: "5", level: 1, layers: 1)
        let long = StatusIcon.Running(text: "25:00", level: 1, layers: 1)
        let zone = StatusIcon.animalZone(animal, style: style)
        XCTAssertGreaterThan(zone, 0)
        XCTAssertGreaterThan(StatusIcon.animalSize(animal, for: long, style: style).width,
                             StatusIcon.animalSize(animal, for: short, style: style).width)
        XCTAssertGreaterThanOrEqual(StatusIcon.animalSize(animal, for: long, style: style).width,
                                    StatusIcon.size(for: long, style: style).width)
    }
}

/// メニューバーで走る動き
final class AnimalRunnerTests: XCTestCase {
    private let animal = Animal.cat
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    /// 走り始めは座った形から。かがんだあと、時間とともに形が進む
    func testStartsFromSitting() {
        let runner = AnimalRunner()
        XCTAssertEqual(runner.pose(animal, at: start, speed: 10, reduceMotion: false), animal.sit)
        let crouched = runner.pose(animal, at: start.addingTimeInterval(AnimalRunner.crouch), speed: 10, reduceMotion: false)
        XCTAssertNotEqual(crouched, animal.sit)
        var last = crouched
        var changed = false
        for i in 1...20 {
            let pose = runner.pose(animal, at: start.addingTimeInterval(AnimalRunner.crouch + Double(i) * 0.05), speed: 10,
                                   reduceMotion: false)
            if pose != last { changed = true }
            last = pose
        }
        XCTAssertTrue(changed)
    }

    /// 座ったあと(止めたあと)は、もう一度座った形から走り直す
    func testPauseRestarts() {
        let runner = AnimalRunner()
        _ = runner.pose(animal, at: start, speed: 10, reduceMotion: false)
        _ = runner.pose(animal, at: start.addingTimeInterval(2), speed: 10, reduceMotion: false)
        runner.pause()
        XCTAssertEqual(runner.pose(animal, at: start.addingTimeInterval(3), speed: 10, reduceMotion: false), animal.sit)
    }

    /// 半分までは一定、そこから残り 1 割まで少しずつ速く、最後の 10 秒は全力
    func testSpeedRisesAsTimeRunsOut() {
        XCTAssertEqual(AnimalRunner.speed(remaining: 600, duration: 600), 8)
        XCTAssertEqual(AnimalRunner.speed(remaining: 300, duration: 600), 8)
        XCTAssertEqual(AnimalRunner.speed(remaining: 180, duration: 600), 11, accuracy: 0.001)
        XCTAssertEqual(AnimalRunner.speed(remaining: 60, duration: 600), 14)
        XCTAssertEqual(AnimalRunner.speed(remaining: 10, duration: 600), 22)
        var last: CGFloat = 0
        for remaining in stride(from: 600, through: 0, by: -5) {
            let speed = AnimalRunner.speed(remaining: remaining, duration: 600)
            XCTAssertGreaterThanOrEqual(speed, last)
            last = speed
        }
    }

    func testFinishRemembersText() {
        let runner = AnimalRunner()
        _ = runner.pose(animal, at: start, speed: 10, reduceMotion: false)
        runner.finish(animal, text: "0:01")
        XCTAssertEqual(runner.stop?.text, "0:01")
    }

    /// 視差効果を減らすなら、走る形のまま止まる
    func testReduceMotionStaysStill() {
        let runner = AnimalRunner()
        let a = runner.pose(animal, at: start, speed: 10, reduceMotion: true)
        let b = runner.pose(animal, at: start.addingTimeInterval(5), speed: 10, reduceMotion: true)
        XCTAssertEqual(a, b)
    }
}

final class EasingTests: XCTestCase {
    func testSmooth() {
        XCTAssertEqual(Easing.smooth(CGFloat(0)), 0)
        XCTAssertEqual(Easing.smooth(CGFloat(1)), 1)
        XCTAssertEqual(Easing.smooth(CGFloat(0.5)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(Easing.smooth(CGFloat(-1)), 0)
        XCTAssertEqual(Easing.smooth(CGFloat(2)), 1)
    }

    /// ぷるんと出る: 小さな所から始まり、少し行き過ぎて 1 に落ち着く
    func testPopIn() {
        XCTAssertLessThan(Easing.popIn(0), 0.01)
        let peak = stride(from: CGFloat(0), through: 1, by: 0.01).map(Easing.popIn).max() ?? 0
        XCTAssertGreaterThan(peak, 1)
        XCTAssertEqual(Easing.popIn(1), 1, accuracy: 0.01)
    }
}

final class AnimalCarryTests: XCTestCase {
    private let origin = CGPoint(x: 100, y: 10)

    /// 真下に引けばまっすぐぶら下がり、左右に引いたときは鏡写しに同じだけアイコンの方へ傾く
    func testHeadPointsHomeSymmetrically() {
        XCTAssertEqual(AnimalCarry.heading(from: CGPoint(x: 100, y: 200), origin: origin, outward: false), 0, accuracy: 0.0001)
        let left = AnimalCarry.heading(from: CGPoint(x: 40, y: 150), origin: origin, outward: false)
        let right = AnimalCarry.heading(from: CGPoint(x: 160, y: 150), origin: origin, outward: false)
        XCTAssertGreaterThan(left, 0)
        XCTAssertEqual(left, -right, accuracy: 0.0001)
        // 真横でも 65° まで
        XCTAssertLessThanOrEqual(AnimalCarry.heading(from: CGPoint(x: -300, y: 12), origin: origin, outward: false), 1.13)
    }

    /// 引っ張った方へ向けるときは、真下に引けば頭が真下。左右は鏡写し
    func testHeadPointsOutwardSymmetrically() {
        XCTAssertEqual(abs(AnimalCarry.heading(from: CGPoint(x: 100, y: 200), origin: origin, outward: true)), .pi, accuracy: 0.0001)
        let left = AnimalCarry.heading(from: CGPoint(x: 40, y: 150), origin: origin, outward: true)
        let right = AnimalCarry.heading(from: CGPoint(x: 160, y: 150), origin: origin, outward: true)
        XCTAssertEqual(left, -right, accuracy: 0.0001)
    }

    /// macOS の矢印(先から右下へ約 12×19pt、白い縁込み)。先を tip に置く
    private func arrow(at tip: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: [(0, 0), (0, 16.5), (3.9, 12.8), (6.6, 18.8), (9.3, 17.6), (6.7, 11.8), (11.9, 11.8)]
            .map { CGPoint(x: tip.x + $0.0, y: tip.y + $0.1) })
        path.closeSubpath()
        return path.copy(strokingWithWidth: 2, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }

    private func outline(_ path: CGPath) -> [CGPoint] {
        var result: [CGPoint] = []
        path.copy(dashingWithPhase: 0, lengths: [0.2, 0.0001]).applyWithBlock { element in
            let count = [.addQuadCurveToPoint: 2, .addCurveToPoint: 3][element.pointee.type] ?? 1
            if element.pointee.type != .closeSubpath { result.append(element.pointee.points[count - 1]) }
        }
        return result
    }

    /// 運んでいる動物は、どの向き・どの距離に引いても矢印に重ならない。頭は矢印の方、体はアイコンの方へ伸びる
    func testCarriedAnimalStaysClearOfTheArrow() {
        let animal = Animal.cat
        let model = DragModel()
        model.origin = origin
        model.rootRadius = 10
        for angle in stride(from: CGFloat(0.1), through: .pi - 0.1, by: 0.15) {
            for distance: CGFloat in [60, 150, 400] {
                let tip = CGPoint(x: origin.x + cos(angle) * distance, y: origin.y + sin(angle) * distance)
                let facing: CGFloat = tip.x < origin.x - 4 ? -1 : 1
                let carry = AnimalCarry.carry(animal, model: model, distance: distance, angle: angle, swing: 0, facing: facing)
                let arrow = arrow(at: tip)
                var body = carry.transform
                for part in animal.shape(animal.hold, floor: .none, scale: carry.scale).fills {
                    let placed = part.copy(using: &body)!
                    XCTAssertFalse(placed.contains(tip), "angle \(angle) distance \(distance)")
                    for p in outline(placed) {
                        XCTAssertFalse(arrow.contains(p), "angle \(angle) distance \(distance) \(p)")
                    }
                }
                let solved = CatFigure.solve(animal.hold, floor: .none)
                let head = solved.head.center.applying(carry.transform)
                let hip = solved.hip.center.applying(carry.transform)
                XCTAssertLessThan(hypot(head.x - tip.x, head.y - tip.y), hypot(hip.x - tip.x, hip.y - tip.y))
            }
        }
    }

    /// 矢印と動物のすき間は、調整パネルでスキンごとに変えられる
    func testArrowGapComesFromTheTuning() {
        XCTAssertTrue(SkinTuning.fields.map(\.key).contains("carryGap"))
        let animal = Animal.cat
        let model = DragModel()
        model.origin = origin
        let tuning = Tuning.shared
        let saved = tuning.skins
        defer { tuning.skins = saved }
        let before = AnimalCarry.carry(animal, model: model, distance: 150, angle: .pi / 2, swing: 0, facing: 1).at
        tuning.skins[.cat, default: SkinTuning()].carryGap += 10
        let after = AnimalCarry.carry(animal, model: model, distance: 150, angle: .pi / 2, swing: 0, facing: 1).at
        XCTAssertEqual(before.y - after.y, 10, accuracy: 0.001)
    }

    func testFacingTurnsAround() {
        let model = DragModel()
        let now = Date()
        XCTAssertEqual(AnimalCarry.facing(model, at: now), 1)
        model.facesLeft = true
        model.facingChanged = now
        XCTAssertEqual(AnimalCarry.facing(model, at: now), 1, accuracy: 0.0001)
        XCTAssertEqual(AnimalCarry.facing(model, at: now.addingTimeInterval(0.1)), 0, accuracy: 0.0001)
        XCTAssertEqual(AnimalCarry.facing(model, at: now.addingTimeInterval(0.3)), -1, accuracy: 0.0001)
    }
}

/// 引っ張っている間の時間の表示の置き場所
final class DragLabelTests: XCTestCase {
    private let canvas = CGSize(width: 1440, height: 900)
    private let size = CGSize(width: 160, height: 46)
    private let gap: CGFloat = 23

    /// 原点から cursor まで動かしたモデル(左右の向きはカーソルの動きで決まる)
    private func model(origin: CGPoint, cursor: CGPoint, animal: Animal?) -> DragModel {
        let model = DragModel()
        model.origin = origin
        model.rootRadius = 10
        model.canvas = canvas
        model.animal = animal
        let start = Date()
        for i in 1...10 {
            let f = CGFloat(i) / 10
            model.move(to: CGPoint(x: origin.x + (cursor.x - origin.x) * f, y: origin.y + (cursor.y - origin.y) * f),
                       at: start.addingTimeInterval(Double(i) * 0.03))
        }
        return model
    }

    private func outline(_ path: CGPath) -> [CGPoint] {
        var result: [CGPoint] = []
        path.copy(dashingWithPhase: 0, lengths: [0.5, 0.0001]).applyWithBlock { element in
            let count = [.addQuadCurveToPoint: 2, .addCurveToPoint: 3][element.pointee.type] ?? 1
            if element.pointee.type != .closeSubpath { result.append(element.pointee.points[count - 1]) }
        }
        return result
    }

    /// 時間の表示は引っ張った向きの側(左へ引けば左、右や真下なら右)。水でも動物でも同じ
    func testSitsOnTheSideOfThePull() {
        for animal in [nil, Animal.cat] as [Animal?] {
            let origin = CGPoint(x: 700, y: 12)
            let left = model(origin: origin, cursor: CGPoint(x: 600, y: 200), animal: animal)
            XCTAssertLessThan(DragLabelPlacement.frame(size: size, gap: gap, model: left).frame.maxX, left.cursor.x)
            for x: CGFloat in [800, 700] {
                let right = model(origin: origin, cursor: CGPoint(x: x, y: 200), animal: animal)
                XCTAssertGreaterThan(DragLabelPlacement.frame(size: size, gap: gap, model: right).frame.minX, right.cursor.x)
            }
        }
    }

    /// どの向き・距離に引いても、画面の端の近くでも、時間の表示は画面に収まり、運んでいる猫にも矢印にも重ならない
    func testStaysClearOfTheCatAndTheArrow() {
        let animal = Animal.cat
        for originX: CGFloat in [150, 700, 1300] {
            let origin = CGPoint(x: originX, y: 12)
            for angle in stride(from: CGFloat(0.1), through: .pi - 0.1, by: 0.15) {
                for distance: CGFloat in [60, 150, 400] {
                    let cursor = CGPoint(x: origin.x + cos(angle) * distance, y: origin.y + sin(angle) * distance)
                    guard cursor.x > 0, cursor.x < canvas.width else { continue }
                    let model = model(origin: origin, cursor: cursor, animal: animal)
                    let label = DragLabelPlacement.frame(size: size, gap: gap, model: model).frame
                    let context = "origin \(originX) angle \(angle) distance \(distance)"
                    XCTAssertGreaterThanOrEqual(label.minX, 0, context)
                    XCTAssertLessThanOrEqual(label.maxX, canvas.width, context)
                    let carry = AnimalCarry.carry(animal, model: model, distance: model.distance, angle: model.angle,
                                                  swing: 0, facing: model.facesLeft ? -1 : 1)
                    var body = carry.transform
                    for part in animal.shape(animal.hold, floor: .none, scale: carry.scale).fills {
                        for p in outline(part.copy(using: &body)!) {
                            XCTAssertFalse(label.contains(p), "\(context) \(p)")
                        }
                    }
                    for p in AnimalCarry.arrow {
                        XCTAssertFalse(label.contains(CGPoint(x: cursor.x + p.x, y: cursor.y + p.y)), context)
                    }
                }
            }
        }
    }
}

final class AnimalReturnTests: XCTestCase {
    /// ほぼ真上へ戻るときは、今の向きのまま。はっきり左右へ戻るときだけ、その向きを向く
    func testRunDirectionIsDecidedOnce() {
        let ring = CGPoint(x: 100, y: 10)
        XCTAssertFalse(AnimalCarry.runsLeft(from: CGPoint(x: 103, y: 200), to: ring, facing: 1))
        XCTAssertTrue(AnimalCarry.runsLeft(from: CGPoint(x: 97, y: 200), to: ring, facing: -1))
        XCTAssertTrue(AnimalCarry.runsLeft(from: CGPoint(x: 200, y: 150), to: ring, facing: 1))
        XCTAssertFalse(AnimalCarry.runsLeft(from: CGPoint(x: 0, y: 150), to: ring, facing: -1))
    }

    /// 左右を決めたまま進む向きが真上をまたいでも、傾きはつながっている(跳ばない)
    func testAngleIsContinuousAcrossVertical() {
        let a = AnimalCarry.orientation(heading: -.pi / 2 + 0.05, mirror: false)
        let b = AnimalCarry.orientation(heading: -.pi / 2 - 0.05, mirror: false)
        XCTAssertEqual(a, b, accuracy: 0.0001)
    }
}

/// 離したあと、丸の縁から中へ飛び込んで座る動き
final class AnimalHopInTests: XCTestCase {
    private let animal = Animal.cat
    private let origin = CGPoint(x: 50, y: 60)
    private let rootRadius: CGFloat = 9
    private var base: CGFloat { AnimalCarry.base(animal, rootRadius: rootRadius) }
    private var inner: CGFloat { StatusIcon.ringMetrics(radius: rootRadius).inner }
    private var seat: (center: CGPoint, scale: CGFloat) { AnimalCarry.seat(animal, origin: origin, base: base) }

    /// 丸の左下の縁から、左向きに走ってきて飛び込む
    private func hop(_ e: CGFloat) -> AnimalCarry.Frame {
        AnimalCarry.hopIn(animal, from: (CGPoint(x: origin.x - 14, y: origin.y + 10), 0.6, true, base * 1.5),
                          seat: seat, endPhase: 3, e: e)
    }

    private func box(_ parts: [CGPath], _ transform: CGAffineTransform) -> CGRect {
        parts.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath.applying(transform)) }
    }

    private func box(_ frame: AnimalCarry.Frame) -> CGRect {
        box(animal.parts(frame.pose, floor: .none), frame.transform)
    }

    /// 飛び込み終わりは、丸の中に座った絵とぴったり重なる(着地で跳ばない)
    func testEndsWhereTheAnimalSits() {
        let seated = box(animal.parts(animal.sit), CGAffineTransform(translationX: seat.center.x, y: seat.center.y)
            .scaledBy(x: seat.scale, y: seat.scale))
        let end = box(hop(1))
        XCTAssertEqual(end.minX, seated.minX, accuracy: 0.01)
        XCTAssertEqual(end.maxX, seated.maxX, accuracy: 0.01)
        XCTAssertEqual(end.minY, seated.minY, accuracy: 0.01)
        XCTAssertEqual(end.maxY, seated.maxY, accuracy: 0.01)
    }

    /// 飛び込みの終わり近くでは、耳(上)も顔(右)も丸の内側からはみ出さない
    func testStaysInsideTheRingNearTheEnd() {
        for e in [0.9, 0.95, 1] as [CGFloat] {
            let frame = box(hop(e))
            XCTAssertGreaterThanOrEqual(frame.minY, origin.y - inner - 0.25, "e = \(e)")
            XCTAssertLessThanOrEqual(frame.maxX, origin.x + inner + 0.25, "e = \(e)")
        }
    }
}

/// マスコットの形(顔の向き・手足・切り抜き・しっぽ)
final class AnimalFigureTests: XCTestCase {
    private let animal = Animal.cat
    /// メニューバーの大きさと、運んでいるときの大きさ(pt/単位)
    private let small: CGFloat = 0.8
    private let large: CGFloat = 3

    /// 形の上の点(曲線の制御点は形の外にあるので、平らにならしてから取る)
    private func points(_ path: CGPath) -> [CGPoint] {
        var result: [CGPoint] = []
        let flat = path.copy(dashingWithPhase: 0, lengths: [0.05, 0.0001])
        flat.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: result.append(element.pointee.points[0])
            case .addQuadCurveToPoint: result.append(element.pointee.points[1])
            case .addCurveToPoint: result.append(element.pointee.points[2])
            default: break
            }
        }
        return result
    }

    /// 座って待つときは正面、走るときとつままれたときは進む方へ斜め前を向く
    func testFaceTurnsTowardTheWay() {
        XCTAssertEqual(animal.sit[.face], 0)
        XCTAssertEqual(animal.hold[.face], 1)
        for pose in animal.run { XCTAssertEqual(pose[.face], 1) }
    }

    /// 座る形は、手足も耳も待機中の丸の内側に収まる
    func testSitFitsInTheRing() {
        for part in animal.shape(animal.sit, scale: large).fills {
            for p in points(part) {
                XCTAssertLessThanOrEqual(hypot(p.x, p.y), animal.ringInner + 0.01)
            }
        }
    }

    /// 顔と体の線(切り抜き)は、どれも体の上にある
    func testCutsLieOnTheBody() {
        for pose in [animal.sit, animal.hold] + animal.run {
            let shape = animal.shape(pose, floor: .none, scale: large)
            XCTAssertFalse(shape.cuts.isEmpty)
            for cut in shape.cuts {
                let box = cut.boundingBoxOfPath
                let center = CGPoint(x: box.midX, y: box.midY)
                XCTAssertTrue(shape.fills.contains { $0.contains(center) })
            }
        }
    }

    /// 大きいときは目・鼻・口(座る形は足の線も)。メニューバーの大きさでは目 2 つだけ
    func testDetailFollowsSize() {
        let run = animal.run[0]
        XCTAssertEqual(animal.shape(run, floor: .none, scale: small).cuts.count, 2)
        XCTAssertEqual(animal.shape(animal.sit, scale: small).cuts.count, 2)
        let runCuts = animal.shape(run, floor: .none, scale: large).cuts.count
        XCTAssertGreaterThan(runCuts, 2)
        XCTAssertGreaterThan(animal.shape(animal.sit, scale: large).cuts.count, runCuts)
    }

    /// メニューバーの大きさでも目が見えるよう、目は最小の大きさ(pt)で止まる。
    /// 斜め前を向くときの奥の目は細くてよいが、消えるほどにはしない
    func testEyesStayVisibleWhenSmall() {
        for pose in [animal.sit, animal.hold] + animal.run {
            let eyes = animal.shape(pose, floor: .none, scale: small).cuts.prefix(2).map { $0.boundingBoxOfPath }
            let widths = eyes.map { $0.width * small }
            // 座るときは正面を向いて 2 つとも同じ大きさ。走る・つままれるときは目を大きくし、奥の目は手前の 0.7 倍
            let turned = pose[.face] > 0
            XCTAssertGreaterThanOrEqual(widths.max()!, (turned ? 1.8 : 1.3) - 0.001)
            XCTAssertGreaterThanOrEqual(widths.min()!, (turned ? 1.8 * 0.7 : 1.3) - 0.001)
            for eye in eyes { XCTAssertGreaterThanOrEqual(eye.height * small, (turned ? 1.8 : 1.3) - 0.001) }
        }
    }

    /// 目の最小の大きさは、調整パネルでスキンごとに、座るときと走るときに分けて変えられる
    func testEyeMinimumComesFromTheTuning() {
        let keys = SkinTuning.fields.map(\.key)
        for key in ["sitEyeWidth", "sitEyeHeight", "runEyeWidth", "runEyeHeight"] { XCTAssertTrue(keys.contains(key), key) }
        let tuning = Tuning.shared
        let saved = tuning.skins
        defer { tuning.skins = saved }
        tuning.skins[.cat, default: SkinTuning()].sitEyeWidth = 2
        tuning.skins[.cat, default: SkinTuning()].sitEyeHeight = 2.5
        tuning.skins[.cat, default: SkinTuning()].runEyeWidth = 2.2
        tuning.skins[.cat, default: SkinTuning()].runEyeHeight = 2.6
        let sitEye = animal.shape(animal.sit, scale: small).cuts[0].boundingBoxOfPath
        XCTAssertEqual(sitEye.width * small, 2, accuracy: 0.001)
        XCTAssertEqual(sitEye.height * small, 2.5, accuracy: 0.001)
        let runEyes = animal.shape(animal.run[0], floor: .none, scale: small).cuts.prefix(2).map { $0.boundingBoxOfPath }
        XCTAssertEqual(runEyes.map(\.width).max()! * small, 2.2, accuracy: 0.001)
        XCTAssertEqual(runEyes[0].height * small, 2.6, accuracy: 0.001)
    }

    /// 座る形と走る形の間(走り出す・座る途中)は、目の大きさも顔の向きに合わせてなめらかに移る
    func testEyeMinimumBlendsWithTheFace() {
        let half = Animal.Pose.mix(animal.sit, animal.run[0], 0.5)
        let eye = animal.shape(half, floor: .none, scale: small).cuts[0].boundingBoxOfPath
        XCTAssertEqual(eye.height * small, (1.3 + 1.8) / 2, accuracy: 0.001)
    }

    /// 丸まった玉は頭が小さいので、目は座るときの大きさにする(走る目だと、頭に対して目だけ大きく見える)
    func testBallUsesTheSittingEyes() {
        let eyes = animal.shape(animal.curl, floor: .none, scale: small).cuts.prefix(2).map { $0.boundingBoxOfPath }
        XCTAssertEqual(eyes.map(\.width).max()! * small, 1.3, accuracy: 0.001)
        XCTAssertEqual(eyes[0].height * small, 1.3, accuracy: 0.001)
    }

    /// 玉から伸びて走り出す(丸まりながら入る)間は、目の大きさも丸まり具合に合わせて移る
    func testEyesFollowTheCurl() {
        let half = Animal.Pose.mix(animal.curl, animal.run[Int(animal.crouchIndex)], 0.5)
        let eye = animal.shape(half, floor: .none, scale: small).cuts[0].boundingBoxOfPath
        XCTAssertEqual(eye.height * small, (1.3 + 1.8) / 2, accuracy: 0.001)
    }

    /// 最小の大きさにした目も頭の上にあり、輪郭を欠かない
    func testEyesStayInsideTheHeadWhenSmall() {
        for pose in [animal.sit, animal.hold] + animal.run {
            let shape = animal.shape(pose, floor: .none, scale: small)
            for eye in shape.cuts.prefix(2) {
                for p in points(eye) {
                    XCTAssertTrue(shape.fills.contains { $0.contains(p) }, "\(p)")
                }
            }
        }
    }

    /// 大きく描くとき(運ぶ・ペイウォール)は、目は頭に対して決まった比率のまま。
    /// 運び始め(1 単位 3pt ほど)では奥の目だけ最小の幅が効いて少し太いので、それより大きい 5pt で確かめる
    func testEyesKeepTheirProportionsWhenLarge() {
        for pose in [animal.sit, animal.hold] + animal.run {
            let atLarge = animal.shape(pose, floor: .none, scale: 5).cuts.prefix(2).map { $0.boundingBoxOfPath }
            let atHuge = animal.shape(pose, floor: .none, scale: 20).cuts.prefix(2).map { $0.boundingBoxOfPath }
            for (a, b) in zip(atLarge, atHuge) {
                XCTAssertEqual(a.width, b.width, accuracy: 0.0001)
                XCTAssertEqual(a.height, b.height, accuracy: 0.0001)
            }
        }
    }

    /// 走るとき、前足 2 本・後ろ足 2 本はそろわずにずれて動く
    func testLegsMoveOutOfStep() {
        let front = animal.run.map { abs($0[.f1] - $0[.f2]) }.reduce(0, +) / CGFloat(animal.run.count)
        let back = animal.run.map { abs($0[.t1] - $0[.t2]) }.reduce(0, +) / CGFloat(animal.run.count)
        XCTAssertGreaterThan(front, 15)
        XCTAssertGreaterThan(back, 15)
    }

    /// しっぽは走るときだけしなる。波の位置は走りの 1 周で 1 回りするので、最後の形から最初の形へ跳ばない
    func testTailWavesOnlyWhileRunning() {
        XCTAssertEqual(hypot(animal.sit[.waveSin], animal.sit[.waveCos]), 0)
        XCTAssertEqual(hypot(animal.hold[.waveSin], animal.hold[.waveCos]), 0)
        let angles = animal.run.map { atan2($0[.waveSin], $0[.waveCos]) }
        for (i, pose) in animal.run.enumerated() {
            XCTAssertGreaterThan(hypot(pose[.waveSin], pose[.waveCos]), 30)
            var step = angles[(i + 1) % angles.count] - angles[i]
            while step < 0 { step += 2 * .pi }
            XCTAssertEqual(step, 2 * .pi / CGFloat(animal.run.count), accuracy: 0.001)
        }
    }
}

/// タイマーが始まるとき: 1 回転しながら丸まって丸に入り、カプセルが開くのに合わせて伸びて走り出す
final class AnimalCurlTests: XCTestCase {
    private let animal = Animal.cat
    private let origin = CGPoint(x: 50, y: 60)
    private let rootRadius: CGFloat = 9
    private var base: CGFloat { AnimalCarry.base(animal, rootRadius: rootRadius) }
    private var seat: (center: CGPoint, scale: CGFloat) { AnimalCarry.seat(animal, origin: origin, base: base) }

    private func points(_ path: CGPath) -> [CGPoint] {
        var result: [CGPoint] = []
        path.copy(dashingWithPhase: 0, lengths: [0.05, 0.0001]).applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: result.append(element.pointee.points[0])
            case .addQuadCurveToPoint: result.append(element.pointee.points[1])
            case .addCurveToPoint: result.append(element.pointee.points[2])
            default: break
            }
        }
        return result
    }

    private func box(_ parts: [CGPath], _ transform: CGAffineTransform) -> CGRect {
        parts.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath.applying(transform)) }
    }

    /// 道の終わりから飛び込む(mirror なら左向きに走ってきた)
    private func curl(_ e: CGFloat, mirror: Bool = false, turns: CGFloat = 1) -> AnimalCarry.Frame {
        AnimalCarry.curlIn(animal, from: (CGPoint(x: origin.x - 14, y: origin.y + 10), -0.6, mirror, base * 1.5),
                           seat: seat, endPhase: 3, turns: turns, e: e)
    }

    /// 丸まった形だけが玉(円)を持つ
    func testOnlyTheCurlIsABall() {
        XCTAssertGreaterThan(animal.curl[.ball], 0)
        XCTAssertEqual(animal.sit[.ball], 0)
        XCTAssertEqual(animal.hold[.ball], 0)
        for pose in animal.run { XCTAssertEqual(pose[.ball], 0) }
    }

    /// 丸まった形は、耳もしっぽも丸の内側に収まる
    func testCurlFitsInTheRing() {
        for part in animal.shape(animal.curl, scale: 3).fills {
            for p in points(part) {
                XCTAssertLessThanOrEqual(hypot(p.x, p.y), animal.ringInner + 0.01)
            }
        }
    }

    /// 飛び込み終わりは、丸の中で丸まった形とぴったり重なり、右を向いて傾いていない
    func testEndsCurledOnTheSeat() {
        let rest = box(animal.parts(animal.curl), CGAffineTransform(translationX: seat.center.x, y: seat.center.y)
            .scaledBy(x: seat.scale, y: seat.scale))
        for mirror in [false, true] {
            let end = curl(1, mirror: mirror)
            XCTAssertEqual(end.pose, animal.curl)
            XCTAssertEqual(end.flip, 1)
            XCTAssertEqual(sin(end.angle), 0, accuracy: 0.0001)
            XCTAssertEqual(cos(end.angle), 1, accuracy: 0.0001)
            let drawn = box(animal.parts(end.pose, floor: .none), end.transform)
            XCTAssertEqual(drawn.minX, rest.minX, accuracy: 0.01)
            XCTAssertEqual(drawn.maxX, rest.maxX, accuracy: 0.01)
            XCTAssertEqual(drawn.minY, rest.minY, accuracy: 0.01)
            XCTAssertEqual(drawn.maxY, rest.maxY, accuracy: 0.01)
        }
    }

    /// 走ってきた向きへ前転するように 1 回転する。視差効果を減らすなら回らない
    func testSpinsOnceUnlessReducingMotion() {
        func turned(mirror: Bool, turns: CGFloat) -> CGFloat {
            var total: CGFloat = 0
            var last = curl(0, mirror: mirror, turns: turns).angle
            for i in 1...60 {
                let angle = curl(CGFloat(i) / 60, mirror: mirror, turns: turns).angle
                total += angle - last
                last = angle
            }
            return total
        }
        XCTAssertEqual(turned(mirror: false, turns: 1), 2 * .pi + 0.6, accuracy: 0.01)
        XCTAssertEqual(turned(mirror: true, turns: 1), -2 * .pi + 0.6, accuracy: 0.01)
        XCTAssertEqual(turned(mirror: false, turns: 0), 0.6, accuracy: 0.01)
    }

    /// メニューバーに入れ替わったら、丸まった玉は丸の所から始まり(引っ張る絵の最後と同じ所と大きさ)、
    /// 伸びながらカプセルの左端の走る所へ移る
    func testMenuBarStartsWhereTheBallRests() {
        let style = StatusIcon.Style(diameter: 18, fontSize: 10, dark: true, whiteRim: false)
        let d = style.diameter
        let running = StatusIcon.Running(text: "25:00", level: 1, layers: 1)
        let rect = CGRect(origin: .zero, size: StatusIcon.animalSize(animal, for: running, style: style))
        let ringX = d / 2 + 6
        let start = StatusIcon.animalPlacement(animal, pose: animal.curl, in: rect, style: style,
                                               seat: StatusIcon.AnimalSeat(ringX: ringX, progress: 0))
        // 引っ張る絵(y は下向き)で丸の中心を原点にして丸まった形を置いたものを、上下を返してメニューバーの丸の所へ
        let overlaySeat = AnimalCarry.seat(animal, origin: .zero, base: AnimalCarry.base(animal, rootRadius: d / 2))
        let expected = box(animal.parts(animal.curl), CGAffineTransform(translationX: ringX, y: rect.midY)
            .scaledBy(x: 1, y: -1)
            .translatedBy(x: overlaySeat.center.x, y: overlaySeat.center.y)
            .scaledBy(x: overlaySeat.scale, y: overlaySeat.scale))
        let drawn = box(animal.parts(animal.curl, floor: .none), start)
        XCTAssertEqual(drawn.minX, expected.minX, accuracy: 0.01)
        XCTAssertEqual(drawn.maxX, expected.maxX, accuracy: 0.01)
        XCTAssertEqual(drawn.minY, expected.minY, accuracy: 0.01)
        XCTAssertEqual(drawn.maxY, expected.maxY, accuracy: 0.01)

        // 移り終わりは、ふつうに走るときと同じ置き方
        let pose = animal.runPose(phase: animal.crouchIndex)
        let placement = StatusIcon.animalRunPlacement(animal, pose: pose, in: rect, style: style)
        let run = box(animal.parts(pose, floor: placement.floor), CGAffineTransform(translationX: placement.origin.x,
                                                                                    y: placement.origin.y)
            .scaledBy(x: placement.scale, y: -placement.scale))
        let end = box(animal.parts(pose, floor: .none), StatusIcon.animalPlacement(
            animal, pose: pose, in: rect, style: style, seat: StatusIcon.AnimalSeat(ringX: ringX, progress: 1)))
        XCTAssertEqual(end.minX, run.minX, accuracy: 0.01)
        XCTAssertEqual(end.maxX, run.maxX, accuracy: 0.01)
        XCTAssertEqual(end.minY, run.minY, accuracy: 0.01)
        XCTAssertEqual(end.maxY, run.maxY, accuracy: 0.01)
    }

    /// 丸まった玉から伸びて、かがむ形を通って走り出す
    func testRunnerUnrollsFromTheBall() {
        let runner = AnimalRunner()
        let now = Date()
        runner.unroll(from: animal.curl, at: now)
        XCTAssertEqual(runner.pose(animal, at: now, speed: 8, reduceMotion: false), animal.curl)
        let crouched = runner.pose(animal, at: now.addingTimeInterval(AnimalRunner.crouch), speed: 8, reduceMotion: false)
        XCTAssertEqual(crouched[.ball], 0)
    }
}

/// 待機中は、丸い穴から顔を出す(頭を大きくして、丸の内側で切り抜く)
final class AnimalFaceTests: XCTestCase {
    private let animal = Animal.cat
    private let origin = CGPoint(x: 50, y: 60)
    private let base: CGFloat = 0.9

    private func points(_ path: CGPath) -> [CGPoint] {
        var result: [CGPoint] = []
        path.copy(dashingWithPhase: 0, lengths: [0.05, 0.0001]).applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: result.append(element.pointee.points[0])
            case .addQuadCurveToPoint: result.append(element.pointee.points[1])
            case .addCurveToPoint: result.append(element.pointee.points[2])
            default: break
            }
        }
        return result
    }

    private func box(_ parts: [CGPath], _ transform: CGAffineTransform) -> CGRect {
        parts.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath.applying(transform)) }
    }

    private func seatTransform(_ seat: (center: CGPoint, scale: CGFloat)) -> CGAffineTransform {
        CGAffineTransform(translationX: seat.center.x, y: seat.center.y).scaledBy(x: seat.scale, y: seat.scale)
    }

    private func withTuning(_ change: (inout SkinTuning) -> Void, _ body: () -> Void) {
        let tuning = Tuning.shared
        let saved = tuning.skins
        defer { tuning.skins = saved }
        change(&tuning.skins[.cat, default: SkinTuning()])
        body()
    }

    /// 顔の大きさと位置は、調整パネルでスキンごとに変えられる
    func testFaceComesFromTheTuning() {
        let keys = SkinTuning.fields.map(\.key)
        for key in ["faceSize", "faceX", "faceY"] { XCTAssertTrue(keys.contains(key), key) }
        let cat = Tuning().skin(.cat)
        XCTAssertGreaterThan(cat.faceSize, 1)
        XCTAssertEqual(SkinTuning().faceSize, 1)
        XCTAssertEqual(SkinTuning().faceX, 0)
        XCTAssertEqual(SkinTuning().faceY, 0)
    }

    /// 座る形の頭は、目を含む
    func testSitHeadHoldsTheEyes() {
        let head = animal.sitHead
        for eye in animal.shape(animal.sit, scale: 3).cuts.prefix(2) {
            let c = CGPoint(x: eye.boundingBoxOfPath.midX, y: eye.boundingBoxOfPath.midY)
            XCTAssertLessThan(hypot(c.x - head.center.x, c.y - head.center.y), head.radius)
        }
    }

    /// 顔の大きさが 1 で位置のずれがなければ、今の座り方と同じ所に描く
    func testNoZoomMatchesTheSeat() {
        withTuning({ $0.faceSize = 1; $0.faceX = 0; $0.faceY = 0; $0.sitSize = 1 }) {
            let plain = AnimalCarry.seat(animal, origin: origin, base: base)
            let face = AnimalCarry.seat(animal, origin: origin, base: base, face: 1)
            XCTAssertEqual(face.center.x, plain.center.x, accuracy: 0.0001)
            XCTAssertEqual(face.center.y, plain.center.y, accuracy: 0.0001)
            XCTAssertEqual(face.scale, plain.scale, accuracy: 0.0001)
        }
    }

    /// 顔を出すときは、頭の中心を調整パネルの位置へ動かし、顔の大きさの倍率で描く
    func testFacePlacesTheHead() {
        withTuning({ $0.faceSize = 1.5; $0.faceX = -0.1; $0.faceY = 0.3 }) {
            let head = animal.sitHead.center
            let face = AnimalCarry.seat(animal, origin: origin, base: base, face: 1)
            XCTAssertEqual(face.scale, base * 1.5, accuracy: 0.0001)
            let drawn = head.applying(seatTransform(face))
            XCTAssertEqual(drawn.x, origin.x + base * (head.x - 0.1 * animal.ringInner), accuracy: 0.0001)
            XCTAssertEqual(drawn.y, origin.y + base * (head.y + 0.3 * animal.ringInner), accuracy: 0.0001)
        }
    }

    /// 途中(引っ張り始め・飛び込んだあと)は、全身で座る置き方と顔を出す置き方の間
    func testFaceBlends() {
        let plain = AnimalCarry.seat(animal, origin: origin, base: base)
        let face = AnimalCarry.seat(animal, origin: origin, base: base, face: 1)
        let half = AnimalCarry.seat(animal, origin: origin, base: base, face: 0.5)
        XCTAssertEqual(half.scale, (plain.scale + face.scale) / 2, accuracy: 0.0001)
        XCTAssertEqual(half.center.x, (plain.center.x + face.center.x) / 2, accuracy: 0.0001)
        XCTAssertEqual(half.center.y, (plain.center.y + face.center.y) / 2, accuracy: 0.0001)
    }

    /// 初期値では、頭の中心より上(耳)は丸の内側に収まり、体は丸の底で切れる
    func testEarsStayInsideTheRing() {
        let face = AnimalCarry.seat(animal, origin: .zero, base: 1, face: 1)
        let t = seatTransform(face)
        let head = animal.sitHead.center
        for part in animal.parts(animal.sit) {
            for p in points(part) where p.y < head.y {
                let q = p.applying(t)
                XCTAssertLessThanOrEqual(hypot(q.x, q.y), animal.ringInner, "\(p)")
            }
        }
        XCTAssertGreaterThan(box(animal.parts(animal.sit), t).maxY, animal.ringInner)
    }

    /// 引っ張り始めは顔を出したところから始まり、少し引くと全身になる(途中で跳ばない)
    func testFaceReleasesWhilePulling() {
        XCTAssertEqual(AnimalCarry.faceAmount(distance: 0), 1)
        XCTAssertEqual(AnimalCarry.faceAmount(distance: AnimalCarry.faceRelease), 0)
        XCTAssertEqual(AnimalCarry.faceAmount(distance: AnimalCarry.faceRelease * 3), 0)
        var last: CGFloat = 1
        for i in 1...100 {
            let amount = AnimalCarry.faceAmount(distance: AnimalCarry.faceRelease * CGFloat(i) / 100)
            XCTAssertLessThanOrEqual(amount, last)
            XCTAssertLessThan(last - amount, 0.05)
            last = amount
        }
    }

    /// 取り消して飛び込んだあとは、全身で座ってから顔を出す。メニューバーの絵に入れ替わる前に終わる
    func testFaceReturnsAfterLanding() {
        XCTAssertEqual(AnimalCarry.faceAmount(afterLanding: 0), 0)
        XCTAssertEqual(AnimalCarry.faceAmount(afterLanding: AnimalCarry.faceReturn), 1)
        XCTAssertEqual(AnimalCarry.faceAmount(afterLanding: 5), 1)
        XCTAssertLessThan(AnimalCarry.faceReturn, Tuning().settleDelay)
        var last: CGFloat = 0
        for i in 1...100 {
            let amount = AnimalCarry.faceAmount(afterLanding: AnimalCarry.faceReturn * CGFloat(i) / 100)
            XCTAssertGreaterThanOrEqual(amount, last)
            last = amount
        }
    }

    /// 引っ張り始めの絵は、顔を出したメニューバーの絵と重なり、顔を引き終えたら運ぶ置き方になる
    func testEmergeStartsFromTheFace() {
        let carry = CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: base, y: base)
        let pose = animal.sit
        let start = box(animal.parts(pose, floor: .none),
                        AnimalCarry.emerge(animal, pose: pose, carry: carry, origin: origin, base: base, face: 1))
        let idle = box(animal.parts(pose), seatTransform(AnimalCarry.seat(animal, origin: origin, base: base, face: 1)))
        XCTAssertEqual(start.minX, idle.minX, accuracy: 0.01)
        XCTAssertEqual(start.maxX, idle.maxX, accuracy: 0.01)
        XCTAssertEqual(start.minY, idle.minY, accuracy: 0.01)
        XCTAssertEqual(start.maxY, idle.maxY, accuracy: 0.01)
        XCTAssertEqual(AnimalCarry.emerge(animal, pose: pose, carry: carry, origin: origin, base: base, face: 0), carry)
    }

    /// 顔を出している間は丸の内側で切り抜き、引くにつれて切り抜く丸を広げて、全身になったら切り抜かない
    func testClipOpensWhilePulling() {
        XCTAssertEqual(AnimalCarry.faceClip(inner: 7, face: 1), 7)
        XCTAssertNil(AnimalCarry.faceClip(inner: 7, face: 0))
        XCTAssertGreaterThan(AnimalCarry.faceClip(inner: 7, face: 0.5)!, 7)
        XCTAssertGreaterThan(AnimalCarry.faceClip(inner: 7, face: 0.1)!, AnimalCarry.faceClip(inner: 7, face: 0.5)!)
    }
}

/// 顔を出している間は、しっぽを少し上げて、丸の内側に先が見えるようにする
final class AnimalFaceTailTests: XCTestCase {
    private let animal = Animal.cat

    private func points(_ path: CGPath) -> [CGPoint] {
        var result: [CGPoint] = []
        path.copy(dashingWithPhase: 0, lengths: [0.05, 0.0001]).applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: result.append(element.pointee.points[0])
            case .addQuadCurveToPoint: result.append(element.pointee.points[1])
            case .addCurveToPoint: result.append(element.pointee.points[2])
            default: break
            }
        }
        return result
    }

    /// 顔を出したときに丸の内側に入るしっぽの点の数
    private func tailInside(_ pose: Animal.Pose) -> Int {
        let seat = AnimalCarry.seat(animal, origin: .zero, base: 1, face: 1)
        let t = CGAffineTransform(translationX: seat.center.x, y: seat.center.y).scaledBy(x: seat.scale, y: seat.scale)
        return CatFigure.tailParts(CatFigure.solve(pose, floor: .ring)).flatMap(points).filter {
            let q = $0.applying(t)
            return hypot(q.x, q.y) < animal.ringInner
        }.count
    }

    /// しっぽを上げる角度は、調整パネルでスキンごとに変えられる
    func testTailRaiseComesFromTheTuning() {
        XCTAssertTrue(SkinTuning.fields.map(\.key).contains("faceTail"))
        XCTAssertEqual(SkinTuning().faceTail, 0)
        XCTAssertGreaterThan(Tuning().skin(.cat).faceTail, 0)
    }

    /// 全身で座るときはそのまま。顔を出す度合いに合わせて、しっぽの付け根の向きを上げる
    func testTailRisesWithTheFace() {
        let raise = animal.tuning.faceTail
        XCTAssertEqual(animal.sit(face: 0), animal.sit)
        XCTAssertEqual(animal.sit(face: 1)[.tail0], animal.sit[.tail0] + raise, accuracy: 0.0001)
        XCTAssertEqual(animal.sit(face: 0.5)[.tail0], animal.sit[.tail0] + raise / 2, accuracy: 0.0001)
        var unchanged = animal.sit(face: 1)
        unchanged[.tail0] = animal.sit[.tail0]
        XCTAssertEqual(unchanged, animal.sit)
    }

    /// 上げたしっぽは、上げないときより多く丸の内側に見える
    func testTailShowsInsideTheRing() {
        XCTAssertGreaterThan(tailInside(animal.sit(face: 1)), tailInside(animal.sit))
    }
}
