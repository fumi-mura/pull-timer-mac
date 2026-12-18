import XCTest
@testable import PullTimerMac

/// 器(待機中の丸・カプセル)の角の丸み。角の半径は器の直径に対する割合で決め、縁の内側の水は縁と同じ中心の角にする
final class IconCornerTests: XCTestCase {
    private let d: CGFloat = 20

    func testHalfIsTheRoundShape() {
        for rect in [CGRect(x: 0, y: 0, width: 20, height: 20), CGRect(x: 0, y: 0, width: 68, height: 20),
                     CGRect(x: 0, y: 0, width: 64.5, height: 16.5)] {
            XCTAssertEqual(StatusIcon.containerRadius(rect, diameter: d, corner: 0.5), rect.height / 2, accuracy: 0.001)
        }
    }

    func testInnerCornersShareTheRimCenter() {
        let outer = StatusIcon.containerRadius(CGRect(x: 0, y: 0, width: 68, height: 20), diameter: d, corner: 0.3)
        let inner = StatusIcon.containerRadius(CGRect(x: 1.75, y: 1.75, width: 64.5, height: 16.5), diameter: d, corner: 0.3)
        XCTAssertEqual(outer, 6, accuracy: 0.001)
        XCTAssertEqual(inner, 6 - 1.75, accuracy: 0.001)
    }

    func testSquareAndNarrowRectsStayValid() {
        XCTAssertEqual(StatusIcon.containerRadius(CGRect(x: 0, y: 0, width: 16, height: 16), diameter: d, corner: 0), 0)
        XCTAssertEqual(StatusIcon.containerRadius(CGRect(x: 0, y: 0, width: 6, height: 20), diameter: d, corner: 0.5), 3, accuracy: 0.001)
    }

    func testTheTuningStartsWithRoundedCorners() {
        XCTAssertEqual(Tuning().iconCorner, 0.25)
        XCTAssertEqual(StatusIcon.Style(tuning: Tuning(), dark: true, water: Water.standardColors).corner, 0.25)
    }
}
