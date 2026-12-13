import AppKit
import SwiftUI

/// 引っ張っている間の状態。座標はオーバーレイ(画面全体、左上原点)のもの。
@Observable
final class DragModel {
    /// 根元の丸の中心(メニューバーのアイコンの位置)
    var origin: CGPoint = .zero
    var cursor: CGPoint = .zero
    var canvas: CGSize = .zero
    var rootRadius: CGFloat = 7
    /// 水の色(根元から先へのグラデーション)
    var topColor: Color = .blue
    var bottomColor: Color = .blue
    /// 12 時間になる距離。真下に引っ張ったとき画面下端の少し上に来るよう画面ごとに決める
    var maxDistance: CGFloat = 600
    var isDragging = false
    var isVisible = false
    var seconds = TimeMapping.minSeconds
    /// 離した時刻と、そのときの距離・向き。ここからバネで根元に戻る
    var release: (date: Date, distance: CGFloat, angle: CGFloat)?

    var distance: CGFloat { hypot(cursor.x - origin.x, cursor.y - origin.y) }
    /// 根元からこの距離より近くで離すと取り消し。時間はこの外から数える(出たところが最短の時間)
    var cancelDistance: CGFloat { max(20, rootRadius * 3) }
    var isInCancelZone: Bool { distance < cancelDistance }
    var progress: CGFloat {
        min(max(0, distance - cancelDistance) / max(1, maxDistance - cancelDistance), 1)
    }
    var angle: CGFloat { distance > 1 ? atan2(cursor.y - origin.y, cursor.x - origin.x) : .pi / 2 }

    /// ある時刻の形: 根元から先の丸までの距離、向き、根元の膨らみ
    func shape(at date: Date) -> (distance: CGFloat, angle: CGFloat, stretch: CGFloat, shift: CGFloat) {
        if isDragging { return (distance, angle, 1, 0) }
        guard let release else { return (0, angle, 1, 0) }
        let t = CGFloat(date.timeIntervalSince(release.date))
        let spring = ReleaseSpring()
        if t < spring.impactTime {
            // 初速 0 のバネで根元に吸い込まれる
            return (max(0, spring.position(at: t)) * release.distance, release.angle, 1, 0)
        }
        // 根元に戻った瞬間から、引っ張った向きに沿ってぷるぷると弾む(iOS 版と同じ)。
        // 勢いで反対側へ行き過ぎながら縦に伸び、戻りながら横に広がる、を繰り返して収まる
        let tau = t - spring.impactTime
        let strength = min(1, release.distance / 120) * Tuning.shared.bounce
        let wobble = sin(tau * 2 * .pi * 4) * exp(-tau / 0.28)
        let stretch = 1 + 0.38 * strength * wobble
        let shift = -rootRadius * 0.45 * strength * wobble
        return (0, release.angle, max(0.6, stretch), shift)
    }
}

/// 離したあと根元に戻るバネ。位置は 1(離した所)→ 0(根元)。
struct ReleaseSpring {
    let omega: CGFloat
    let zeta: CGFloat

    init(tuning: Tuning = .shared) {
        omega = sqrt(max(tuning.stiffness, 1))
        zeta = max(tuning.dampingRatio, 0.05)
    }

    func position(at t: CGFloat) -> CGFloat {
        if zeta < 1 {
            let root = sqrt(1 - zeta * zeta)
            let omegaD = omega * root
            return exp(-zeta * omega * t) * (cos(omegaD * t) + zeta / root * sin(omegaD * t))
        }
        return (1 + omega * t) * exp(-omega * t)
    }

    /// 根元に届くまでの時間
    var impactTime: CGFloat {
        if zeta < 1 {
            let root = sqrt(1 - zeta * zeta)
            return (.pi - atan(root / zeta)) / (omega * root)
        }
        // 行き過ぎないバネは、ほぼ戻りきった所を届いたとみなす
        var t: CGFloat = 0
        while position(at: t) > 0.02, t < 3 { t += 0.005 }
        return t
    }
}

/// 画面全体を覆う透明なパネルに、引っ張られる丸と時間を描く。
final class DragController {
    let model = DragModel()
    /// 形が根元に戻りきったとき。メニューバーの本物のアイコンを戻すのに使う
    var onSettled: (() -> Void)?
    private let store: TimerStore
    private var panel: NSPanel?
    private var screenFrame: CGRect = .zero
    private var lastHapticDistance: CGFloat = 0
    private var lastSeconds = TimeMapping.minSeconds
    private var wasInCancelZone = true
    private var pending: [DispatchWorkItem] = []

    init(store: TimerStore) {
        self.store = store
    }

    /// - Parameters:
    ///   - root: 根元の丸の中心(画面座標)
    ///   - radius: 根元の丸の半径(メニューバーの丸と同じ)
    func begin(root: NSPoint, radius: CGFloat, colors: Water.Colors, screen: NSScreen) {
        pending.forEach { $0.cancel() }
        pending = []
        screenFrame = screen.frame
        let panel = self.panel ?? makePanel()
        panel.setFrame(screen.frame, display: true)

        model.canvas = screen.frame.size
        model.origin = toCanvas(root)
        model.cursor = model.origin
        model.rootRadius = radius
        model.topColor = Color(nsColor: colors.top)
        model.bottomColor = Color(nsColor: colors.bottom)
        model.maxDistance = max(120, root.y - screen.frame.minY - Tuning.shared.bottomMargin)
        model.seconds = TimeMapping.minSeconds
        model.release = nil
        model.isDragging = true
        model.isVisible = true
        lastHapticDistance = 0
        lastSeconds = TimeMapping.minSeconds
        wasInCancelZone = true
        panel.orderFrontRegardless()
    }

    func update(mouse: NSPoint) {
        model.cursor = toCanvas(mouse)
        let seconds = TimeMapping.seconds(progress: Double(model.progress), exponent: Tuning.shared.exponent)
        if seconds != model.seconds { model.seconds = seconds }
        playHaptics(seconds: seconds)
    }

    func end() {
        // 根元に戻ってぷるんと収まったら、本物のアイコンに入れ替える。タイマーはそこから数え始める
        let settle = settleTime(from: model.distance)
        if !model.isInCancelZone {
            store.start(seconds: model.seconds, after: settle)
        }
        model.release = (Date(), model.distance, model.angle)
        model.isDragging = false
        schedule(after: settle) { [weak self] in
            guard let self else { return }
            self.model.isVisible = false
            self.panel?.orderOut(nil)
            self.onSettled?()
        }
    }

    /// 根元に戻って弾みが収まるまでの時間。
    private func settleTime(from distance: CGFloat) -> TimeInterval {
        TimeInterval(min(ReleaseSpring().impactTime + 1.0, 2.2))
    }

    /// 一定の距離ごとに軽く、1 分・10 分・1 時間の節目では少し強く振動させる。
    /// 振動するのは感圧トラックパッドだけ。
    private func playHaptics(seconds: Int) {
        let performer = NSHapticFeedbackManager.defaultPerformer
        // 取り消しの範囲を出入りしたときも、節目と同じく少し強く知らせる
        let crossedCancel = model.isInCancelZone != wasInCancelZone
        wasInCancelZone = model.isInCancelZone
        let crossedMilestone = crossedCancel
            || TimeMapping.milestones.contains { (lastSeconds < $0) != (seconds < $0) }
        if !Preferences.shared.hapticsEnabled {
            lastHapticDistance = model.distance
        } else if crossedMilestone {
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
        // メニューバーより上に描いて、アイコンそのものが伸びて見えるようにする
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
        TimelineView(.animation(paused: !model.isVisible)) { context in
            let shape = model.shape(at: context.date)
            let tuning = Tuning.shared
            let skin = Preferences.shared.skin
            let pull = PullShape(
                origin: model.origin,
                angle: shape.angle,
                distance: shape.distance,
                rootRadius: model.rootRadius,
                tipRadius: model.rootRadius * tuning.tipRatio,
                neckWidth: tuning.neckWidth,
                fillet: tuning.fillet,
                rootStretch: shape.stretch,
                rootShift: shape.shift
            )
            let face = faceCircle(distance: shape.distance, angle: shape.angle)
            ZStack(alignment: .topLeading) {
                // 耳は水と同じグラデーションで先に描き、形とつながって見えるようにする
                if skin.hasEars {
                    EarsShape(center: face.center, radius: face.radius)
                        .fill(gradient(distance: shape.distance, angle: shape.angle))
                }
                pull.fill(gradient(distance: shape.distance, angle: shape.angle))
                if skin == .bubbles {
                    Bubbles(
                        from: face.center,
                        to: model.origin,
                        width: max(face.radius, model.rootRadius) * 0.55,
                        time: context.date.timeIntervalSinceReferenceDate
                    )
                    .mask(pull.fill(Color.black))
                }
                if skin.hasEyes {
                    // 遠くまで(長い時間を)引っ張ると、ぎゅっと目をつぶる
                    Eyes(center: face.center, radius: face.radius, squint: model.isDragging && model.progress > 0.35)
                }

                // 取り消しになる所では時間を出さない(離しても始まらないことが分かる)
                if model.isDragging, !model.isInCancelZone {
                    label
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(model.isVisible ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 顔を置く丸。先の玉が育つまでは根元の丸に置く
    private func faceCircle(distance: CGFloat, angle: CGFloat) -> (center: CGPoint, radius: CGFloat) {
        let tuning = Tuning.shared
        let tip = PullGeometry(
            distance: distance,
            rootRadius: model.rootRadius,
            tipRadius: model.rootRadius * tuning.tipRatio,
            neckWidth: tuning.neckWidth,
            fillet: tuning.fillet
        ).currentTipRadius
        guard tip >= model.rootRadius * 0.6 else { return (model.origin, model.rootRadius) }
        let center = CGPoint(x: model.origin.x + cos(angle) * distance, y: model.origin.y + sin(angle) * distance)
        return (center, tip)
    }

    /// 根元の端から先の丸の端まで、引っ張る向きに沿った水のグラデーション。
    /// 止まっているときはメニューバーの丸と同じ、上から下へのグラデーションになる。
    private func gradient(distance: CGFloat, angle: CGFloat) -> LinearGradient {
        let size = model.canvas
        guard size.width > 0, size.height > 0 else {
            return LinearGradient(colors: [model.topColor, model.bottomColor], startPoint: .top, endPoint: .bottom)
        }
        let direction = CGPoint(x: cos(angle), y: sin(angle))
        let r = model.rootRadius
        let tip = r * Tuning.shared.tipRatio
        let start = CGPoint(x: model.origin.x - direction.x * r, y: model.origin.y - direction.y * r)
        let end = CGPoint(x: model.origin.x + direction.x * (distance + tip), y: model.origin.y + direction.y * (distance + tip))
        return LinearGradient(
            colors: [model.topColor, model.bottomColor],
            startPoint: UnitPoint(x: start.x / size.width, y: start.y / size.height),
            endPoint: UnitPoint(x: end.x / size.width, y: end.y / size.height)
        )
    }

    /// 合計時間と終了時刻。カーソルの右に置き、画面の右端に近いときは左に置く。
    private var label: some View {
        let gap = model.rootRadius * Tuning.shared.tipRatio + 14
        let width: CGFloat = 160
        let fitsRight = model.cursor.x + gap + width < model.canvas.width
        return TimeLabel(seconds: model.seconds)
            .frame(width: width, alignment: fitsRight ? .leading : .trailing)
            .position(
                x: model.cursor.x + (fitsRight ? gap + width / 2 : -(gap + width / 2)),
                y: model.cursor.y
            )
    }
}

/// 合計時間と終了時刻。
private struct TimeLabel: View {
    let seconds: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(TimeFormat.duration(seconds))
                .font(.system(size: 19, weight: .regular, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
            Text("→ " + TimeFormat.clock(Date().addingTimeInterval(TimeInterval(seconds))))
                .font(.system(size: 16, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - スキン(試作)

/// 2 つの目。アイコンと同じく、丸の真ん中より少し下に横に並べる。つぶると「> <」
private struct Eyes: View {
    let center: CGPoint
    let radius: CGFloat
    let squint: Bool

    var body: some View {
        let dx = radius * 0.34, y = center.y + radius * 0.1
        let dot = max(1.1, radius * 0.13)
        let color = Color(nsColor: Skin.eye)
        if squint {
            Path { path in
                let s = max(1.6, radius * 0.18)
                // 左は「>」、右は「<」
                path.move(to: CGPoint(x: center.x - dx - s * 0.6, y: y - s))
                path.addLine(to: CGPoint(x: center.x - dx + s * 0.6, y: y))
                path.addLine(to: CGPoint(x: center.x - dx - s * 0.6, y: y + s))
                path.move(to: CGPoint(x: center.x + dx + s * 0.6, y: y - s))
                path.addLine(to: CGPoint(x: center.x + dx - s * 0.6, y: y))
                path.addLine(to: CGPoint(x: center.x + dx + s * 0.6, y: y + s))
            }
            .stroke(color, style: StrokeStyle(lineWidth: max(1, radius * 0.11), lineCap: .round, lineJoin: .round))
        } else {
            ZStack(alignment: .topLeading) {
                Circle().fill(color).frame(width: dot * 2, height: dot * 2)
                    .position(x: center.x - dx, y: y)
                Circle().fill(color).frame(width: dot * 2, height: dot * 2)
                    .position(x: center.x + dx, y: y)
            }
        }
    }
}

/// ねこの耳。丸の上(画面の上向き)の左右に、少しふくらんだ三角を立てる
struct EarsShape: Shape {
    let center: CGPoint
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for side in [-1.0, 1.0] {
            let mid = -CGFloat.pi / 2 + CGFloat(side) * 0.68
            func point(_ angle: CGFloat, _ r: CGFloat) -> CGPoint {
                CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
            }
            let a = point(mid - 0.36, radius * 0.86)
            let b = point(mid + 0.36, radius * 0.86)
            let tip = point(mid, radius * 1.55)
            path.move(to: a)
            path.addQuadCurve(to: tip, control: point(mid - 0.22, radius * 1.3))
            path.addQuadCurve(to: b, control: point(mid + 0.22, radius * 1.3))
            path.closeSubpath()
        }
        return path
    }
}

/// 水の中を上っていく泡。先の玉から根元へ向かって流れ、左右に少し揺れる
private struct Bubbles: View {
    let from: CGPoint
    let to: CGPoint
    let width: CGFloat
    let time: TimeInterval

    private static let count = 9

    var body: some View {
        let dx = to.x - from.x, dy = to.y - from.y
        let length = max(1, hypot(dx, dy))
        let normal = CGPoint(x: -dy / length, y: dx / length)
        ZStack(alignment: .topLeading) {
            ForEach(0..<Self.count, id: \.self) { i in
                let seed = Double(i) / Double(Self.count)
                let progress = (seed + time * 0.32).truncatingRemainder(dividingBy: 1)
                let sway = CGFloat(sin(Double(i) * 1.7 + time * 3)) * width
                let size = 1.4 + CGFloat((i * 7) % 5) * 0.35
                Circle()
                    .fill(Color.white.opacity(0.75 * sin(progress * .pi)))
                    .frame(width: size * 2, height: size * 2)
                    .position(
                        x: from.x + dx * CGFloat(progress) + normal.x * sway,
                        y: from.y + dy * CGFloat(progress) + normal.y * sway
                    )
            }
        }
    }
}
