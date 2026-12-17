import XCTest
@testable import PullTimerMac

/// ペンギン(座る形は正面、走る・つままれる・丸まる形は横向き。`PenguinFigure`)
final class PenguinTests: XCTestCase {
    private let animal = Animal.penguin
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
        XCTAssertEqual(Skin.penguin.animal?.skin, .penguin)
        XCTAssertTrue(Skin.animals.contains(.penguin))
        XCTAssertNotNil(Tuning().skins[.penguin])
    }

    /// 走りは 1 周で元に戻り、走り出す形は走りの中にある
    func testPoses() {
        XCTAssertFalse(animal.run.isEmpty)
        XCTAssertEqual(animal.runPose(phase: 0), animal.runPose(phase: CGFloat(animal.run.count)))
        XCTAssertLessThan(Int(animal.crouchIndex), animal.run.count)
        XCTAssertFalse(animal.runBodyBounds.isEmpty)
        XCTAssertGreaterThan(animal.stride, 0)
    }

    /// 座る形は正面(face 0)、ほかは横向き(face 1)。丸まった形だけが玉で、つままれた形だけがぶら下がる
    func testPoseKinds() {
        XCTAssertEqual(animal.sit[.face], 0)
        for pose in [animal.hold, animal.curl] + animal.run { XCTAssertEqual(pose[.face], 1) }
        XCTAssertGreaterThan(animal.curl[.ball], 0)
        XCTAssertEqual(animal.hold[.hang], 1)
        for pose in [animal.sit, animal.hold] + animal.run { XCTAssertEqual(pose[.ball], 0) }
        for pose in [animal.sit, animal.curl] + animal.run { XCTAssertEqual(pose[.hang], 0) }
    }

    /// 正面は左右対称。横向きはくちばしが右(前)へ出る
    func testFrontIsSymmetricAndSideFacesRight() {
        let front = box(animal.parts(animal.sit, floor: .none))
        XCTAssertEqual(front.minX, -front.maxX, accuracy: 0.05)
        for pose in [animal.hold, animal.run[0]] {
            let side = box(animal.parts(pose, floor: .none))
            XCTAssertGreaterThan(side.maxX, -side.minX)
        }
    }

    /// 座る形は待機中の丸の内側に収まり、丸の底に着く
    func testSitFitsInTheRing() {
        for scale in [small, large] {
            let all = animal.shape(animal.sit, scale: scale).fills.flatMap(points)
            for p in all { XCTAssertLessThanOrEqual(hypot(p.x, p.y), animal.ringInner + 0.01) }
            XCTAssertGreaterThan(all.map { hypot($0.x, $0.y) }.max()!, animal.ringInner - 0.5)
        }
    }

    /// 丸まった形は丸の内側に収まる
    func testCurlFitsInTheRing() {
        for scale in [small, large] {
            for p in animal.shape(animal.curl, scale: scale).fills.flatMap(points) {
                XCTAssertLessThanOrEqual(hypot(p.x, p.y), animal.ringInner + 0.01)
            }
        }
    }

    /// つままれた形は縦長で、足の先(道の終わり)は下
    func testHoldHangs() {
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

    /// 走るときは足とひれが動く(コマごとに形が変わる)
    func testLegsMove() {
        XCTAssertNotEqual(animal.parts(animal.run[0], floor: .flat(0)), animal.parts(animal.run[3], floor: .flat(0)))
    }

    /// 正面と横向きの間は振り向く: 途中でいちばん細くなり、そこで入れ替わる
    func testTurnsThroughANarrowShape() {
        let front = box(animal.parts(animal.sit, floor: .none)).width
        let side = box(animal.parts(animal.hold, floor: .none)).width
        let mid = box(animal.parts(Animal.Pose.mix(animal.sit, animal.hold, 0.5), floor: .none)).width
        XCTAssertLessThan(mid, min(front, side) * 0.5)
    }

    /// 場面の間(振り向く・つままれる ↔ 座る、走る ↔ 丸まる、走る → 座る)は、途中で形が大きく跳ばない
    func testBlendsWithoutJumps() {
        for (a, b) in [(animal.sit, animal.hold), (animal.run[Int(animal.crouchIndex)], animal.hold),
                       (animal.run[0], animal.curl), (animal.sit, animal.curl), (animal.run[0], animal.sit)] {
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

    /// 切り抜き(目・お腹・顔)は、どれも体の上にある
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

    /// 横向きでは、手前のひれはお腹の白の上に塗られる(お腹の切り抜きに、ひれの所は含まれない)
    func testFlipperLiesOverTheBelly() {
        for pose in animal.run {
            let shape = animal.shape(pose, floor: .none, scale: large)
            let flipper = PenguinFigure.nearFlipperMiddle(pose)
            XCTAssertTrue(shape.fills.contains { $0.contains(flipper) })
            XCTAssertFalse(shape.cuts.contains { $0.contains(flipper) })
        }
    }

    /// メニューバーの大きさでも目が見える。横向きは最初の切り抜きが目(走る・つままれるは走る目、玉は座る目)。
    /// 正面の目は、抜いた顔の中に塗る最後の 2 つの部品
    func testEyesStayVisibleWhenSmall() {
        for pose in [animal.hold, animal.curl] + animal.run {
            let eye = animal.shape(pose, floor: .none, scale: small).cuts[0].boundingBoxOfPath
            let size: CGFloat = pose[.ball] == 0 ? 1.8 : 1.3
            XCTAssertGreaterThanOrEqual(eye.width * small, size - 0.001)
            XCTAssertGreaterThanOrEqual(eye.height * small, size - 0.001)
        }
        let fills = animal.shape(animal.sit, floor: .none, scale: small).fills
        for eye in fills.suffix(2).map(\.boundingBoxOfPath) {
            XCTAssertGreaterThanOrEqual(eye.width * small, 1.3 - 0.001)
            XCTAssertGreaterThanOrEqual(eye.height * small, 1.3 - 0.001)
        }
    }

    /// 待機中は正面のアップ: 首が丸の真ん中に来て、頭は丸の内側にぎりぎり収まる。目は丸の内側に見える
    func testIdleShowsTheHeadInTheRing() {
        XCTAssertGreaterThan(animal.tuning.faceSize, 1)
        let seat = AnimalCarry.seat(animal, origin: .zero, base: 1, face: 1)
        func placed(_ p: CGPoint) -> CGPoint {
            CGPoint(x: seat.center.x + p.x * seat.scale, y: seat.center.y + p.y * seat.scale)
        }
        let neck = placed(animal.sitHead.center)
        XCTAssertLessThan(hypot(neck.x, neck.y), 0.3)
        let shape = animal.shape(animal.sit(face: 1), scale: seat.scale)
        let top = placed(shape.fills.flatMap(points).min { $0.y < $1.y }!)
        XCTAssertLessThanOrEqual(hypot(top.x, top.y), animal.ringInner)
        XCTAssertGreaterThan(hypot(top.x, top.y), animal.ringInner - 0.6)
        for eye in shape.fills.suffix(2).map(\.boundingBoxOfPath) {
            let at = placed(CGPoint(x: eye.midX, y: eye.midY))
            XCTAssertLessThan(hypot(at.x, at.y), animal.ringInner - 1)
        }
    }
}
