import CoreGraphics
import Foundation

/// 引っ張りを離した瞬間の記録。ちぎれ演出(衛星滴)と表面波の励起に使う。
struct PullRelease: Equatable {
    let date: Date
    let progress: CGFloat
    let angle: CGFloat
}

/// Blob の「水の物理」を担うシミュレータ。
///
/// - 慣性追従: 引っ張りベクトル (x, y) をバネ-ダンパーで目標へ追従させる。
///   指より少し遅れて動き、止めた瞬間・離した瞬間に減衰振動(ぷるん)が出る。
///   角度を直接バネにかけると ±π の不連続で破綻するため、2D ベクトルで追従し
///   `stretch` / `angle` を導出する。横方向の揺れも自然に生まれる。
/// - 表面波: `excite` で励起した振幅が指数減衰する。輪郭ゆらぎの増幅に使う。
///
/// View のフレーム更新(TimelineView)から `update` を呼んで時間を進める。
final class BlobDynamics {
    /// バネ剛性(ω² 相当)。大きいほど機敏に追従する。
    private let stiffness: CGFloat
    /// 減衰比 ζ。1 未満で減衰振動になり、小さいほど大きく揺れる。
    private let dampingRatio: CGFloat
    /// 表面波の減衰率(1/秒)。大きいほど早く静まる。
    private let rippleDecay: CGFloat
    /// 数値積分の最大ステップ幅。粗い dt を分割して安定させる。
    private let maxStep: TimeInterval = 1.0 / 120.0
    /// フレーム落ち・復帰時に許容する最大経過時間。これを超えた分は捨てる。
    private let maxFrameGap: TimeInterval = 1.0 / 20.0

    private(set) var x: CGFloat = 0
    private(set) var y: CGFloat = 0
    private var vx: CGFloat = 0
    private var vy: CGFloat = 0
    /// 表面波の振幅(0.0〜1.0)。
    private(set) var ripple: CGFloat = 0

    private var lastTime: TimeInterval?
    private var lastAngle: CGFloat = .pi / 2

    init(stiffness: CGFloat = Tuning.shared.stiffness, dampingRatio: CGFloat = Tuning.shared.dampingRatio, rippleDecay: CGFloat = 3.0) {
        self.stiffness = stiffness
        self.dampingRatio = dampingRatio
        self.rippleDecay = rippleDecay
    }

    /// 追従後の引っ張り量。オーバーシュートで逆側へ振れても符号は持たない。
    var stretch: CGFloat { hypot(x, y) }

    /// 追従後の引っ張り方向(ラジアン)。ほぼ原点では直前の角度を保持する。
    var angle: CGFloat {
        if stretch < 0.005 { return lastAngle }
        return atan2(y, x)
    }

    /// 目標(生のジェスチャ値)に向けて時間を進める。
    func update(targetStretch: CGFloat, targetAngle: CGFloat, now: TimeInterval) {
        let tx = cos(targetAngle) * targetStretch
        let ty = sin(targetAngle) * targetStretch

        guard let last = lastTime else {
            lastTime = now
            return
        }
        var dt = now - last
        lastTime = now
        guard dt > 0 else { return }
        dt = min(dt, maxFrameGap)

        let c = 2 * dampingRatio * sqrt(stiffness)
        var remaining = dt
        while remaining > 0 {
            let h = CGFloat(min(remaining, maxStep))
            remaining -= maxStep
            // セミインプリシット・オイラー法。加速度 → 速度 → 位置の順に更新する。
            vx += (-stiffness * (x - tx) - c * vx) * h
            vy += (-stiffness * (y - ty) - c * vy) * h
            x += vx * h
            y += vy * h
        }
        ripple *= CGFloat(exp(-rippleDecay * dt))

        if stretch >= 0.005 { lastAngle = atan2(y, x) }
    }

    /// 表面波を励起する(離した瞬間・完了時など)。振幅は 1.0 で飽和する。
    func excite(_ strength: CGFloat) {
        ripple = min(1, ripple + max(0, strength))
    }
}
