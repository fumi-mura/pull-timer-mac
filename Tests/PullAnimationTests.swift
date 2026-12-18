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
            // 引っ張る間: 1 秒以上かけて(止まっている間も含む)、大きく伸び、1 コマの動きは伸びた長さの 3.5 割未満
            XCTAssertGreaterThan(pulling.count, 30, "\(skin)")
            XCTAssertGreaterThan(reach, 40, "\(skin)")
            XCTAssertLessThan(biggest, reach * 0.35, "\(skin)")
            // 戻る間: 0.3 秒以上かけて戻る
            XCTAssertGreaterThan(returning.count, 9, "\(skin)")
        }
    }

    private func record(skin: Skin) -> [Sample] {
        let style = StatusIcon.Style(tuning: Tuning.shared, dark: true, water: Water.standardColors)
        let model = ProPreviewModel()
        let layout = model.layout(skin: skin, style: style, breakSeconds: 300, secondsStyle: .underHour, width: 332)
        let base = Date()
        var samples: [Sample] = []
        for frameIndex in 0..<(30 * 8) {
            let t = Double(frameIndex) / 30
            let now = base.addingTimeInterval(t)
            let frame = model.frame(at: now, skin: skin, style: style, breakColors: Water.colors(builtIn: 3), breakEnabled: false,
                                    breakSeconds: 300, secondsStyle: .underHour, layout: layout, reduceMotion: false)
            guard let caption = frame.caption, caption == .pull || caption == .release else { continue }
            guard let box = drawnBox(model: model.drag, date: model.overlayTime(now), size: layout.canvas) else { continue }
            samples.append(Sample(t: t, step: caption == .pull ? "pull" : "release", bottom: box.maxY, left: box.minX))
        }
        return samples
    }

    /// 1 コマを 2 倍で描いて、透明でない所の範囲を返す(左上原点、px)
    private func drawnBox(model: DragModel, date: Date, size: CGSize) -> CGRect? {
        let renderer = ImageRenderer(content: DragOverlayFrame(model: model, date: date, label: nil)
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
                                                     margin: 0, darkMenuBar: true, reduceMotionOverride: false))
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
        let pulling = counts.filter { $0.t > 0.9 && $0.t < 1.8 }
        let distinct = Set(pulling.map(\.water)).count
        print("LivePreview frames \(counts.count), distinct water sizes while pulling \(distinct)")
        for sample in counts where sample.water > 0 || Int(sample.t * 10) % 5 == 0 {
            print(String(format: "LivePreview t=%.2f water=%d", sample.t, sample.water))
        }
        // 引っ張る 0.8 秒の間に、形の大きさが何段階にも変わる(一瞬で伸びていない)
        XCTAssertGreaterThan(distinct, 4)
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

/// タイマーが始まるとき、猫が器に入ってからメニューバーに入れ替わるまで、器の外に出ない(本物の描き方でコマごとに測る)
@MainActor
final class AnimalLandingTests: XCTestCase {
    func testStaysInsideTheRingUntilTheIconTakesOver() {
        let animal = Animal.cat
        let canvas = CGSize(width: 300, height: 220)
        let origin = CGPoint(x: 150, y: 20)
        let style = StatusIcon.Style(diameter: 18, fontSize: 10, dark: true, whiteRim: false)
        let radius = style.diameter / 2
        let metrics = StatusIcon.ringMetrics(radius: radius)
        let landing = min(0, style.diameter - StatusIcon.animalRevealKeep(animal, style: style))
        for (dx, dy) in [(70.0, 60.0), (-70.0, 60.0), (5.0, 90.0)] as [(CGFloat, CGFloat)] {
            let model = DragModel()
            let base = Date()
            model.reset(origin: origin, radius: radius, colors: Water.standardColors, animal: animal, ink: .white,
                        trailColor: .systemBlue, canvas: canvas, maxDistance: 400)
            for i in 1...20 {
                let f = CGFloat(i) / 20
                model.move(to: CGPoint(x: origin.x + dx * f, y: origin.y + dy * f), at: base.addingTimeInterval(Double(i) * 0.03))
            }
            let release = base.addingTimeInterval(0.8)
            let settle = model.letGo(landing: landing, reduceMotion: false, at: release)
            // 飛び込みの終わり 3 割から(器の縁を越えたあと)。器は着地で弾むので、その時の縁の外側と比べる。
            // 器は角丸の四角なので、縁の外側の四角(角の丸みも同じ)からはみ出した長さを測る
            guard let back = model.animalReturn else { return XCTFail("does not run back") }
            var t = Double(model.impactTime - back.hop * 0.3)
            while t < settle {
                let date = release.addingTimeInterval(t)
                let wobble = 1 + (model.shape(at: date).stretch - 1) * 0.3
                let edge = (metrics.ring - metrics.line / 2) * max(1, wobble) + metrics.line / 2
                let rim = CGRect(x: -edge, y: -edge, width: edge * 2, height: edge * 2)
                let corner = StatusIcon.containerRadius(rim, diameter: style.diameter * max(1, wobble), corner: Tuning.shared.iconCorner)
                let outside = overshoot(model: model, date: date, canvas: canvas, origin: origin, edge: edge, corner: corner)
                XCTAssertLessThanOrEqual(outside, 0.3, "pull (\(dx), \(dy)) t = \(t)")
                t += 1.0 / 30
            }
        }
    }

    /// 描かれた点が、器の中心に置いた角丸の四角(半分の幅 edge、角の半径 corner)からはみ出した一番長い長さ(pt)
    private func overshoot(model: DragModel, date: Date, canvas: CGSize, origin: CGPoint, edge: CGFloat, corner: CGFloat) -> CGFloat {
        let scale: CGFloat = 4
        let renderer = ImageRenderer(content: DragOverlayFrame(model: model, date: date, label: nil)
            .frame(width: canvas.width, height: canvas.height))
        renderer.scale = scale
        guard let image = renderer.cgImage else { return .infinity }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .infinity }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var far: CGFloat = -.infinity
        for y in 0..<h {
            for x in 0..<w where pixels[(y * w + x) * 4 + 3] > 60 {
                let qx = abs((CGFloat(x) + 0.5) / scale - origin.x) - (edge - corner)
                let qy = abs((CGFloat(y) + 0.5) / scale - origin.y) - (edge - corner)
                far = max(far, hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - corner)
            }
        }
        return far
    }
}
