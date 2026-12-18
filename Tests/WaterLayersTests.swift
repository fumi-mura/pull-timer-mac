import AppKit
import XCTest
@testable import PullTimerMac

/// タイマーがいくつあっても、カプセルの水は一番早く終わるタイマーの波だけを見せる
final class WaterLayersTests: XCTestCase {
    private func pixels(layers: Int) -> [UInt8] {
        let style = StatusIcon.Style(diameter: 20, fontSize: 11, dark: true, whiteRim: false)
        let running = StatusIcon.Running(text: "", level: 0.5, layers: layers)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 120 * 4, bitsPerPixel: 32)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.cgContext.scaleBy(x: 2, y: 2)
        StatusIcon.drawWater(running, wave: .still, in: CGRect(x: 2, y: 2, width: 56, height: 16), style: style)
        NSGraphicsContext.restoreGraphicsState()
        return Array(UnsafeBufferPointer(start: rep.bitmapData!, count: 120 * 40 * 4))
    }

    func testOnlyTheSoonestWaveShows() {
        let one = pixels(layers: 1)
        XCTAssertTrue(one.contains { $0 > 0 })
        XCTAssertEqual(pixels(layers: 2), one)
        XCTAssertEqual(pixels(layers: 3), one)
    }
}
