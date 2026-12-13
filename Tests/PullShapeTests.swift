import XCTest
@testable import PullTimerMac

final class PullShapeTests: XCTestCase {
    private func geometry(_ d: CGFloat) -> PullGeometry {
        PullGeometry(distance: d, rootRadius: 7, tipRadius: 7, neckWidth: 3.5, fillet: 10)
    }

    func testRestIsOneCircle() {
        let parts = geometry(0).localParts()
        XCTAssertEqual(parts.count, 1)
        guard case .circle(let center, let radius) = parts[0] else { return XCTFail() }
        XCTAssertEqual(center, .zero)
        XCTAssertEqual(radius, 7)
    }

    /// 輪郭はとぎれず(隣り合う点が近い)、根元の後ろから先の丸の前までに収まる。
    func testOutlineIsContinuous() {
        for d in stride(from: CGFloat(1), through: 800, by: 3) {
            for part in geometry(d).localParts() {
                guard case .outline(let points) = part else { continue }
                for (a, b) in zip(points, points.dropFirst() + [points[0]]) {
                    // 首のまっすぐな線(同じ高さの 2 点)は長くてよい
                    if abs(a.y - b.y) < 0.001 { continue }
                    XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 4, "gap at d=\(d)")
                }
                for p in points {
                    XCTAssertGreaterThanOrEqual(p.x, -7.01, "d=\(d)")
                    XCTAssertLessThanOrEqual(p.x, d + 7.01, "d=\(d)")
                    XCTAssertLessThanOrEqual(abs(p.y), 7.01, "d=\(d)")
                }
            }
        }
    }

    /// 遠くまで引っ張ると、真ん中は首の太さでまっすぐになる。
    func testLongPullHasStraightNeck() {
        let d: CGFloat = 300
        guard case .outline(let points) = geometry(d).localParts().first else { return XCTFail() }
        let neck = zip(points, points.dropFirst()).filter { a, b in
            abs(abs(a.y) - 1.75) < 0.01 && abs(abs(b.y) - 1.75) < 0.01
                && min(a.x, b.x) < d / 2 && max(a.x, b.x) > d / 2
        }
        XCTAssertEqual(neck.count, 2)
    }
}
