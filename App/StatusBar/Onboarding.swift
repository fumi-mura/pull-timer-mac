import AppKit
import SwiftUI

/// 初めて起動したとき、アイコンの下に出す案内。
/// メニューバーだけのアプリは起動しても何も出ないので、水玉を引っ張って戻す動きの見本と 1 行の説明で使い方を伝える。
/// 初めてタイマーを始めるか、メニューを開いたら、もう出さない。
/// ほかの所を押したときは閉じるだけで、次に起動したときにもう一度出す。
final class OnboardingController {
    private static let doneKey = "onboardingDone"

    private var panel: KeyPanel?
    private var monitors: [Any] = []

    static var isDone: Bool { UserDefaults.standard.bool(forKey: doneKey) }

    /// まだ案内を済ませていなければ出す。アイコンが見えない(ノッチに隠れているなど)ときは、画面の上の真ん中に出す
    func showIfNeeded(below rect: NSRect?, on screen: NSScreen?, iconVisible: Bool) {
        guard !Self.isDone, panel == nil else { return }
        guard let screen = screen ?? NSScreen.main else { return }
        let view = OnboardingView()
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        let panel = MenuChrome.makePanel(content: hosting)
        self.panel = panel
        let anchorTop: NSPoint
        if let rect, iconVisible {
            anchorTop = NSPoint(x: rect.midX, y: rect.minY - 4)
        } else {
            anchorTop = NSPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.maxY - 8)
        }
        MenuChrome.fit(panel, rootView: view, width: OnboardingView.width, anchorTop: anchorTop, screen: screen)
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: String(localized: "Drag down from the icon to start a timer."),
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
        // ほかの所を押したら閉じる(済んだことにはしない)
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            self?.close()
        }) {
            monitors.append(monitor)
        }
    }

    /// 使い方が伝わった(タイマーを始めた・メニューを開いた)。閉じて、もう出さない
    func finish() {
        guard !Self.isDone else { return }
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        close()
    }

    /// 開発用: 済んだ記録を消す。開いていれば閉じる
    func reset() {
        close()
        UserDefaults.standard.removeObject(forKey: Self.doneKey)
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel?.orderOut(nil)
        panel = nil
    }
}

struct OnboardingView: View {
    static let width: CGFloat = 230

    var body: some View {
        VStack(spacing: 8) {
            PullDemo()
                .frame(height: 104)
                .accessibilityHidden(true)
            Text("Drag down from the icon to start a timer.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13, design: .rounded))
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(width: Self.width)
    }
}

/// 使い方の見本: 水玉を下に引っ張ると時間が増え、離すとぷるんと戻る。これを繰り返す。
/// 「視差効果を減らす」がオンなら、引っ張った途中の形で止めておく。
struct PullDemo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cycle: TimeInterval = 3.4
    private static let reach: CGFloat = 58
    private static let radius: CGFloat = 9

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = reduceMotion ? 1.5 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.cycle)
            let pose = Self.pose(at: t)
            let colors = Water.colors(dark: false)
            GeometryReader { geo in
                let origin = CGPoint(x: geo.size.width / 2, y: Self.radius + 4)
                let tip = CGPoint(x: origin.x, y: origin.y + pose.distance)
                ZStack(alignment: .topLeading) {
                    PullShape(
                        origin: origin,
                        angle: .pi / 2,
                        distance: pose.distance,
                        rootRadius: Self.radius,
                        tipRadius: Self.radius,
                        neckWidth: Tuning.shared.neckWidth,
                        fillet: Tuning.shared.fillet
                    )
                    .fill(LinearGradient(
                        colors: [Color(nsColor: colors.top), Color(nsColor: colors.bottom)],
                        startPoint: UnitPoint(x: 0.5, y: 0),
                        endPoint: UnitPoint(x: 0.5, y: min(1, (tip.y + Self.radius) / max(geo.size.height, 1)))
                    ))
                    // 引っ張っている手(カーソル)。離すとその場で消える
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 15))
                        .foregroundStyle(.primary)
                        .position(x: pose.cursor.x + origin.x + 7, y: pose.cursor.y + origin.y + 9)
                        .opacity(pose.cursorAlpha)
                    // 引っ張った距離で決まる時間
                    Text(verbatim: TimeFormat.duration(pose.seconds))
                        .font(.system(size: 13, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .position(x: origin.x + 46, y: tip.y)
                        .opacity(pose.labelAlpha)
                }
            }
        }
    }

    private struct Pose {
        var distance: CGFloat
        var cursor: CGPoint
        var cursorAlpha: Double
        var seconds: Int
        var labelAlpha: Double
    }

    /// 一周の中の時刻 t での形。待つ → 引っ張る → 少し止まる → 離してぷるんと戻る → 待つ
    private static func pose(at t: TimeInterval) -> Pose {
        let pullStart = 0.5, pullEnd = 1.6, release = 2.1
        func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
        if t < pullStart {
            let appear = min(1, t / 0.3)
            return Pose(distance: 0, cursor: .zero, cursorAlpha: appear, seconds: 10, labelAlpha: 0)
        }
        if t < release {
            let u = ease((t - pullStart) / (pullEnd - pullStart))
            let distance = reach * CGFloat(u)
            let seconds = TimeMapping.snap(Int(10 + 290 * pow(u, 2)))
            return Pose(distance: distance, cursor: CGPoint(x: 0, y: distance), cursorAlpha: 1, seconds: seconds, labelAlpha: min(1, u * 4))
        }
        // 離すと根元へ跳ね戻り、少し行き過ぎて止まる
        let r = t - release
        let distance = max(0, reach * CGFloat(exp(-r * 9) * cos(r * 16)))
        let fade = max(0, 1 - r / 0.25)
        return Pose(distance: distance, cursor: CGPoint(x: 0, y: reach), cursorAlpha: fade, seconds: 300, labelAlpha: fade)
    }
}
