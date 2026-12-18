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

/// 根元はメニューバーのアイコンと同じ角丸の四角から始まり、引くと丸くなる(戻ると角丸に戻る)
final class PullRootCornerTests: XCTestCase {
    private func shape(distance: CGFloat, angle: CGFloat, corner: CGFloat?) -> PullShape {
        PullShape(origin: .zero, angle: angle, distance: distance, rootRadius: 10, tipRadius: 7, neckWidth: 3.5, fillet: 10,
                  rootCorner: corner)
    }

    func testCornerRoundsAsThePullGrows() {
        XCTAssertEqual(PullShape.rootCorner(distance: 0, rootRadius: 10, corner: 0.25), 5, accuracy: 0.001)
        XCTAssertEqual(PullShape.rootCorner(distance: 8, rootRadius: 10, corner: 0.25), 10, accuracy: 0.001)
        XCTAssertEqual(PullShape.rootCorner(distance: 100, rootRadius: 10, corner: 0.25), 10, accuracy: 0.001)
        XCTAssertEqual(PullShape.rootCorner(distance: 0, rootRadius: 10, corner: 0.5), 10, accuracy: 0.001)
        var last: CGFloat = 0
        for d in stride(from: CGFloat(0), through: 10, by: 0.25) {
            let r = PullShape.rootCorner(distance: d, rootRadius: 10, corner: 0.25)
            XCTAssertGreaterThanOrEqual(r, last)
            last = r
        }
    }

    /// 角丸の根元は、引く向きに関係なく、アイコンと同じ向き(傾かない四角)
    func testRestingRootIsTheIconShape() {
        for angle in [0, 0.7, 2.4] as [CGFloat] {
            let path = shape(distance: 0, angle: angle, corner: 5).path(in: .zero)
            XCTAssertTrue(path.contains(CGPoint(x: 8.5, y: 8.5)), "angle \(angle)")
            XCTAssertTrue(path.contains(CGPoint(x: -8.5, y: -8.5)), "angle \(angle)")
            XCTAssertFalse(path.contains(CGPoint(x: 9.9, y: 9.9)), "angle \(angle)")
            XCTAssertFalse(path.contains(CGPoint(x: 10.5, y: 0)), "angle \(angle)")
        }
    }

    /// 引き始めも、根元は渡した角の丸みで描く。丸(角の半径が根元の半径)なら角は出ない
    func testPulledRootFollowsTheCorner() {
        XCTAssertTrue(shape(distance: 3, angle: .pi, corner: 5).path(in: .zero).contains(CGPoint(x: 8.5, y: 8.5)))
        XCTAssertFalse(shape(distance: 3, angle: .pi, corner: 10).path(in: .zero).contains(CGPoint(x: 8.5, y: 8.5)))
        XCTAssertFalse(shape(distance: 3, angle: .pi, corner: nil).path(in: .zero).contains(CGPoint(x: 8.5, y: 8.5)))
    }
}
