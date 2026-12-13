import XCTest
@testable import PullTimerMac

final class FinishedCleanupTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testCutoffIsTodayAtThreeAfterThree() {
        XCTAssertEqual(FinishedCleanup.cutoff(before: date(12, 15), calendar: calendar), date(12, 3))
    }

    func testCutoffIsYesterdayAtThreeBeforeThree() {
        XCTAssertEqual(FinishedCleanup.cutoff(before: date(12, 1, 30), calendar: calendar), date(11, 3))
    }

    func testLateNightTimerSurvivesMidnight() {
        // 23:50 に終わったタイマーは、0:30 にはまだ残っている
        XCTAssertTrue(FinishedCleanup.shouldKeep(finishedAt: date(11, 23, 50), now: date(12, 0, 30), calendar: calendar))
    }

    func testMidnightSettingClearsAtMidnight() {
        XCTAssertEqual(FinishedCleanup.cutoff(before: date(12, 15), hour: 0, calendar: calendar), date(12, 0))
        XCTAssertFalse(FinishedCleanup.shouldKeep(finishedAt: date(11, 23, 50), now: date(12, 0, 30), hour: 0, calendar: calendar))
    }

    func testTimerIsClearedAtThree() {
        XCTAssertFalse(FinishedCleanup.shouldKeep(finishedAt: date(11, 23, 50), now: date(12, 3, 1), calendar: calendar))
    }
}
