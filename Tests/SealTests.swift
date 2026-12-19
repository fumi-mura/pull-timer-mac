import XCTest
@testable import PullTimerMac

/// アザラシ(座る形は正面、走る・つままれる・丸まる形は横向き。`SealFigure`)
final class SealTests: XCTestCase {
    private let animal = Animal.seal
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

    private func center(_ path: CGPath) -> CGPoint {
        let b = path.boundingBoxOfPath
        return CGPoint(x: b.midX, y: b.midY)
    }

    func testIsAnAnimalSkin() {
        XCTAssertEqual(Skin.seal.animal?.skin, .seal)
        XCTAssertTrue(Skin.animals.contains(.seal))
        XCTAssertNotNil(Tuning().skins[.seal])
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

    /// 正面は顔が左右対称で、尾びれが右から出る。横向きは目が前(右)にあり、尾は後ろ(左)へ長く伸びる
    func testFrontFacesUsAndSideFacesRight() {
        let front = animal.shape(animal.sit, floor: .none, scale: large)
        let eyes = front.cuts.prefix(2).map(center)
        XCTAssertEqual(eyes[0].y, eyes[1].y, accuracy: 0.01)
        let middle = (eyes[0].x + eyes[1].x) / 2
        let body = box(front.fills)
        XCTAssertGreaterThan(body.maxX - middle, middle - body.minX)
        for pose in animal.run {
            let side = animal.shape(pose, floor: .none, scale: large)
            let b = box(side.fills)
            let eye = center(side.cuts[0])
            XCTAssertGreaterThan(eye.x, b.midX + b.width * 0.25)
            XCTAssertGreaterThan(b.width, b.height * 2)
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

    /// つままれた形は縦長で、尾の先(道の終わり)は下
    func testHoldHangs() {
        let bounds = animal.holdBounds
        XCTAssertGreaterThan(bounds.height, bounds.width)
        XCTAssertGreaterThan(animal.holdFeet.y, bounds.midY)
    }

    /// 走るときは、どのコマでも体か前びれが床に着く
    func testRunsOnTheFloor() {
        for i in 0..<(animal.run.count * 4) {
            let pose = animal.runPose(phase: CGFloat(i) / 4)
            XCTAssertEqual(box(animal.parts(pose, floor: .flat(5))).maxY, 5, accuracy: 0.05)
        }
    }

    /// 進むときは前びれと体が動く(前半と後半で形が変わる)
    func testFlipperAndBodyMove() {
        let half = animal.run.count / 2
        XCTAssertNotEqual(animal.parts(animal.run[0], floor: .flat(0)), animal.parts(animal.run[half], floor: .flat(0)))
        XCTAssertNotEqual(box(animal.parts(animal.run[1], floor: .flat(0))).height,
                          box(animal.parts(animal.run[half + 1], floor: .flat(0))).height)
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

    /// 切り抜き(目・ひげ・線)は、どれも体の上にある
    func testCutsLieOnTheBody() {
        for scale in [small, large] {
            for pose in [animal.sit, animal.hold, animal.curl] + animal.run {
                let shape = animal.shape(pose, floor: .none, scale: scale)
                XCTAssertFalse(shape.cuts.isEmpty)
                for cut in shape.cuts {
                    let inside = points(cut).filter { p in shape.fills.contains { $0.contains(p) } }
                    XCTAssertFalse(inside.isEmpty)
                }
            }
        }
    }

    /// メニューバーの大きさでも目が見える。目は最初の切り抜き(正面は最初の 2 つ)。
    /// 走る・つままれるは走る目、座る・玉は座る目の大きさで止める
    func testEyesStayVisibleWhenSmall() {
        let tuning = animal.tuning
        for pose in [animal.sit, animal.hold, animal.curl] + animal.run {
            let sitting = pose[.face] == 0 || pose[.ball] > 0
            let width = sitting ? tuning.sitEyeWidth : tuning.runEyeWidth
            let height = sitting ? tuning.sitEyeHeight : tuning.runEyeHeight
            let shape = animal.shape(pose, floor: .none, scale: small)
            for eye in shape.cuts.prefix(pose[.face] == 0 ? 2 : 1).map(\.boundingBoxOfPath) {
                XCTAssertGreaterThanOrEqual(eye.width * small, width - 0.001)
                XCTAssertGreaterThanOrEqual(eye.height * small, height - 0.001)
            }
        }
    }

    /// メニューバーの大きさでは顔の細かい所(鼻・口・模様)を省く
    func testSmallLeavesOutTheDetails() {
        for pose in [animal.sit, animal.run[0]] {
            XCTAssertLessThan(animal.shape(pose, floor: .none, scale: small).cuts.count,
                              animal.shape(pose, floor: .none, scale: large).cuts.count)
        }
    }

    /// 待機中は正面の上半身のアップ: 目は丸の上半分に見え、尾びれの一部が丸の右の内側に見える
    func testIdleShowsTheFaceAndTailInTheRing() {
        XCTAssertGreaterThan(animal.tuning.faceSize, 1)
        let seat = AnimalCarry.seat(animal, origin: .zero, base: 1, face: 1)
        func placed(_ p: CGPoint) -> CGPoint {
            CGPoint(x: seat.center.x + p.x * seat.scale, y: seat.center.y + p.y * seat.scale)
        }
        let shape = animal.shape(animal.sit(face: 1), scale: seat.scale)
        for eye in shape.cuts.prefix(2).map(center) {
            let at = placed(eye)
            XCTAssertLessThan(hypot(at.x, at.y), animal.ringInner - 1)
            XCTAssertLessThan(at.y, 0)
        }
        let visible = shape.fills.flatMap(points).map(placed).filter { hypot($0.x, $0.y) < animal.ringInner }
        XCTAssertTrue(visible.contains { $0.x > animal.ringInner * 0.6 && $0.y < 0 })
    }
}
