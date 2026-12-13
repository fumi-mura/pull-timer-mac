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
    /// ねこスキン: 離したあと、ねこが向きを変え、道を駆け上がって丸へ戻る。nil なら水と同じバネで戻る
    var catReturn: CatReturn?

    /// 離してから根元に届くまでの時間
    var impactTime: CGFloat { catReturn.map { $0.turn + $0.run + $0.hop } ?? ReleaseSpring().impactTime }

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
        let u = min(1, max(0, CGFloat(date.timeIntervalSince(release.date)) / max(0.01, impactTime)))
        return CGPoint(x: origin.x + homeShift * u * u * (3 - 2 * u), y: origin.y)
    }

    /// ある時刻の形: 根元から先の丸までの距離、向き、根元の膨らみ
    func shape(at date: Date) -> (distance: CGFloat, angle: CGFloat, stretch: CGFloat, shift: CGFloat) {
        if isDragging { return (distance, angle, 1, 0) }
        guard let release else { return (0, angle, 1, 0) }
        let t = CGFloat(date.timeIntervalSince(release.date))
        let spring = ReleaseSpring()
        let impactTime = self.impactTime
        if t < impactTime {
            // ねこは道を駆け上がって戻る(描くのは `CarriedCat`)。届くまでは離れているとみなす
            if catReturn != nil { return (max(1, release.distance * (1 - t / impactTime)), release.angle, 1, 0) }
            // 初速 0 のバネで根元に吸い込まれる
            return (max(0, spring.position(at: t)) * release.distance, release.angle, 1, 0)
        }
        // 根元に戻った瞬間から、引っ張った向きに沿ってぷるぷると弾む(iOS 版と同じ)。
        // 勢いで反対側へ行き過ぎながら縦に伸び、戻りながら横に広がる、を繰り返して収まる
        let tau = t - impactTime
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
        model.catReturn = nil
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
        // ねこは道を駆け上がって戻る。遠いほど少し長く走る
        if Preferences.shared.skin == .cat, model.distance > 30 {
            let hang = CatCarry.hang(model: model, distance: model.distance, angle: model.angle)
            let now = Date()
            let sway = model.swing(at: now) + 0.08 * CGFloat(sin(now.timeIntervalSinceReferenceDate * 3)) + CatCarry.lean
            let hangAt = CatCarry.hangTransform(scruff: hang.scruff, scale: hang.scale, sway: sway, anchor: CatFigure.scruff)
            model.catReturn = CatReturn(
                turn: 0.32,
                run: min(max(0.7 + model.distance / 300, 0.8), 1.5),
                hop: 0.3,
                scruff: hang.scruff,
                scale: hang.scale,
                sway: sway,
                end: CatCarry.holdFeet.applying(hangAt)
            )
        }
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
        TimeInterval(min(model.impactTime + 1.0, 3.2))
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
                let seat = CatCarry.seat(origin: origin, base: base)
                let transform = CGAffineTransform(translationX: seat.center.x, y: seat.center.y).scaledBy(x: seat.scale, y: seat.scale)
                for part in CatFigure.parts(CatFigure.solve(CatFigure.sit)) {
                    inside.fill(Path(part).applying(transform), with: .color(ink))
                }
                return
            }

            let time = date.timeIntervalSinceReferenceDate
            // 離したあと: その場で向きを変え、道を駆け上がり、丸の縁から中へ飛び込む
            if !model.isDragging, let release = model.release, let back = model.catReturn {
                let t = CGFloat(date.timeIntervalSince(release.date))
                if t < back.turn + back.run + back.hop {
                    let start = CatCarry.ringPoint(center: origin, radius: model.rootRadius, toward: back.end)
                    let control = CatCarry.control(start, back.end)
                    let length = CatCarry.length(start, control, back.end)
                    // 道の上の k の所を走るときの置き方(足が道に乗るよう、体は道から背中の側へ上げる)
                    func running(at k: CGFloat) -> (center: CGPoint, angle: CGFloat, mirror: Bool, scale: CGFloat) {
                        let along = CatCarry.point(start, control, back.end, k)
                        let scale = base * CatCarry.grow(hypot(along.x - origin.x, along.y - origin.y))
                        let tangent = CatCarry.tangent(start, control, back.end, max(k, 0.02))
                        let o = CatCarry.orientation(heading: atan2(-tangent.y, -tangent.x))
                        let lift = CatCarry.runFeet * scale
                        return (CGPoint(x: along.x + sin(o.angle) * lift, y: along.y - cos(o.angle) * lift), o.angle, o.mirror, scale)
                    }
                    func lerp(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat) -> CGFloat { a + (b - a) * e }
                    func lerpPoint(_ a: CGPoint, _ b: CGPoint, _ e: CGFloat) -> CGPoint {
                        CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e)
                    }
                    func smooth(_ u: CGFloat) -> CGFloat { u * u * (3 - 2 * u) }
                    let endPhase = CatFigure.crouchIndex + length / (CatCarry.stride * running(at: 0.5).scale)
                    let k: CGFloat, center: CGPoint, angle: CGFloat, flip: CGFloat, scale: CGFloat
                    let pivot: CGPoint, pose: CatFigure.Pose
                    /// 縁と影の濃さ。丸に飛び込みながら消し、メニューバーのねこに溶け込ませる
                    let tint: CGFloat
                    if t < back.turn {
                        // ぶら下がった形から、足を道に下ろし、走る向きへ体を回す。
                        // 左へ走るときは、横幅を 1 → 0 → -1 と縮めて、くるりと振り返るように見せる
                        let e = smooth(t / back.turn)
                        let to = running(at: 1)
                        k = 1
                        center = lerpPoint(back.scruff, to.center, e)
                        angle = lerp(back.sway, to.angle, e)
                        flip = to.mirror ? cos(.pi * e) : 1
                        scale = lerp(back.scale, to.scale, e)
                        pivot = lerpPoint(CatFigure.scruff, .zero, e)
                        pose = CatFigure.Pose.mix(CatFigure.hold, CatFigure.run[Int(CatFigure.crouchIndex)], e)
                        tint = 1
                    } else if t < back.turn + back.run {
                        // 走り出しと丸の手前はゆっくり、途中は速く。足は進んだ道のりに合わせて動かす
                        let u = (t - back.turn) / back.run
                        let s = (1 - cos(.pi * u)) / 2
                        k = 1 - s
                        let at = running(at: k)
                        center = at.center
                        angle = at.angle
                        flip = at.mirror ? -1 : 1
                        scale = at.scale
                        pivot = .zero
                        pose = CatFigure.runPose(phase: CatFigure.crouchIndex + s * (endPhase - CatFigure.crouchIndex))
                        tint = 1
                    } else {
                        // 丸の縁から中へ。小さくなりながら座る向き(右)に振り返り、メニューバーの色に溶け込む
                        let e = smooth(min(1, (t - back.turn - back.run) / back.hop))
                        let from = running(at: 0)
                        let seat = CatCarry.seat(origin: origin, base: base)
                        k = 0
                        center = lerpPoint(from.center, seat.center, e)
                        angle = from.angle * (1 - e)
                        flip = from.mirror ? -cos(.pi * e) : 1
                        scale = lerp(from.scale, seat.scale, e)
                        pivot = .zero
                        pose = CatFigure.Pose.mix(CatFigure.runPose(phase: endPhase), CatFigure.sit, e)
                        tint = 1 - e
                    }
                    CatCarry.drawPath(in: context, start, control, back.end, upTo: k, color: Color(nsColor: model.catColor))
                    let transform = CGAffineTransform(translationX: center.x, y: center.y)
                        .rotated(by: angle)
                        .scaledBy(x: scale * (abs(flip) < 0.02 ? 0.02 : flip), y: scale)
                        .translatedBy(x: -pivot.x, y: -pivot.y)
                    CatCarry.drawCat(in: context, CatFigure.parts(CatFigure.solve(pose, floor: .none)), transform,
                                     fill: model.inkColor, edge: model.catColor, amount: tint)
                    return
                }
            }

            // つまんで運ぶ。縁の近くでは座った形に近づけ、つまむ所も体の真ん中に寄せる。
            // 離れている間は、矢印に隠れないよう矢印の先の少し左下をつまみ、体を左へ傾ける。
            // 丸からねこの足もとまで、薄い道が伸びる(離すとねこがここを駆け上がって戻る)
            let near = min(max(1 - shape.distance / 40, 0), 1)
            let blend = near * near * (3 - 2 * near)
            let pose = CatFigure.Pose.mix(CatFigure.hold, CatFigure.sit, blend)
            let anchor = CGPoint(x: CatFigure.scruff.x * (1 - blend), y: CatFigure.scruff.y * (1 - blend))
            let away = 1 - blend
            let hang = CatCarry.hang(model: model, origin: origin, distance: shape.distance, angle: shape.angle, away: away)
            let scale = hang.scale
            let sway = model.swing(at: date) + 0.08 * CGFloat(sin(time * 3)) + CatCarry.lean
            let transform = CatCarry.hangTransform(scruff: hang.scruff, scale: scale, sway: sway * away, anchor: anchor)
            if shape.distance > 14 {
                let end = CatCarry.holdFeet.applying(transform)
                let start = CatCarry.ringPoint(center: origin, radius: model.rootRadius, toward: end)
                CatCarry.drawPath(in: context, start, CatCarry.control(start, end), end, upTo: 1,
                                  color: Color(nsColor: model.catColor), opacity: min(1, (shape.distance - 14) / 20))
            }
            CatCarry.drawCat(in: context, CatFigure.parts(CatFigure.solve(pose, floor: .none)), transform,
                             fill: model.inkColor, edge: model.catColor, amount: away)
        }
    }
}

/// ねこスキンで、つまんだねこと道の置き方(オーバーレイの座標、y は下向き)。
enum CatCarry {
    /// 待機中の丸の中に座る大きさ(1 単位が何ポイントか)
    static func base(rootRadius: CGFloat) -> CGFloat {
        StatusIcon.ringMetrics(radius: rootRadius).inner / CatFigure.ringInner
    }

    /// 待機中の丸の中に座る所と大きさ。座る大きさ(調整パネル)を変えても足もとは丸の底に付けたまま
    static func seat(origin: CGPoint, base: CGFloat) -> (center: CGPoint, scale: CGFloat) {
        let sit = Tuning.shared.skin(.cat).sitSize
        return (CGPoint(x: origin.x, y: origin.y + base * CatFigure.ringInner * (1 - sit)), base * sit)
    }

    /// 持ち上げると大きく見せる(丸から 70pt 離れるまでに 2.3 倍。つまんだときの大きさは調整パネルで変える)
    static func grow(_ distance: CGFloat) -> CGFloat {
        1 + (2.3 * Tuning.shared.skin(.cat).carrySize - 1) * min(1, distance / 70)
    }

    /// つまんでいる所(ねこの首の後ろ)の位置と大きさ。矢印の先の少し左下
    static func hang(
        model: DragModel, origin: CGPoint? = nil, distance: CGFloat, angle: CGFloat, away: CGFloat = 1
    ) -> (scruff: CGPoint, scale: CGFloat) {
        let origin = origin ?? model.origin
        let scale = base(rootRadius: model.rootRadius) * grow(distance)
        let tip = CGPoint(x: origin.x + cos(angle) * distance, y: origin.y + sin(angle) * distance)
        return (CGPoint(x: tip.x - 1.1 * scale * away, y: tip.y + 0.6 * scale * away), scale)
    }

    /// 丸の縁の、p の方向の点
    static func ringPoint(center: CGPoint, radius: CGFloat, toward p: CGPoint) -> CGPoint {
        let r = StatusIcon.ringMetrics(radius: radius).ring
        let dx = p.x - center.x, dy = p.y - center.y
        let length = max(hypot(dx, dy), 0.001)
        return CGPoint(x: center.x + dx / length * r, y: center.y + dy / length * r)
    }

    /// つままれたねこの傾き(ラジアン)。体を左へ傾けて、右下へ伸びる矢印に隠れないようにする
    static let lean: CGFloat = 0.3
    /// つままれた形の後ろ足の先(単位)。道はここで終わる
    static let holdFeet = CGPoint(x: 0.6, y: 9.6)
    /// 走る形で、体の真ん中から足の先までの高さ(単位)。駆け上がるとき、足が道に乗るよう体を上げる
    static let runFeet: CGFloat = 5.4
    /// 走る形が 1 つ進む間に進む道のり(単位)。足の速さを進む速さに合わせる
    static let stride: CGFloat = 4

    /// 道(2 次曲線)のおおよその長さ
    static func length(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint) -> CGFloat {
        var total: CGFloat = 0
        var previous = a
        for i in 1...12 {
            let p = point(a, c, b, CGFloat(i) / 12)
            total += hypot(p.x - previous.x, p.y - previous.y)
            previous = p
        }
        return total
    }

    /// つままれたねこを描く変換: anchor(単位)を scruff に置き、sway だけ回す
    static func hangTransform(scruff: CGPoint, scale: CGFloat, sway: CGFloat, anchor: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: scruff.x, y: scruff.y)
            .rotated(by: sway)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -anchor.x, y: -anchor.y)
    }

    /// 道を少しだけ曲げる点: 真ん中から、長さの 12% だけ下へふくらむ側へ
    static func control(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = hypot(dx, dy)
        guard length > 0.001 else { return a }
        var nx = -dy / length, ny = dx / length
        if ny < 0 { nx = -nx; ny = -ny }
        return CGPoint(x: (a.x + b.x) / 2 + nx * length * 0.12, y: (a.y + b.y) / 2 + ny * length * 0.12)
    }

    static func point(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
    }

    static func tangent(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: 2 * (1 - t) * (c.x - a.x) + 2 * t * (b.x - c.x), y: 2 * (1 - t) * (c.y - a.y) + 2 * t * (b.y - c.y))
    }

    /// 進む向き(ラジアン)へ走る形(右向き)を向ける回転と、左右を返すか。
    /// 真上や真下は走っているように見えないので、傾きは 65° まで
    static func orientation(heading: CGFloat) -> (angle: CGFloat, mirror: Bool) {
        let limit: CGFloat = 1.13
        if cos(heading) >= 0 {
            return (min(max(heading, -limit), limit), false)
        }
        let reflected = atan2(sin(heading), -cos(heading))
        return (-min(max(reflected, -limit), limit), true)
    }

    /// つまんだねこ。メニューバーと同じ色(白か黒)に、ねこの色の細い縁と、狭くくっきりした影を付けて、
    /// 白いウィンドウの上でも暗いウィンドウの上でも形が見えるようにする。
    /// amount: 縁と影の濃さ(丸の近くや、丸へ飛び込むときは 0 に向かって消す)
    static func drawCat(
        in context: GraphicsContext, _ parts: [CGPath], _ transform: CGAffineTransform,
        fill: NSColor, edge: NSColor, amount: CGFloat
    ) {
        let paths = parts.map { Path($0).applying(transform) }
        var shadowed = context
        if amount > 0.01 {
            shadowed.addFilter(.shadow(color: .black.opacity(0.55 * amount), radius: 0.3, x: 0, y: 1.2))
        }
        shadowed.drawLayer { layer in
            if amount > 0.01 {
                // 縁: 部品ごとに太い線を引いてから上を塗る(部品どうしの継ぎ目の線は塗りで隠れ、外側の 0.55pt だけ残る)
                var edges = layer
                edges.opacity = amount
                edges.drawLayer { edges in
                    for path in paths {
                        edges.stroke(path, with: .color(Color(nsColor: edge)), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
                    }
                }
            }
            for path in paths {
                layer.fill(path, with: .color(Color(nsColor: fill)))
            }
        }
    }

    /// 丸から t までの薄い道。丸の側は細く、ねこの側は太い。ねこの色を薄く重ね、縁を少しぼかす
    static func drawPath(
        in context: GraphicsContext, _ a: CGPoint, _ c: CGPoint, _ b: CGPoint, upTo t: CGFloat,
        color: Color, opacity: CGFloat = 1
    ) {
        guard t > 0.01, opacity > 0.01 else { return }
        var band = context
        band.opacity = 0.4 * opacity
        band.addFilter(.blur(radius: 0.35))
        let steps = max(2, Int(hypot(b.x - a.x, b.y - a.y) * t / 0.5))
        band.drawLayer { layer in
            for i in 0...steps {
                let s = t * CGFloat(i) / CGFloat(steps)
                let p = point(a, c, b, s)
                let r = 0.7 + 1.3 * s
                layer.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color))
            }
        }
    }
}

/// ねこスキンで、離したあとねこが丸へ戻る動きの値。
struct CatReturn {
    /// 向きを変える時間、道を駆け上がる時間、丸へ飛び込む時間(秒)
    var turn: CGFloat
    var run: CGFloat
    var hop: CGFloat
    /// 離したときにつまんでいた所、大きさ、傾き
    var scruff: CGPoint
    var scale: CGFloat
    var sway: CGFloat
    /// 道の終わり(離したときのねこの後ろ足の先)
    var end: CGPoint
}
