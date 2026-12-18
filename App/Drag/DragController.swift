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
    /// 動物スキンの動物。引っ張り始めたときのスキンで決める(水のスキンなら nil)
    var animal: Animal?
    /// 動物スキンの色。メニューバーの白黒のアイコンと同じ(明るいメニューバーなら黒、暗いなら白)
    var ink: Color = .black
    /// `ink` と同じ色(AppKit の色。つまんだ動物を塗るのに使う)
    var inkColor: NSColor = .black
    /// 動物スキン: 道と、つまんだ動物の縁の色(濃い水の色。白いウィンドウの上でも暗い上でも見える)
    var trailColor: NSColor = .systemBlue
    /// 動物スキン: つままれた動物の揺れ(回転、ラジアン)と、最後にカーソルが動いた時刻。
    /// 右へ動かすと体は左に残り、止めると揺れが収まる
    var swingAngle: CGFloat = 0
    var lastMove: Date = .distantPast
    /// 動物スキン: つままれた動物が左を向いているか(頭はいつもアイコンの方へ向ける)と、向きを変えた時刻
    var facesLeft = false
    var facingChanged: Date = .distantPast
    /// 12 時間になる距離。真下に引っ張ったとき画面下端の少し上に来るよう画面ごとに決める
    var maxDistance: CGFloat = 600
    var isDragging = false
    var isVisible = false
    var seconds = TimeMapping.minSeconds
    /// 離した時刻と、そのときの距離・向き。ここからバネで根元に戻る
    var release: (date: Date, distance: CGFloat, angle: CGFloat)?
    /// 動物スキン: 離したあと、動物が向きを変え、道を駆け上がって丸へ戻る。nil なら水と同じバネで戻る
    var animalReturn: AnimalReturn?

    /// 離してから根元に届くまでの時間
    var impactTime: CGFloat { animalReturn.map { $0.turn + $0.run + $0.hop } ?? ReleaseSpring().impactTime }

    var distance: CGFloat { hypot(cursor.x - origin.x, cursor.y - origin.y) }
    /// 根元からこの距離より近くで離すと取り消し。時間はこの外から数える(出たところが最短の時間)
    var cancelDistance: CGFloat { max(20, rootRadius * 3) }
    var isInCancelZone: Bool { distance < cancelDistance }
    /// 左へ引いているか。動物の向き(`facesLeft`)と同じく、アイコンの真下から 4pt 越えたときだけ変わる
    var pulledLeft: Bool { facesLeft == Tuning.shared.animalHeadsOut }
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
        let impactTime = self.impactTime
        if t < impactTime {
            // 動物は道を駆け上がって戻る(描くのは `CarriedAnimal`)。届くまでは離れているとみなす
            if animalReturn != nil { return (max(1, release.distance * (1 - t / impactTime)), release.angle, 1, 0) }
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

    /// 引っ張り始め。座標はこのモデルの面(左上原点)のもの
    func reset(origin: CGPoint, radius: CGFloat, colors: Water.Colors, animal: Animal?, ink: NSColor, trailColor: NSColor,
               canvas: CGSize, maxDistance: CGFloat) {
        self.canvas = canvas
        self.origin = origin
        cursor = origin
        rootRadius = radius
        topColor = Color(nsColor: colors.top)
        bottomColor = Color(nsColor: colors.bottom)
        self.ink = Color(nsColor: ink)
        self.animal = animal
        self.trailColor = trailColor
        inkColor = ink
        self.maxDistance = maxDistance
        seconds = TimeMapping.minSeconds
        release = nil
        animalReturn = nil
        swingAngle = 0
        lastMove = .distantPast
        facesLeft = false
        facingChanged = .distantPast
        isDragging = true
        isVisible = true
    }

    /// カーソルが動いた。つままれた動物の揺れと向きも変える
    func move(to cursor: CGPoint, at now: Date) {
        let dx = cursor.x - self.cursor.x
        let target = min(max(dx * 0.05, -0.7), 0.7)
        swingAngle = swing(at: now) * 0.7 + target * 0.3
        lastMove = now
        self.cursor = cursor
        // 動物は引っ張った方(調整パネルでオフならアイコンの方)を向く。
        // 真下あたりで向きがばたつかないよう、アイコンの真下から 4pt 越えてから向きを変える
        let home = origin.x - cursor.x
        let out = Tuning.shared.animalHeadsOut
        let toRight = out ? home < -4 : home > 4
        let toLeft = out ? home > 4 : home < -4
        if (facesLeft && toRight) || (!facesLeft && toLeft) {
            facesLeft.toggle()
            facingChanged = now
        }
    }

    /// 離した。根元へ戻る動き(動物は道を駆け上がる)を決め、戻って収まるまでの秒を返す。
    /// - Parameters:
    ///   - landing: タイマーが始まるとき、動物がかがんで入ったあとに出るメニューバーの画像の、絵をずらす量
    ///     (`StatusIcon.revealed` の keep で左へずれる分。動いているカプセルに入るなら 0)。
    ///     nil ならタイマーは始まらず、動物は丸の中に座る
    ///   - reduceMotion: 視差効果を減らすなら、動物は器へ飛び込むときに弧を描かない
    @discardableResult
    func letGo(landing: CGFloat?, reduceMotion: Bool = false, at now: Date) -> TimeInterval {
        // 動物は道を駆け上がって戻る。遠いほど少し長く走る
        if let animal, distance > 30 {
            let facing = AnimalCarry.facing(self, at: now)
            let carry = AnimalCarry.carry(animal, model: self, distance: distance, angle: angle,
                                          swing: swing(at: now) + 0.08 * CGFloat(sin(now.timeIntervalSinceReferenceDate * 3)),
                                          facing: facing)
            let end = animal.holdFeet.applying(carry.transform)
            // 道を駆け上がる向きが、今向いている向きと同じなら振り返らないので、向きを変える時間は短い
            let start = AnimalCarry.ringPoint(center: origin, radius: rootRadius, toward: end)
            let control = AnimalCarry.control(start, end)
            let runsLeft = AnimalCarry.runsLeft(from: end, to: start, facing: facing)
            // 足は進んだ道のりに合わせて動かす。道の真ん中の大きさで、道の終わりまでに進む形の数を決める
            let middle = AnimalCarry.point(start, control, end, 0.5)
            let middleScale = AnimalCarry.base(animal, rootRadius: rootRadius)
                * AnimalCarry.grow(animal, hypot(middle.x - origin.x, middle.y - origin.y))
            let endPhase = animal.crouchIndex + AnimalCarry.length(start, control, end) / (animal.stride * middleScale)
            let hop: CGFloat = 0.3
            animalReturn = AnimalReturn(
                turn: runsLeft == (facing < 0) ? 0.22 : 0.32,
                run: min(max(0.7 + distance / 300, 0.8), 1.5),
                hop: hop,
                runsLeft: runsLeft,
                endPhase: endPhase,
                landing: landing,
                arc: reduceMotion ? 0 : 1,
                at: carry.at,
                anchor: carry.anchor,
                scale: carry.scale,
                sway: carry.sway,
                facing: facing,
                end: end
            )
        }
        release = (now, distance, angle)
        isDragging = false
        return settleTime
    }

    /// 根元に戻って弾みが収まるまでの時間。
    /// 離してから、本物のアイコンに入れ替えてタイマーが始まるまで。
    /// 水は根元に戻って弾んでから `settleDelay` だけ待つ。
    /// 動物がかがんで入ったときは、器の中で `animalSettleDelay` だけ待ってから入れ替える(初期値は 0 で、すぐ入れ替える)
    var settleTime: TimeInterval {
        if animalReturn?.landing != nil { return TimeInterval(impactTime + Tuning.shared.animalSettleDelay) }
        return TimeInterval(impactTime + Tuning.shared.settleDelay)
    }

    /// ある時刻の、つままれた動物の揺れ。カーソルが止まると振れながら収まる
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
    func begin(root: NSPoint, radius: CGFloat, colors: Water.Colors, ink: NSColor, trailColor: NSColor, screen: NSScreen) {
        pending.forEach { $0.cancel() }
        pending = []
        screenFrame = screen.frame
        let panel = self.panel ?? makePanel()
        panel.setFrame(screen.frame, display: true)

        model.reset(
            origin: toCanvas(root),
            radius: radius,
            colors: colors,
            animal: Preferences.shared.activeSkin.animal,
            ink: ink,
            trailColor: trailColor,
            canvas: screen.frame.size,
            maxDistance: max(120, root.y - screen.frame.minY - Tuning.shared.bottomMargin)
        )
        lastHapticDistance = 0
        lastSeconds = TimeMapping.minSeconds
        wasInCancelZone = true
        panel.orderFrontRegardless()
    }

    func update(mouse: NSPoint) {
        model.move(to: toCanvas(mouse), at: Date())
        let seconds = TimeMapping.seconds(progress: Double(model.progress), exponent: Double(Tuning.shared.exponent))
        if seconds != model.seconds { model.seconds = seconds }
        playHaptics(seconds: seconds)
    }

    /// - Parameters:
    ///   - landing: タイマーが始まるとき、動物がかがんで入ったあとに出るメニューバーの画像の、絵をずらす量
    ///     (`StatusIcon.revealed` の keep で左へずれる分。動いているカプセルに入るなら 0)。
    ///     nil ならタイマーは始まらず、動物は丸の中に座る
    ///   - reduceMotion: 視差効果を減らすなら、動物は器へ飛び込むときに弧を描かない
    func end(landing: CGFloat? = nil, reduceMotion: Bool = false) {
        let starts = !model.isInCancelZone
        let settle = model.letGo(landing: landing, reduceMotion: reduceMotion, at: Date())
        // 根元に戻ってぷるんと収まったら、本物のアイコンに入れ替える。タイマーはそこから数え始める
        if starts {
            store.start(seconds: model.seconds, after: settle)
        }
        schedule(after: settle) { [weak self] in
            guard let self else { return }
            self.model.isVisible = false
            self.panel?.orderOut(nil)
            self.onSettled?()
        }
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
            DragOverlayFrame(model: model, date: context.date)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(model.isVisible ? 1 : 0)
        .allowsHitTesting(false)
    }
}

/// ある時刻の、引っ張る形の 1 コマ。ペイウォールの見本は、自分の時計でこれを描く(テストでもコマごとに描いて確かめる)
struct DragOverlayFrame: View {
    let model: DragModel
    let date: Date
    /// 引っ張っている間に出す時間(nil なら出さない。ペイウォールの見本では出さない)
    var label: LabelStyle? = .full

    enum LabelStyle {
        /// 合計時間と終了時刻(本物)
        case full
        /// 合計時間だけを小さく(初回の案内)
        case compact
    }

    var body: some View {
        let shape = model.shape(at: date)
        let origin = model.origin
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
            rootShift: shape.shift,
            rootCorner: PullShape.rootCorner(distance: shape.distance, rootRadius: model.rootRadius, corner: tuning.iconCorner)
        )
        ZStack(alignment: .topLeading) {
            if let animal = model.animal {
                CarriedAnimal(animal: animal, model: model, origin: origin, shape: shape, date: date)
            } else {
                pull.fill(gradient(origin: origin, distance: shape.distance, angle: shape.angle))
            }

            // 取り消しになる所では時間を出さない(離しても始まらないことが分かる)
            if let label, model.isDragging, !model.isInCancelZone {
                switch label {
                case .full: fullLabel
                case .compact: compactLabel
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

    /// 合計時間と終了時刻。置き場所は `DragLabelPlacement`
    private var fullLabel: some View {
        let place = DragLabelPlacement.frame(size: CGSize(width: 160, height: 46),
                                             gap: model.rootRadius * Tuning.shared.tipRatio + 14, model: model)
        return TimeLabel(seconds: model.seconds)
            .frame(width: place.frame.width, alignment: place.onLeft ? .trailing : .leading)
            .position(x: place.frame.midX, y: place.frame.midY)
    }
}

extension DragOverlayFrame {
    /// 合計時間だけ。置き場所は `DragLabelPlacement`
    fileprivate var compactLabel: some View {
        let place = DragLabelPlacement.frame(size: CGSize(width: 60, height: 18),
                                             gap: model.rootRadius * Tuning.shared.tipRatio + 8, model: model)
        return Text(verbatim: TimeFormat.duration(model.seconds))
            .font(.system(size: 13, design: .rounded).monospacedDigit())
            .foregroundStyle(.secondary)
            .fixedSize()
            .frame(width: place.frame.width, alignment: place.onLeft ? .trailing : .leading)
            .position(x: place.frame.midX, y: place.frame.midY)
    }
}

/// 引っ張っている間の時間の表示の置き場所(オーバーレイの座標、y は下向き)。
/// 水の首や運ぶ動物はカーソルよりアイコン側にいるので、表示は引っ張った向きの側(左へ引けば左、右や真下なら右)に、
/// カーソルの高さで置く。その側が画面に入りきらないときは、反対の側の、矢印より下に置く
/// (反対の側には動物がいるが、動物は真横に引いたときでも、カーソルの高さから体の幅の半分ほどしか下に出ない)
enum DragLabelPlacement {
    /// 下に置くとき、カーソルの高さから表示の上端までの長さ。矢印(先から下へ約 19pt)と動物にかからない
    static let belowCursor: CGFloat = 24

    static func frame(size: CGSize, gap: CGFloat, model: DragModel) -> (frame: CGRect, onLeft: Bool) {
        let cursor = model.cursor
        let fitsLeft = cursor.x - gap - size.width >= 0
        let fitsRight = cursor.x + gap + size.width <= model.canvas.width
        let preferLeft = model.pulledLeft
        let fits = preferLeft ? fitsLeft : fitsRight
        let onLeft = fits ? preferLeft : !preferLeft
        let top = fits ? cursor.y - size.height / 2 : cursor.y + belowCursor
        let x = onLeft ? cursor.x - gap - size.width : cursor.x + gap
        return (CGRect(x: x, y: top, width: size.width, height: size.height), onLeft)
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
            Text("→ " + TimeFormat.clock((TimeFormat.fixedNow ?? Date()).addingTimeInterval(TimeInterval(seconds))))
                .font(.system(size: 16, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
