import AppKit
import SwiftUI

/// タイマーが終わってメニューバーの水が弾けたとき、そこから画面にしずくを飛び散らせる。
/// しずくは重さで落ちながら小さく薄くなり、弾けた所には波紋が広がる。
final class SplashController {
    private let model = SplashModel()
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    /// - Parameter point: 弾ける中心(画面座標)
    func play(at point: NSPoint, screen: NSScreen, colors: Water.Colors, amount: CGFloat) {
        guard amount > 0 else { return }
        let panel = self.panel ?? makePanel()
        panel.setFrame(screen.frame, display: true)
        model.origin = CGPoint(x: point.x - screen.frame.minX, y: screen.frame.maxY - point.y)
        model.top = Color(nsColor: colors.top)
        model.bottom = Color(nsColor: colors.bottom)
        model.drops = SplashModel.makeDrops(amount: amount)
        model.start = Date()
        panel.orderFrontRegardless()

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.model.start = nil
            self?.panel?.orderOut(nil)
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + SplashModel.duration + 0.1, execute: work)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: SplashView(model: model))
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
        return panel
    }
}

@Observable
final class SplashModel {
    struct Drop {
        /// 初速(pt/秒、y は下向き)
        var velocity: CGVector
        var radius: CGFloat
        /// 消えるまでの時間の割合(しずくごとに少しずらす)
        var life: CGFloat
    }

    static let duration: TimeInterval = 1.3
    static let gravity: CGFloat = 1100

    var origin: CGPoint = .zero
    var top: Color = .blue
    var bottom: Color = .blue
    var drops: [Drop] = []
    var start: Date?

    /// 横と下に向けて、勢いと大きさをばらつかせて飛ばす(上はメニューバーなので少しだけ)。
    static func makeDrops(amount: CGFloat) -> [Drop] {
        var generator = SystemRandomNumberGenerator()
        let count = Int((22 * amount).rounded())
        return (0..<count).map { _ in
            // 角度は y 下向きの座標で、-25°(右やや上)〜 205°(左やや上)
            let angle = CGFloat.random(in: -25...205, using: &generator) * .pi / 180
            let speed = CGFloat.random(in: 160...520, using: &generator)
            return Drop(
                velocity: CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed),
                radius: CGFloat.random(in: 2.5...7, using: &generator),
                life: CGFloat.random(in: 0.65...1, using: &generator)
            )
        }
    }
}

struct SplashView: View {
    let model: SplashModel

    var body: some View {
        TimelineView(.animation(paused: model.start == nil)) { context in
            Canvas { canvas, _ in
                guard let start = model.start else { return }
                let t = CGFloat(context.date.timeIntervalSince(start))
                let total = CGFloat(SplashModel.duration)
                let gradient = Gradient(colors: [model.top, model.bottom])

                // 弾けた所の波紋
                let ringT = min(t / 0.55, 1)
                if ringT < 1 {
                    let eased = 1 - pow(1 - ringT, 3)
                    let r = 8 + 46 * eased
                    let ring = Path(ellipseIn: CGRect(x: model.origin.x - r, y: model.origin.y - r, width: r * 2, height: r * 2))
                    canvas.stroke(ring, with: .color(model.bottom.opacity(Double(0.8 * (1 - ringT)))), lineWidth: 2.5 * (1 - ringT) + 0.5)
                }

                for drop in model.drops {
                    let life = total * drop.life
                    guard t < life else { continue }
                    let u = t / life
                    let p = CGPoint(
                        x: model.origin.x + drop.velocity.dx * t,
                        y: model.origin.y + drop.velocity.dy * t + 0.5 * SplashModel.gravity * t * t
                    )
                    let r = drop.radius * (1 - 0.55 * u)
                    let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                    var layer = canvas
                    layer.opacity = Double(u < 0.6 ? 1 : max(0, 1 - (u - 0.6) / 0.4))
                    layer.fill(
                        Path(ellipseIn: rect),
                        with: .linearGradient(gradient, startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY))
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}
