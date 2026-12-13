import AppKit
import SwiftUI
import XCTest
@testable import PullTimerMac

/// ペイウォールの見本で、引っ張る動きと戻る動きが 1 コマずつ少しずつ動いているか(一瞬で飛んでいないか)を、
/// 本物と同じ描き方(`DragOverlayFrame`)で 30 コマ/秒に描いて確かめる
@MainActor
final class PullAnimationTests: XCTestCase {
    private struct Sample {
        var t: Double
        var step: String
        /// 描かれた形の、下端と左端(根元の丸からどれだけ伸びたか)
        var bottom: CGFloat
        var left: CGFloat
    }

    func testPullAndReturnAreGradual() {
        for skin in [Skin.none, .cat] {
            let samples = record(skin: skin)
            let pulling = samples.filter { $0.step == "pull" }
            let returning = samples.filter { $0.step == "release" }
            let reach = (pulling.map(\.bottom).max() ?? 0) - (pulling.first?.bottom ?? 0)
            let jumps = zip(pulling, pulling.dropFirst()).map { abs($1.bottom - $0.bottom) + abs($1.left - $0.left) }
            let biggest = jumps.max() ?? 0
            print("PullAnimation \(skin): pull \(pulling.count) frames, reach \(Int(reach))px, biggest step \(String(format: "%.1f", biggest))px; return \(returning.count) frames")
            for sample in samples where Int(sample.t * 30) % 6 == 0 {
                print(String(format: "PullAnimation %@ t=%.2f %@ bottom=%.0f left=%.0f", "\(skin)", sample.t, sample.step, sample.bottom, sample.left))
            }
            // 引っ張る間: 2 秒以上かけて、大きく伸び、1 コマの動きは伸びた長さの 1 割未満
            XCTAssertGreaterThan(pulling.count, 60, "\(skin)")
            XCTAssertGreaterThan(reach, 40, "\(skin)")
            XCTAssertLessThan(biggest, reach * 0.1, "\(skin)")
            // 戻る間: 0.5 秒以上かけて戻る
            XCTAssertGreaterThan(returning.count, 15, "\(skin)")
        }
    }

    private func record(skin: Skin) -> [Sample] {
        let style = StatusIcon.Style(tuning: Tuning.shared, dark: true, water: Water.colors(preset: 0))
        let model = ProPreviewModel()
        let layout = model.layout(skin: skin, style: style, breakSeconds: 300, secondsStyle: .underHour, width: 332)
        let base = Date()
        var samples: [Sample] = []
        for frameIndex in 0..<(30 * 8) {
            let t = Double(frameIndex) / 30
            let now = base.addingTimeInterval(t)
            let frame = model.frame(at: now, skin: skin, style: style, breakColors: Water.colors(preset: 3), breakEnabled: false,
                                    breakSeconds: 300, secondsStyle: .underHour, layout: layout, reduceMotion: false)
            guard let caption = frame.caption, caption == .pull || caption == .release else { continue }
            guard let box = drawnBox(model: model.drag, date: model.overlayTime(now), size: layout.canvas) else { continue }
            samples.append(Sample(t: t, step: caption == .pull ? "pull" : "release", bottom: box.maxY, left: box.minX))
        }
        return samples
    }

    /// 1 コマを 2 倍で描いて、透明でない所の範囲を返す(左上原点、px)
    private func drawnBox(model: DragModel, date: Date, size: CGSize) -> CGRect? {
        let renderer = ImageRenderer(content: DragOverlayFrame(model: model, date: date, showsLabel: false)
            .frame(width: size.width, height: size.height))
        renderer.scale = 2
        guard let image = renderer.cgImage else { return nil }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var minX = width, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 40 {
                minX = min(minX, x)
                maxY = max(maxY, y)
            }
        }
        guard maxY >= 0 else { return nil }
        // 並びの最初の行が絵の上端
        return CGRect(x: CGFloat(minX), y: 0, width: 1, height: CGFloat(maxY + 1))
    }
}

/// 画面に出したときに、引っ張る形が毎コマ少しずつ伸びるか。本物と同じく窓に出して時間を進め、
/// コマごとに画面の絵を写して、水の色の点の数がどう増えるかを見る
@MainActor
final class LivePreviewTests: XCTestCase {
    func testLivePullGrowsOverManyFrames() {
        let suite = "LivePreviewTests"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults, pro: Pro(defaults: defaults, purchased: true))
        preferences.breakEnabled = false
        print("LivePreview reduceMotion(system) \(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)")
        // 走らせる Mac の「視差効果を減らす」によらず、動く見本を確かめる
        let host = NSHostingView(rootView: ProPreview(preferences: preferences, secondsStyle: .underHour, width: 332,
                                                     margin: 0, darkMenuBar: true)
            .environment(\.accessibilityReduceMotion, false))
        host.frame = NSRect(x: 0, y: 0, width: 332, height: 260)
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 332, height: 260), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        var counts: [(t: Double, water: Int)] = []
        let start = Date()
        while Date().timeIntervalSince(start) < 4.6 {
            RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 30))
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            counts.append((Date().timeIntervalSince(start), waterPixels(rep)))
        }
        let pulling = counts.filter { $0.t > 0.9 && $0.t < 3.8 }
        let distinct = Set(pulling.map(\.water)).count
        print("LivePreview frames \(counts.count), distinct water sizes while pulling \(distinct)")
        for sample in counts where sample.water > 0 || Int(sample.t * 10) % 5 == 0 {
            print(String(format: "LivePreview t=%.2f water=%d", sample.t, sample.water))
        }
        // 引っ張る 2.8 秒の間に、形の大きさが何段階にも変わる(一瞬で伸びていない)
        XCTAssertGreaterThan(distinct, 20)
    }

    /// 水の色(青み)の点の数
    private func waterPixels(_ rep: NSBitmapImageRep) -> Int {
        var count = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.5 else { continue }
                if color.blueComponent > color.redComponent + 0.15 { count += 1 }
            }
        }
        return count
    }
}
