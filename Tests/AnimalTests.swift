import XCTest
@testable import PullTimerMac

final class AnimalTests: XCTestCase {
    private let animal = Animal.cat

    func testSkinAnimal() {
        XCTAssertNil(Skin.none.animal)
        XCTAssertEqual(Skin.cat.animal?.skin, .cat)
        XCTAssertEqual(Skin.animals, [.cat])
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
