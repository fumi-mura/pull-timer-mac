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
    /// ねこスキンの色。メニューバーの白黒のアイコンと同じ(明るいメニューバーなら黒、暗いなら白)
    var ink: Color = .black
    /// ねこスキン: つまんで運ぶねこの色。走るときと同じ濃い水の色(白いウィンドウの上でも暗い上でも見える)
    var catColor: NSColor = .systemBlue
    /// `ink` と同じ色(ねこの色と混ぜるのに使う)
    var inkColor: NSColor = .black
    /// ねこスキン: つままれたねこの揺れ(回転、ラジアン)と、最後にカーソルが動いた時刻。
    /// 右へ動かすと体は左に残り、止めると揺れが収まる
    var swingAngle: CGFloat = 0
    var lastMove: Date = .distantPast
    /// 12 時間になる距離。真下に引っ張ったとき画面下端の少し上に来るよう画面ごとに決める
    var maxDistance: CGFloat = 600
    var isDragging = false
    var isVisible = false
    var seconds = TimeMapping.minSeconds
    /// 離した時刻と、そのときの距離・向き。ここからバネで根元に戻る
    var release: (date: Date, distance: CGFloat, angle: CGFloat)?
    /// 離したあと、根元が横へ動く量。メニューバーのアイコンが広がるとき(待機中の丸 → カプセル)、
    /// 先にカプセルの幅を取っておき、根元を新しい真ん中へ滑らせて、そこから左右に同じだけ広げる
    var homeShift: CGFloat = 0

    var distance: CGFloat { hypot(cursor.x - origin.x, cursor.y - origin.y) }
    /// 根元からこの距離より近くで離すと取り消し。時間はこの外から数える(出たところが最短の時間)
    var cancelDistance: CGFloat { max(20, rootRadius * 3) }
    var isInCancelZone: Bool { distance < cancelDistance }
    var progress: CGFloat {
        min(max(0, distance - cancelDistance) / max(1, maxDistance - cancelDistance), 1)
    }
    var angle: CGFloat { distance > 1 ? atan2(cursor.y - origin.y, cursor.x - origin.x) : .pi / 2 }

    /// ある時刻の根元の位置。離したあとは、根元に届くまでに `homeShift` だけ横へ滑る
    func rootCenter(at date: Date) -> CGPoint {
        guard !isDragging, let release, homeShift != 0 else { return origin }
        let u = min(1, max(0, CGFloat(date.timeIntervalSince(release.date)) / max(0.01, ReleaseSpring().impactTime)))
        return CGPoint(x: origin.x + homeShift * u * u * (3 - 2 * u), y: origin.y)
    }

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

    /// ある時刻のねこの揺れ。カーソルが止まると振れながら収まる
    func swing(at date: Date) -> CGFloat {
        let t = CGFloat(max(0, date.timeIntervalSince(lastMove)))
        return swingAngle * exp(-t / 0.35) * cos(t * 9)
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
    func begin(root: NSPoint, radius: CGFloat, colors: Water.Colors, ink: NSColor, catColor: NSColor, screen: NSScreen) {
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
        model.ink = Color(nsColor: ink)
        model.catColor = catColor
        model.inkColor = ink
        model.maxDistance = max(120, root.y - screen.frame.minY - Tuning.shared.bottomMargin)
        model.seconds = TimeMapping.minSeconds
        model.release = nil
        model.homeShift = 0
        model.swingAngle = 0
        model.lastMove = .distantPast
        model.isDragging = true
        model.isVisible = true
        lastHapticDistance = 0
        lastSeconds = TimeMapping.minSeconds
        wasInCancelZone = true
        panel.orderFrontRegardless()
    }

    func update(mouse: NSPoint) {
        let cursor = toCanvas(mouse)
        let now = Date()
        let dx = cursor.x - model.cursor.x
        let target = min(max(dx * 0.05, -0.7), 0.7)
        model.swingAngle = model.swing(at: now) * 0.7 + target * 0.3
        model.lastMove = now
        model.cursor = cursor
        let seconds = TimeMapping.seconds(progress: Double(model.progress), exponent: Tuning.shared.exponent)
        if seconds != model.seconds { model.seconds = seconds }
        playHaptics(seconds: seconds)
    }

    /// - Parameter homeShift: 根元に戻るまでに根元を横へ動かす量(画面のポイント。右が正)
    func end(homeShift: CGFloat = 0) {
        // 根元に戻ってぷるんと収まったら、本物のアイコンに入れ替える。タイマーはそこから数え始める
        let settle = settleTime(from: model.distance)
        if !model.isInCancelZone {
            store.start(seconds: model.seconds, after: settle)
        }
        model.release = (Date(), model.distance, model.angle)
        model.homeShift = homeShift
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
            let origin = model.rootCenter(at: context.date)
            let tuning = Tuning.shared
            let pull = PullShape(
                origin: origin,
                angle: shape.angle,
                distance: shape.distance,
                rootRadius: model.rootRadius,
                tipRadius: model.rootRadius * tuning.tipRatio,
                neckWidth: tuning.neckWidth,
                fillet: tuning.fillet,
                rootStretch: shape.stretch,
                rootShift: shape.shift
            )
            ZStack(alignment: .topLeading) {
                if Preferences.shared.skin == .cat {
                    CarriedCat(model: model, origin: origin, shape: shape, date: context.date)
                } else {
                    pull.fill(gradient(origin: origin, distance: shape.distance, angle: shape.angle))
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

    /// 根元の端から先の丸の端まで、引っ張る向きに沿った水のグラデーション。
    /// 止まっているときはメニューバーの丸と同じ、上から下へのグラデーションになる。
    private func gradient(origin: CGPoint, distance: CGFloat, angle: CGFloat) -> LinearGradient {
        let size = model.canvas
        guard size.width > 0, size.height > 0 else {
            return LinearGradient(colors: [model.topColor, model.bottomColor], startPoint: .top, endPoint: .bottom)
        }
        let direction = CGPoint(x: cos(angle), y: sin(angle))
        let r = model.rootRadius
        let tip = r * Tuning.shared.tipRatio
        let start = CGPoint(x: origin.x - direction.x * r, y: origin.y - direction.y * r)
        let end = CGPoint(x: origin.x + direction.x * (distance + tip), y: origin.y + direction.y * (distance + tip))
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

// MARK: - ねこ

/// ねこスキンの引っ張る形。ねこだけをつまんで運び、器の縁(空の丸)はメニューバーの位置に残る。
/// ねこは首の後ろをつままれてぶら下がり、動かした向きと逆に揺れる。デスクトップでは大きく見せる。
/// 離すとバネで縁の中へ飛び込み(水と同じ `ReleaseSpring`)、縁が弾んで、座った形に収まる。
private struct CarriedCat: View {
    let model: DragModel
    /// 根元(縁)の中心。離したあとは横へ滑ることがある
    let origin: CGPoint
    let shape: (distance: CGFloat, angle: CGFloat, stretch: CGFloat, shift: CGFloat)
    let date: Date

    var body: some View {
        Canvas { context, _ in
            let ink = model.ink
            let metrics = StatusIcon.ringMetrics(radius: model.rootRadius)
            guard metrics.inner > 0 else { return }
            let landed = !model.isDragging && model.release != nil && shape.distance <= 0.5
            // 縁。飛び込んだあとは引っ張った向きに沿って弾む
            let wobble = landed ? 1 + (shape.stretch - 1) * 0.3 : 1
            let ringRadius = (metrics.ring - metrics.line / 2) * wobble
            let ring = Path(ellipseIn: CGRect(x: origin.x - ringRadius, y: origin.y - ringRadius,
                                              width: ringRadius * 2, height: ringRadius * 2))
            context.stroke(ring, with: .color(ink), lineWidth: metrics.line)

            let base = metrics.inner / CatFigure.ringInner * wobble
            if landed {
                // 縁の中に座る。メニューバーの待機中のアイコンと同じ形
                var inside = context
                inside.clip(to: Path(ellipseIn: CGRect(x: origin.x - metrics.inner * wobble,
                                                       y: origin.y - metrics.inner * wobble,
                                                       width: metrics.inner * 2 * wobble, height: metrics.inner * 2 * wobble)))
                let transform = CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: base, y: base)
                for part in CatFigure.parts(CatFigure.solve(CatFigure.sit)) {
                    inside.fill(Path(part).applying(transform), with: .color(ink))
                }
                return
            }

            // つまんで運ぶ。縁の近くでは座った形に近づけ、つまむ所も体の真ん中に寄せる。
            // 離れている間は、矢印に隠れないよう矢印の先の少し左下をつまみ、体を左へ傾ける
            let direction = CGPoint(x: cos(shape.angle), y: sin(shape.angle))
            let position = CGPoint(x: origin.x + direction.x * shape.distance,
                                   y: origin.y + direction.y * shape.distance)
            let near = min(max(1 - shape.distance / 40, 0), 1)
            let blend = near * near * (3 - 2 * near)
            let pose = CatFigure.Pose.mix(CatFigure.hold, CatFigure.sit, blend)
            let anchor = CGPoint(x: CatFigure.scruff.x * (1 - blend), y: CatFigure.scruff.y * (1 - blend))
            let grow = 1 + 1.3 * min(1, shape.distance / 70)
            let time = date.timeIntervalSinceReferenceDate
            let sway = model.swing(at: date) + 0.08 * CGFloat(sin(time * 3)) + 0.3
            let scale = base * grow
            let away = 1 - blend
            let transform = CGAffineTransform(translationX: position.x - 1.1 * scale * away, y: position.y + 0.6 * scale * away)
                .rotated(by: sway * away)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: -anchor.x, y: -anchor.y)
            // デスクトップの上では濃い色に薄い影を付けて、明るい所でも暗い所でも見えるようにする
            let color = Color(nsColor: model.inkColor.blended(withFraction: away, of: model.catColor) ?? model.catColor)
            var shadowed = context
            shadowed.addFilter(.shadow(color: .black.opacity(0.35 * away), radius: 1.6, x: 0, y: 1.6))
            shadowed.drawLayer { layer in
                for part in CatFigure.parts(CatFigure.solve(pose, floor: .none)) {
                    layer.fill(Path(part).applying(transform), with: .color(color))
                }
            }
        }
    }
}
