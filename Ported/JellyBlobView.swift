import SwiftUI

/// 水滴のような不定形ブロブ。待機時は 1 つのゆらぐ円、引っ張ると「源(細い首)+ 丸いバルブ」の
/// ペンダントドロップ(垂れ下がる水滴)になる。2 円をメタボールで滑らかに接続し、引っ張るほど
/// 首が細く長く伸びる。`phase` を時間で進めることで輪郭が静かに揺らぐ。
struct JellyShape: Shape {
    /// 0 = 真円(源とバルブが一致), 1 = 最大に伸びた水滴。
    var stretch: CGFloat
    /// 引っ張り方向(ラジアン)。0=右, π/2=下。
    var angle: CGFloat = .pi / 2
    /// 輪郭ゆらぎの位相。時間で進めると形が滑らかに変化する。
    var phase: CGFloat = 0
    /// 表面波の振幅(0.0〜1.0)。リリース直後などにゆらぎを増幅する。
    var ripple: CGFloat = 0
    /// stretch=1 のとき小玉が本体から離れる距離。画面高に応じて呼び出し側が決める。
    var maxStretch: CGFloat = BlobMetrics.defaultMaxStretch

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(stretch, phase) }
        set {
            stretch = newValue.first
            phase = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let o = CGPoint(x: rect.midX, y: rect.midY)
        // 基準半径は描画フレーム(reach で伸縮)に依存させず固定。
        // フレームに連動させると引っ張るたびに玉自体が膨張してしまう。
        let baseR = BlobMetrics.base / 2
        let s = max(0, min(stretch, 1))
        // 序盤をやや速く伸ばし、早めに 2 円を分離させて首を細くする。
        let reach = BlobMetrics.reach(s, maxStretch: maxStretch)

        // 待機(ほぼ真円)はゆらぎ付きの単一円。
        if reach < 1 {
            return wobblyCircle(center: o, radius: baseR)
        }

        let between = angle
        let c1 = o // 本体(中央に残る大きい玉。時間・光沢はここ)
        let c2 = CGPoint(x: o.x + cos(between) * reach, y: o.y + sin(between) * reach) // 引っ張られる小玉
        let r1 = baseR * (1 - 0.10 * s) // 本体は大きさを保つ(最大10%減)
        let r2 = baseR * (1 - 0.65 * s) // 引っ張られる側は早めに小さくなる(最大65%減)
        let d = reach

        // 片方がもう片方に内包される極端な場合はバルブのみ描く。
        if d <= abs(r1 - r2) {
            return wobblyCircle(center: c2, radius: r2)
        }

        let u1 = acosClamped((r1 * r1 + d * d - r2 * r2) / (2 * r1 * d))
        let u2 = acosClamped((r2 * r2 + d * d - r1 * r1) / (2 * r2 * d))
        let maxSpread = acosClamped((r1 - r2) / d)
        let v: CGFloat = 0.70 // 接続点の広がり(大きいほど首が太く、キレにくい)

        let angle1 = between + u1 + (maxSpread - u1) * v
        let angle2 = between - u1 - (maxSpread - u1) * v
        let angle3 = between + .pi - u2 - (.pi - u2 - maxSpread) * v
        let angle4 = between - .pi + u2 + (.pi - u2 - maxSpread) * v

        let p1 = vec(c1, angle1, r1)
        let p2 = vec(c1, angle2, r1)
        let p3 = vec(c2, angle3, r2)
        let p4 = vec(c2, angle4, r2)

        // 首のハンドル長(引っ張るほど短くなり、細く締まる)。
        let totalR = r1 + r2
        let d2c = min(v * 2.6, dist(p1, p3) / totalR)
        let d2 = d2c * min(1, d * 2 / totalR)
        let h1 = vec(p1, angle1 - .pi / 2, r1 * d2)
        let h3 = vec(p3, angle3 + .pi / 2, r2 * d2)
        let h4 = vec(p4, angle4 - .pi / 2, r2 * d2)
        let h2 = vec(p2, angle2 + .pi / 2, r1 * d2)

        var path = Path()
        path.move(to: p1)
        // 首の片側(源 → バルブ)
        path.addCurve(to: p3, control1: h1, control2: h3)
        // バルブ本体(首と反対=丸い底側を回る)
        appendArc(&path, center: c2, radius: r2,
                  from: angle3, to: adjustedEnd(from: angle3, to: angle4, through: between))
        // 首のもう片側(バルブ → 源)
        path.addCurve(to: p2, control1: h4, control2: h2)
        // 源本体(首と反対=上側を回る)
        appendArc(&path, center: c1, radius: r1,
                  from: angle2, to: adjustedEnd(from: angle2, to: angle1, through: between + .pi))
        path.closeSubpath()
        return path
    }

    // MARK: - 形状ヘルパー

    /// 輪郭のゆらぎ(複数の正弦波を重ねた微小な半径変化)。
    /// 表面波(ripple)があるときは振幅を増幅し、波立ちを表現する。
    private func wob(_ a: CGFloat) -> CGFloat {
        let base = 0.022 * sin(3 * a + phase)
            + 0.015 * sin(5 * a - phase * 0.8)
            + 0.010 * sin(2 * a + phase * 1.4)
        return base * (1 + 2.4 * ripple)
    }

    private func vec(_ c: CGPoint, _ a: CGFloat, _ r: CGFloat) -> CGPoint {
        CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
    }

    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func acosClamped(_ x: CGFloat) -> CGFloat {
        acos(max(-1, min(1, x)))
    }

    /// `from`→`end` の弧が `through` の向きを通るよう、end を ±2π 補正して返す。
    private func adjustedEnd(from start: CGFloat, to end: CGFloat, through: CGFloat) -> CGFloat {
        for k in [0, -1, 1, -2, 2] {
            let cand = end + CGFloat(k) * 2 * .pi
            let lo = min(start, cand), hi = max(start, cand)
            guard hi - lo <= 2 * .pi + 0.001 else { continue }
            for m in -2...2 {
                let th = through + CGFloat(m) * 2 * .pi
                if th >= lo && th <= hi { return cand }
            }
        }
        return end
    }

    /// 円弧をゆらぎ付きの折れ線でサンプリングして追加する(始点は既存の現在点を使う)。
    private func appendArc(_ path: inout Path, center c: CGPoint, radius r: CGFloat,
                           from: CGFloat, to: CGFloat) {
        let steps = max(8, Int(abs(to - from) / (.pi / 40)))
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let a = from + (to - from) * t
            // 首との継ぎ目(t=0,1)でゆらぎを 0 にテーパーし、段差(エッジ)を防ぐ。
            let taper = sin(.pi * t)
            let rr = r * (1 + wob(a) * taper)
            path.addLine(to: CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr))
        }
    }

    private func wobblyCircle(center c: CGPoint, radius r: CGFloat) -> Path {
        var path = Path()
        let steps = 90
        for i in 0...steps {
            let a = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let rr = r * (1 + wob(a))
            let p = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}

/// Blob の寸法計算。View と画面レイアウトの双方で共有する。
enum BlobMetrics {
    /// 待機/真円時の基準サイズ。
    /// Mac 版: 調整パネルから変えられるようにする。
    static var base: CGFloat { Tuning.shared.blobBase }
    /// 画面高に対する blob 上端位置の比率(TimerScreen のレイアウトと共有)。
    static let verticalAnchor: CGFloat = 0.32
    /// 画面高が取れない場面(プレビュー等)で使う従来値。iPhone 15 Pro 相当。
    static let defaultMaxStretch: CGFloat = 372

    /// 引っ張りで小玉が本体から離れる最大距離。
    /// 60 分(最大)時に先端の玉が画面下端ギリギリに収まるよう、
    /// 画面高(セーフエリア内)から算出する。iPhone 15 Pro(759pt)で従来値 372 に一致。
    static func maxStretch(screenHeight: CGFloat) -> CGFloat {
        let centerToBottom = screenHeight * (1 - verticalAnchor) - base / 2
        let tipRadius = base / 2 * 0.35 // 最大伸長時の小玉半径(JellyShape の r2 と対応)
        let overshoot: CGFloat = 11 // セーフエリア下端をわずかに越え、物理下端ギリギリまで使う
        return max(160, centerToBottom - tipRadius + overshoot)
    }

    /// 小玉の中心が本体から離れる距離。序盤をやや速く伸ばす。
    static func reach(_ progress: CGFloat, maxStretch: CGFloat) -> CGFloat {
        let s = max(0, min(progress, 1))
        return pow(s, 0.8) * maxStretch
    }
}

/// Blob 各層の配置計算。ViewBuilder の型推論負荷を避けるため、通常のイニシャライザで
/// まとめて計算しておく。
private struct BlobGeometry {
    let stretch: CGFloat
    let angle: CGFloat
    /// 小玉が本体から離れる距離。
    let reach: CGFloat
    /// 描画フレーム。引っ張りで伸びた小玉まで収まるよう reach に応じて拡げる
    /// (待機時は base のまま小さく保ち、ガラス描画の負荷を抑える)。
    let render: CGFloat
    /// 底の集光のサイズ係数。位相でゆっくり呼吸させる。
    let causticSize: CGFloat
    /// 底の集光の位置。引っ張った先の小玉のリム右下へ移動する。
    let caustic: CGPoint
    /// 鏡面ハイライトの中心。待機時は左上、引っ張るほど逆側へ補間し、
    /// 水面の光のように位相でごくわずかに漂わせる。
    let specCenter: CGPoint

    init(stretch s: CGFloat, angle: CGFloat, phase: CGFloat, maxStretch: CGFloat) {
        self.stretch = s
        self.angle = angle
        let base = BlobMetrics.base
        let reach = BlobMetrics.reach(s, maxStretch: maxStretch)
        self.reach = reach
        self.render = base + 2 * reach + 20
        let dir = CGPoint(x: cos(angle), y: sin(angle))
        // 位置は小玉の縮小に追従させつつ、サイズはゆるやかにだけ縮めて消えないようにする。
        let r2v = base / 2 * (1 - 0.65 * s)
        self.causticSize = (1 - 0.35 * s) * (1 + 0.06 * sin(phase * 0.9))
        let rimDir: CGFloat = 0.9
        self.caustic = CGPoint(
            x: dir.x * reach + cos(rimDir) * r2v * 0.84,
            y: dir.y * reach + sin(rimDir) * r2v * 0.84
        )
        let r1v = base / 2 * (1 - 0.10 * s)
        let specBase = CGPoint(x: -base * 0.17, y: -base * 0.20)
        let specOpp = CGPoint(x: -dir.x * r1v * 0.5, y: -dir.y * r1v * 0.5)
        let driftX = base * 0.010 * sin(phase * 0.5)
        let driftY = base * 0.010 * cos(phase * 0.42)
        self.specCenter = CGPoint(
            x: specBase.x * (1 - s) + specOpp.x * s + driftX,
            y: specBase.y * (1 - s) + specOpp.y * s + driftY
        )
    }
}

/// 半透明の水ブロブ。`pullProgress`/`isDragging`/`isRunning` を受け取り、
/// 形・透明度・ハイライト・影を連動させる。輪郭は常にゆっくり変形する。
struct JellyBlobView: View {
    var pullProgress: CGFloat
    var pullAngle: CGFloat = .pi / 2
    var isDragging: Bool
    var isRunning: Bool
    /// 直近のリリース記録。表面波の励起に使う。
    var release: PullRelease?
    /// 最大に引いたときの伸び量。画面高に応じて呼び出し側が決める。
    var maxStretch: CGFloat = BlobMetrics.defaultMaxStretch

    /// 慣性追従・表面波のシミュレータ。フレームごとに時間を進める。
    @State private var dynamics = BlobDynamics()

    /// 輪郭ゆらぎの速さ(rad/秒)。小さいほど静かに変化する。
    private let morphSpeed: CGFloat = 0.6

    var body: some View {
        TimelineView(.animation) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let phase = CGFloat(now) * morphSpeed
            // 生のジェスチャ値を目標に、バネで追従した値を形に使う(慣性・ぷるん)。
            let _ = dynamics.update(targetStretch: pullProgress, targetAngle: pullAngle, now: now)
            let g = BlobGeometry(stretch: min(dynamics.stretch, 1), angle: dynamics.angle, phase: phase, maxStretch: maxStretch)
            let s = g.stretch
            let angle = g.angle
            let shape = JellyShape(stretch: s, angle: angle, phase: phase, ripple: dynamics.ripple, maxStretch: maxStretch)
            let render = g.render
            let base = BlobMetrics.base
            let causticSize = g.causticSize
            let caustic = g.caustic
            let specCenter = g.specCenter
            ZStack {
                // 層1: 接地シャドウ。形をそのまま塗ってぼかし、下へ落とす(形に完全追従)。
                shape
                    .fill(Color(red: 0.42, green: 0.47, blue: 0.62))
                    .frame(width: render, height: render)
                    .opacity(0.20)
                    .blur(radius: 18)
                    .offset(y: 16)
                // 層1.5: 底の集光。ガラスを通った光が漏れる現象。本体玉のリム付近に置く。
                // 水の輪郭(shape)でクリップし、引っ張り方向によらず外へはみ出さないようにする。
                Ellipse()
                    .fill(Color.white.opacity(0.40))
                    .frame(width: base * 0.24 * causticSize, height: base * 0.1 * causticSize)
                    .blur(radius: max(6, 9 * causticSize))
                    .offset(x: caustic.x, y: caustic.y)
                    .frame(width: render, height: render)
                    .mask { shape }
                // 層2: 屈折させる光の地模様。中央の本体玉に乗せ、水と同じ形でクリップする。
                causticsSource(phase: phase)
                    .frame(width: render, height: render)
                    .mask { shape }
                // 層3: 純正 Liquid Glass。後ろ(層2と背景)を屈折させ、フチ光り・反射を描く。
                // Mac 版: Liquid Glass は macOS 26 以降のみ。それより前は淡い水色で塗る。
                if #available(macOS 26.0, *) {
                    GlassEffectContainer {
                        Color.clear
                            .frame(width: render, height: render)
                            .glassEffect(.clear.interactive(), in: shape)
                    }
                } else {
                    shape
                        .fill(Palette.blobTint.opacity(0.35))
                        .frame(width: render, height: render)
                }
                // 層4: 鏡面ハイライト(主光点+副光点は一組)。引っ張りの逆側へ移動しつつ軸方向に少し伸ばす。
                specularSource
                    .frame(width: render, height: render)
                    .rotationEffect(.radians(-Double(angle)))
                    .scaleEffect(x: 1 + s * 0.35, y: 1 - s * 0.06, anchor: .center)
                    .rotationEffect(.radians(Double(angle)))
                    .offset(x: specCenter.x, y: specCenter.y)
                    .mask { shape }
                // 層5: リムライト。輪郭そのものをストロークして発光させる(形に追従)。
                shape
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.7), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.5
                    )
                    .frame(width: render, height: render)
                    .blur(radius: 0.4)
                // 層6: 底フチの集光グロー。屈折した光が底の輪郭に集まり、下側だけ明るく光る。
                shape
                    .stroke(
                        LinearGradient(
                            colors: [Color.clear, Color.white.opacity(0.8)],
                            startPoint: .center,
                            endPoint: .bottom
                        ),
                        lineWidth: 2.4
                    )
                    .frame(width: render, height: render)
                    .blur(radius: 2)
            }
        }
        .frame(width: BlobMetrics.base, height: BlobMetrics.base)
        .onChange(of: release) { _, newValue in
            // リリースの強さに応じて表面波を励起する(ぷるん + 波立ち)。
            guard let newValue else { return }
            dynamics.excite(0.35 + newValue.progress * 0.65)
        }
    }

    /// 層2。ガラスが屈折させる、水の中の光の地模様。左上から光が差し込む想定で
    /// ハイライトを左上に集中させ、右下を淡く沈ませて球状の立体感を出す。
    /// 位相でゆっくり漂わせ、「中身が液体である」印象を強める。
    private func causticsSource(phase: CGFloat) -> some View {
        let d = BlobMetrics.base
        return ZStack {
            Circle().fill(Palette.accent.opacity(0.22))
                .frame(width: d * 0.55).blur(radius: 16)
                .offset(
                    x: d * (0.16 + 0.020 * sin(phase * 0.70)),
                    y: d * (0.18 + 0.016 * cos(phase * 0.55))
                )
            Circle().fill(Color.white.opacity(0.32))
                .frame(width: d * 0.42).blur(radius: 14)
                .offset(
                    x: d * (-0.16 + 0.018 * sin(phase * 0.50 + 1.7)),
                    y: d * (-0.16 + 0.020 * cos(phase * 0.62 + 0.6))
                )
            Circle().fill(Palette.blobTint.opacity(0.3))
                .frame(width: d * 0.3).blur(radius: 12)
                .offset(
                    x: d * (-0.02 + 0.024 * sin(phase * 0.45 + 3.1)),
                    y: d * (-0.02 + 0.022 * cos(phase * 0.40 + 1.2))
                )
        }
    }

    /// 層4。ガラスの上に乗せる鏡面ハイライト。主光点をローカル原点に置き、副光点をその右上に。
    /// クラスタの実際の配置位置は呼び出し側の `specCenter` オフセットで決める。
    private var specularSource: some View {
        let d = BlobMetrics.base
        return ZStack {
            Ellipse().fill(Color.white.opacity(0.9))
                .frame(width: d * 0.24, height: d * 0.16)
                .rotationEffect(.degrees(-32))
                .blur(radius: 4)
            Circle().fill(Color.white.opacity(0.75))
                .frame(width: d * 0.07)
                .blur(radius: 3.5)
                .offset(x: d * 0.13, y: -d * 0.09)
        }
    }
}

