import XCTest
@testable import PullTimerMac

/// ハリネズミ(手で輪郭を決めた形。`HedgehogFigure`)
final class HedgehogTests: XCTestCase {
    private let animal = Animal.hedgehog
    /// メニューバーの大きさと、運んでいるときの大きさ(pt/単位)
    private let small: CGFloat = 0.8
    private let large: CGFloat = 3

    /// 形の上の点(曲線の制御点は形の外にあるので、平らにならしてから取る)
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

    private func box(_ parts: [CGPath]) -> CGRect {
        parts.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }
    }

    func testIsAnAnimalSkin() {
        XCTAssertEqual(Skin.hedgehog.animal?.skin, .hedgehog)
        XCTAssertTrue(Skin.animals.contains(.hedgehog))
        XCTAssertNotNil(Tuning().skins[.hedgehog])
    }

    /// 走りは 1 周で元に戻り、走り出す形は走りの中にある
    func testPoses() {
        XCTAssertFalse(animal.run.isEmpty)
        XCTAssertEqual(animal.runPose(phase: 0), animal.runPose(phase: CGFloat(animal.run.count)))
        XCTAssertLessThan(Int(animal.crouchIndex), animal.run.count)
        XCTAssertFalse(animal.runBodyBounds.isEmpty)
        XCTAssertGreaterThan(animal.stride, 0)
    }

    /// 座る形は、トゲも鼻先も待機中の丸の内側に収まり、丸の底に着く
    func testSitFitsInTheRing() {
        let all = animal.shape(animal.sit, scale: large).fills.flatMap(points)
        for p in all { XCTAssertLessThanOrEqual(hypot(p.x, p.y), animal.ringInner + 0.01) }
        XCTAssertGreaterThan(all.map { hypot($0.x, $0.y) }.max()!, animal.ringInner - 0.5)
    }

    /// 丸まった形は丸の内側に収まる
    func testCurlFitsInTheRing() {
        for scale in [small, large] {
            for p in animal.shape(animal.curl, scale: scale).fills.flatMap(points) {
                XCTAssertLessThanOrEqual(hypot(p.x, p.y), animal.ringInner + 0.01)
            }
        }
    }

    /// 丸まった形だけが玉。つままれた形だけがぶら下がる
    func testPoseKinds() {
        XCTAssertGreaterThan(animal.curl[.ball], 0)
        XCTAssertEqual(animal.hold[.hang], 1)
        for pose in [animal.sit, animal.hold] + animal.run { XCTAssertEqual(pose[.ball], 0) }
        for pose in [animal.sit, animal.curl] + animal.run { XCTAssertEqual(pose[.hang], 0) }
    }

    /// つままれた形は縦長で、鼻先が上、足の先(道の終わり)は下
    func testHoldHangsNoseUp() {
        let bounds = animal.holdBounds
        XCTAssertGreaterThan(bounds.height, bounds.width)
        XCTAssertGreaterThan(animal.holdFeet.y, bounds.midY)
    }

    /// 走るときは、どのコマでも足が床に着く
    func testRunsOnTheFloor() {
        for i in 0..<(animal.run.count * 4) {
            let pose = animal.runPose(phase: CGFloat(i) / 4)
            XCTAssertEqual(box(animal.parts(pose, floor: .flat(5))).maxY, 5, accuracy: 0.05)
        }
    }

    /// 走るときは足が動く(コマごとに形が変わる)
    func testLegsMove() {
        XCTAssertNotEqual(animal.parts(animal.run[0], floor: .flat(0)), animal.parts(animal.run[3], floor: .flat(0)))
    }

    /// 場面の間(つままれる ↔ 座る、走る ↔ 丸まる)は、途中で形が大きく跳ばない
    func testBlendsWithoutJumps() {
        for (a, b) in [(animal.sit, animal.hold), (animal.run[Int(animal.crouchIndex)], animal.hold),
                       (animal.run[0], animal.curl), (animal.sit, animal.curl)] {
            var last = box(animal.parts(a, floor: .none))
            for i in 1...20 {
                let now = box(animal.parts(Animal.Pose.mix(a, b, CGFloat(i) / 20), floor: .none))
                XCTAssertLessThan(hypot(now.midX - last.midX, now.midY - last.midY), 2)
                XCTAssertLessThan(abs(now.width - last.width), 3)
                XCTAssertLessThan(abs(now.height - last.height), 3)
                last = now
            }
        }
    }

    /// 目・毛・耳(切り抜き)は、どれも体の上にある
    func testCutsLieOnTheBody() {
        for scale in [small, large] {
            for pose in [animal.sit, animal.hold, animal.curl] + animal.run {
                let shape = animal.shape(pose, floor: .none, scale: scale)
                XCTAssertFalse(shape.cuts.isEmpty)
                for cut in shape.cuts {
                    let b = cut.boundingBoxOfPath
                    XCTAssertTrue(shape.fills.contains { $0.contains(CGPoint(x: b.midX, y: b.midY)) })
                }
            }
        }
    }

    /// メニューバーの大きさでも目が見える(最初の切り抜きが目。座る・丸まるは座る目、走る・つままれるは走る目)
    func testEyesStayVisibleWhenSmall() {
        for pose in [animal.sit, animal.hold, animal.curl] + animal.run {
            let eye = animal.shape(pose, floor: .none, scale: small).cuts[0].boundingBoxOfPath
            let size: CGFloat = pose[.face] > 0 && pose[.ball] == 0 ? 1.8 : 1.3
            XCTAssertGreaterThanOrEqual(eye.width * small, size - 0.001)
            XCTAssertGreaterThanOrEqual(eye.height * small, size - 0.001)
        }
    }

    /// メニューバーの大きさでは、トゲを少なく大きくし、毛は内側の列を省き、耳の細い弧は描かない
    func testDetailFollowsSize() {
        let run = animal.run[0]
        let smallShape = animal.shape(run, floor: .none, scale: small)
        let largeShape = animal.shape(run, floor: .none, scale: large)
        XCTAssertLessThan(smallShape.fills.count, largeShape.fills.count)
        XCTAssertEqual(smallShape.cuts.count, 1 + 9)
        XCTAssertEqual(largeShape.cuts.count, 1 + 12 + 1)
    }

    /// 待機中は、横向きの形を大きくして丸から出す。目と鼻先は丸の内側に見える
    func testIdleShowsTheHeadInTheRing() {
        let tuning = animal.tuning
        XCTAssertGreaterThan(tuning.faceSize, 1)
        let seat = AnimalCarry.seat(animal, origin: .zero, base: 1, face: 1)
        let shape = animal.shape(animal.sit(face: 1), scale: seat.scale)
        let eye = shape.cuts[0].boundingBoxOfPath
        let eyeAt = CGPoint(x: seat.center.x + eye.midX * seat.scale, y: seat.center.y + eye.midY * seat.scale)
        XCTAssertLessThan(hypot(eyeAt.x, eyeAt.y), animal.ringInner - 1)
        let nose = shape.fills.flatMap(points).max { $0.x < $1.x }!
        let noseAt = CGPoint(x: seat.center.x + nose.x * seat.scale, y: seat.center.y + nose.y * seat.scale)
        XCTAssertLessThan(hypot(noseAt.x, noseAt.y), animal.ringInner)
    }
}
