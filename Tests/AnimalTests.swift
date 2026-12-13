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
