import AppKit
import SwiftUI

/// 引っ張っている間の状態。座標はオーバーレイ(画面全体、左上原点)のもの。
@Observable
final class DragModel {
    /// 水玉本体の中心
    var origin: CGPoint = .zero
    var cursor: CGPoint = .zero
    var canvas: CGSize = .zero
    /// 12 時間になる距離。真下に引っ張ったとき画面下端の少し上に来るよう画面ごとに決める
    var maxDistance: CGFloat = 600
    var isDragging = false
    var isVisible = false
    var seconds = TimeMapping.minSeconds
    var release: PullRelease?
    var session = UUID()

    var distance: CGFloat { hypot(cursor.x - origin.x, cursor.y - origin.y) }
    var progress: CGFloat { min(distance / maxDistance, 1) }
    var angle: CGFloat { distance > 1 ? atan2(cursor.y - origin.y, cursor.x - origin.x) : .pi / 2 }
    /// JellyShape の伸び。小玉の中心がカーソルに来るよう、BlobMetrics.reach の逆関数で求める
    var stretch: CGFloat { isDragging ? pow(progress, 1 / 0.8) : 0 }
}

/// 画面全体を覆う透明なパネルに、引っ張られる水玉と時間を描く。
final class DragController {
    let model = DragModel()
    private let store: TimerStore
    private var panel: NSPanel?
    private var screenFrame: CGRect = .zero
    private var lastHapticDistance: CGFloat = 0
    private var lastSeconds = TimeMapping.minSeconds
    private var pending: [DispatchWorkItem] = []

    init(store: TimerStore) {
        self.store = store
    }

    func begin(anchor: NSRect, screen: NSScreen) {
        pending.forEach { $0.cancel() }
        pending = []
        let tuning = Tuning.shared
        screenFrame = screen.frame
        let panel = self.panel ?? makePanel()
        panel.setFrame(screen.frame, display: true)

        let originOnScreen = CGPoint(x: anchor.midX, y: anchor.minY - tuning.bodyGap - tuning.blobBase / 2)
        model.canvas = screen.frame.size
        model.origin = toCanvas(originOnScreen)
        model.cursor = model.origin
        model.maxDistance = max(120, originOnScreen.y - screen.frame.minY - tuning.bottomMargin)
        model.seconds = TimeMapping.minSeconds
        model.release = nil
        model.session = UUID()
        model.isDragging = true
        model.isVisible = true
        lastHapticDistance = 0
        lastSeconds = TimeMapping.minSeconds
        panel.orderFrontRegardless()
    }

    func update(mouse: NSPoint) {
        model.cursor = toCanvas(mouse)
        let seconds = TimeMapping.seconds(progress: Double(model.progress), exponent: Tuning.shared.exponent)
        if seconds != model.seconds { model.seconds = seconds }
        playHaptics(seconds: seconds)
    }

    func end() {
        if !isCancelGesture {
            store.start(seconds: model.seconds)
        }
        model.release = PullRelease(date: Date(), progress: model.stretch, angle: model.angle)
        model.isDragging = false
        // ぷるんと戻ってから消す
        schedule(after: 0.9) { [weak self] in
            withAnimation(.easeOut(duration: 0.35)) { self?.model.isVisible = false }
        }
        schedule(after: 1.3) { [weak self] in
            self?.panel?.orderOut(nil)
        }
    }

    /// アイコンの近くまで戻して離したら取り消し。
    private var isCancelGesture: Bool {
        let base = Tuning.shared.blobBase
        return model.distance < base * 0.6 || model.cursor.y < model.origin.y - base * 0.3
    }

    /// 一定の距離ごとに軽く、1 分・10 分・1 時間の節目では少し強く振動させる。
    /// 振動するのは感圧トラックパッドだけ。
    private func playHaptics(seconds: Int) {
        let performer = NSHapticFeedbackManager.defaultPerformer
        let crossedMilestone = TimeMapping.milestones.contains { (lastSeconds < $0) != (seconds < $0) }
        if crossedMilestone {
            performer.perform(.levelChange, performanceTime: .now)
            lastHapticDistance = model.distance
        } else if abs(model.distance - lastHapticDistance) >= Tuning.shared.hapticSpacing {
            performer.perform(.alignment, performanceTime: .now)
            lastHapticDistance = model.distance
        }
        lastSeconds = seconds
    }

    private func schedule(after delay: TimeInterval, _ block: @escaping () -> Void) {
        let work = DispatchWorkItem(block: block)
        pending.append(work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func toCanvas(_ point: NSPoint) -> CGPoint {
        CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: DragOverlayView(model: model))
        // SwiftUI の大きさにウインドウを合わせさせない(画面全体の大きさを保つ)
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
        return panel
    }
}

struct DragOverlayView: View {
    let model: DragModel

    var body: some View {
        ZStack {
            JellyBlobView(
                pullProgress: model.stretch,
                pullAngle: model.angle,
                isDragging: model.isDragging,
                isRunning: false,
                release: model.release,
                maxStretch: model.maxDistance
            )
            .id(model.session)
            .position(model.origin)

            if model.isDragging, model.distance > 8 {
                TimeLabel(seconds: model.seconds)
                    .fixedSize()
                    .position(labelPosition)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(model.isVisible ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// カーソルの右に置く。画面の右端に近いときは左に置く。
    private var labelPosition: CGPoint {
        let offset: CGFloat = 90
        let fitsRight = model.cursor.x + offset + 80 < model.canvas.width
        return CGPoint(x: model.cursor.x + (fitsRight ? offset : -offset), y: model.cursor.y)
    }
}

/// 合計時間と終了時刻。
private struct TimeLabel: View {
    let seconds: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(TimeFormat.duration(seconds))
                .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.primary)
            Text("→ " + TimeFormat.clock(Date().addingTimeInterval(TimeInterval(seconds))))
                .font(.system(size: 13, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        // デスクトップの上でも読めるよう、ベース色のにじみだけを敷く(枠は付けない)
        .shadow(color: Theme.base, radius: 8)
        .shadow(color: Theme.base, radius: 2)
    }
}
