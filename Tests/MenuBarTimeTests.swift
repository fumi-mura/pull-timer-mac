import XCTest
@testable import PullTimerMac

final class MenuBarTimeTests: XCTestCase {
    func testUnderHour() {
        XCTAssertEqual(MenuBarTime.text(45, style: .underHour), "0:45")
        XCTAssertEqual(MenuBarTime.text(3599, style: .underHour), "59:59")
        XCTAssertEqual(MenuBarTime.text(3600, style: .underHour), "1h 0m")
        XCTAssertEqual(MenuBarTime.text(3601, style: .underHour), "1h 1m")
        XCTAssertEqual(MenuBarTime.text(43200, style: .underHour), "12h 0m")
    }

    func testUnderMinute() {
        XCTAssertEqual(MenuBarTime.text(45, style: .underMinute), "45s")
        XCTAssertEqual(MenuBarTime.text(60, style: .underMinute), "1m")
        XCTAssertEqual(MenuBarTime.text(61, style: .underMinute), "2m")
        XCTAssertEqual(MenuBarTime.text(3599, style: .underMinute), "1h 0m")
        XCTAssertEqual(MenuBarTime.text(5400, style: .underMinute), "1h 30m")
    }
}
