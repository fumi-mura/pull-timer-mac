import XCTest

final class TimeMappingTests: XCTestCase {
    func testRangeIsTenSecondsToTwelveHours() {
        XCTAssertEqual(TimeMapping.seconds(progress: 0), 10)
        XCTAssertEqual(TimeMapping.seconds(progress: 1), 12 * 3600)
        XCTAssertEqual(TimeMapping.seconds(progress: -1), 10)
        XCTAssertEqual(TimeMapping.seconds(progress: 2), 12 * 3600)
    }

    func testLongerTimesSnapToLargerUnits() {
        XCTAssertEqual(TimeMapping.snap(47), 47)
        XCTAssertEqual(TimeMapping.snap(127), 130)
        XCTAssertEqual(TimeMapping.snap(1530), 1560)
        XCTAssertEqual(TimeMapping.snap(5000), 5100)
        XCTAssertEqual(TimeMapping.snap(20000), 19800)
    }

    func testTimeNeverDecreasesAsDistanceGrows() {
        var last = 0
        for i in 0...2000 {
            let seconds = TimeMapping.seconds(progress: Double(i) / 2000)
            XCTAssertGreaterThanOrEqual(seconds, last, "progress \(Double(i) / 2000)")
            last = seconds
        }
    }
}
