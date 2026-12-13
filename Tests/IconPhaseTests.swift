import XCTest
@testable import PullTimerMac

/// メニューバーに何を出すかの決め方。スキン(水・動物)によらずここで決まる
final class IconPhaseTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 1000)
    private let first = StatusIcon.Running(text: "5:00", level: 1, layers: 1)
    private let second = StatusIcon.Running(text: "9:00", level: 0.5, layers: 1)
    private let breakNext = StatusIcon.Running(text: "5:00", level: 1, layers: 2)

    private func finish(ago seconds: TimeInterval) -> (start: Date, width: CGFloat, level: CGFloat) {
        (now.addingTimeInterval(-seconds), 40, 0.2)
    }

    func testIdleAndRunning() {
        XCTAssertEqual(IconPhase.decide(now: now, running: nil, finish: nil, countdownStart: nil, countdownNext: nil), .idle)
        XCTAssertEqual(IconPhase.decide(now: now, running: first, finish: nil, countdownStart: nil, countdownNext: nil),
                       .running(first))
    }

    /// 終わる動きの間は、ほかのタイマーが動いていても終わったタイマーのまま(2 個目を先に見せない)
    func testFinishingHidesOtherTimers() {
        let phase = IconPhase.decide(now: now, running: second, finish: finish(ago: 0.5), countdownStart: nil, countdownNext: nil)
        XCTAssertEqual(phase, .finishing(t: 0.5, width: 40, level: 0.2, next: .running(second)))
    }

    func testFinishingWithNothingLeftReturnsToIdle() {
        let phase = IconPhase.decide(now: now, running: nil, finish: finish(ago: 1.5), countdownStart: nil, countdownNext: nil)
        XCTAssertEqual(phase, .finishing(t: 1.5, width: 40, level: 0.2, next: .idle))
    }

    /// 休憩を待つなら、弾けたあとはカウントダウン。弾け終わるまでは終わる動きで、次の表示はカウントダウン
    func testCountdownFollowsFinish() {
        let countdownStart = now.addingTimeInterval(0.8)
        let before = IconPhase.decide(now: now, running: second, finish: finish(ago: 0.5),
                                      countdownStart: countdownStart, countdownNext: breakNext)
        XCTAssertEqual(before, .finishing(t: 0.5, width: 40, level: 0.2, next: .countdown(breakNext)))

        let after = IconPhase.decide(now: now.addingTimeInterval(1), running: second, finish: finish(ago: 0.5),
                                     countdownStart: countdownStart, countdownNext: breakNext)
        guard case .countdown(let t, let next) = after else { return XCTFail("\(after)") }
        XCTAssertEqual(t, 0.2, accuracy: 0.0001)
        XCTAssertEqual(next, breakNext)
    }

    /// 終わる動きが済んだら、もとの表示に戻る
    func testFinishEnds() {
        let phase = IconPhase.decide(now: now, running: second, finish: finish(ago: StatusIcon.finishDuration + 0.1),
                                     countdownStart: nil, countdownNext: nil)
        XCTAssertEqual(phase, .running(second))
    }
}
