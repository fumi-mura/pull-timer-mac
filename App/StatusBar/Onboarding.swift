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
    static let width: CGFloat = 240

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

/// 使い方の見本: メニューバーのアイコンから下へ引っ張ると時間が増え、離すとぷるんと戻って、
/// アイコンが残り時間のカプセルに開き、数え始める。少し数えたら、アイコンに戻ってくり返す。
/// アイコンとカプセルはメニューバーと同じ絵(`StatusIcon`)を使う。
/// 「視差効果を減らす」がオンなら、引っ張った途中の形で止めておく。
struct PullDemo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private static let cycle: TimeInterval = 6.6
    private static let reach: CGFloat = 58
    /// 引っ張って決める時間
    private static let seconds = 300

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = reduceMotion ? 1.5 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.cycle)
            let pose = Self.pose(at: t)
            let style = self.style
            let radius = style.diameter / 2
            GeometryReader { geo in
                let origin = CGPoint(x: geo.size.width / 2, y: radius + 4)
                let tip = CGPoint(x: origin.x, y: origin.y + pose.distance)
                ZStack(alignment: .topLeading) {
                    // 待機中のアイコン(メニューバーと同じ白黒の絵)
                    Image(nsImage: StatusIcon.idle(style))
                        .renderingMode(.template)
                        .foregroundStyle(.primary)
                        .position(origin)
                        .opacity(pose.icon)
                    // 引っ張っている水
                    if pose.water > 0 {
                        PullShape(
                            origin: origin,
                            angle: .pi / 2,
                            distance: pose.distance,
                            rootRadius: radius,
                            tipRadius: radius * Tuning.shared.tipRatio,
                            neckWidth: Tuning.shared.neckWidth,
                            fillet: Tuning.shared.fillet
                        )
                        .fill(LinearGradient(
                            colors: [Color(nsColor: style.water.top), Color(nsColor: style.water.bottom)],
                            startPoint: UnitPoint(x: 0.5, y: 0),
                            endPoint: UnitPoint(x: 0.5, y: min(1, (tip.y + radius) / max(geo.size.height, 1)))
                        ))
                        .opacity(pose.water)
                    }
                    // 始まったタイマー: アイコンの真ん中から左右に開くカプセル
                    if pose.capsule > 0 {
                        let image = capsule(remaining: pose.remaining, style: style)
                        Image(nsImage: StatusIcon.revealed(
                            image,
                            width: style.diameter + (image.size.width - style.diameter) * pose.open,
                            style: style
                        ))
                        .position(origin)
                        .opacity(pose.capsule)
                    }
                    // 引っ張っている手(カーソル)。離すとその場で消える
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 15))
                        .foregroundStyle(.primary)
                        .position(x: origin.x + 7, y: pose.cursorY + origin.y + 9)
                        .opacity(pose.cursor)
                    // 引っ張った距離で決まる時間
                    Text(verbatim: TimeFormat.duration(pose.pulled))
                        .font(.system(size: 13, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .position(x: origin.x + 46, y: tip.y)
                        .opacity(pose.label)
                }
            }
        }
    }

    private var style: StatusIcon.Style {
        let tuning = Tuning.shared
        let dark = colorScheme == .dark
        return StatusIcon.Style(
            diameter: tuning.iconDiameter,
            fontSize: tuning.menuBarFontSize,
            dark: dark,
            whiteRim: tuning.whiteRim,
            rimWidth: tuning.rimWidth,
            rimGap: tuning.rimGap,
            water: Water.colors(dark: dark)
        )
    }

    /// 残り時間のカプセル(メニューバーと同じ絵)
    private func capsule(remaining: Int, style: StatusIcon.Style) -> NSImage {
        let text = MenuBarTime.text(remaining, style: Preferences.shared.secondsStyle)
        let level = CGFloat(remaining) / CGFloat(Self.seconds)
        return StatusIcon.running(StatusIcon.Running(text: text, level: level, layers: 1), wave: .still, style: style)
    }

    private struct Pose {
        /// 待機中のアイコン・引っ張っている水・カプセルの見え方(0 → 1)
        var icon: Double = 0
        var water: Double = 0
        var capsule: Double = 0
        var distance: CGFloat = 0
        var cursorY: CGFloat = 0
        var cursor: Double = 0
        var pulled: Int = 10
        var label: Double = 0
        /// カプセルの開き具合(0: アイコンの大きさ → 1: いっぱい)と、残り時間
        var open: CGFloat = 0
        var remaining: Int = PullDemo.seconds
    }

    /// 一周の中の時刻 t での形。
    /// アイコン → 引っ張る → 少し止まる → 離してぷるんと戻る → カプセルが開いて数える → アイコンに戻る
    private static func pose(at t: TimeInterval) -> Pose {
        let pullStart = 0.6, pullEnd = 1.7, release = 2.2, open = 2.6, close = 5.4, idle = 5.8
        func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
        var pose = Pose()
        if t < pullStart {
            // アイコンにカーソルが来る
            pose.icon = 1
            pose.cursor = min(1, t / 0.3)
            return pose
        }
        if t < release {
            let u = ease((t - pullStart) / (pullEnd - pullStart))
            pose.icon = max(0, 1 - (t - pullStart) / 0.1)
            pose.water = 1
            pose.distance = reach * CGFloat(u)
            pose.cursorY = pose.distance
            pose.cursor = 1
            pose.pulled = TimeMapping.snap(Int(10 + Double(seconds - 10) * pow(u, 2)))
            pose.label = min(1, u * 4)
            return pose
        }
        if t < open {
            // 離すと根元へ跳ね戻る
            let r = t - release
            let fade = max(0, 1 - r / 0.25)
            pose.water = 1
            pose.distance = max(0, reach * CGFloat(exp(-r * 9) * cos(r * 16)))
            pose.cursorY = reach
            pose.cursor = fade
            pose.pulled = seconds
            pose.label = fade
            return pose
        }
        if t < close {
            // カプセルが真ん中から開き、数え始める
            let u = min(1, (t - open) / 0.35)
            pose.capsule = 1
            pose.open = CGFloat(1 - pow(1 - u, 3))
            pose.remaining = seconds - Int(max(0, t - open - 0.4))
            return pose
        }
        // 真ん中へ縮んで、アイコンに戻る
        let u = ease((t - close) / (idle - close))
        pose.capsule = 1 - u
        pose.open = CGFloat(1 - u)
        pose.remaining = seconds - Int(close - open - 0.4)
        pose.icon = u
        return pose
    }
}
