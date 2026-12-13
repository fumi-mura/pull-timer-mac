import CoreGraphics
import Foundation

/// メニューバーの水の動き: 揺れ・注ぐ・残り 1 分の一揺れ・休憩の色への切り替え。
/// きっかけ(タイマーが増えた・終わった など)を受け取り、時刻を渡すとその時の水面と色の混ぜ具合を返す。
/// 「視差効果を減らす」のときに動かさないのは、呼ぶ側で決める。
final class WaterMotion {
    /// 揺れが収まるまで、注がれ終わるまで、色が移り終わるまでの時間(秒)
    static let sloshDuration: TimeInterval = 2.6
    static let pourDuration: TimeInterval = 1.0
    static let colorShiftDuration: TimeInterval = 0.9

    /// 水面の揺れ。きっかけごとに強さと始まった時刻を持ち、時間とともに収まる
    private var sloshes: [(start: Date, strength: CGFloat)] = []
    /// 新しいタイマーの波が注がれ始めた時刻
    private var pourStart: Date?
    private var lastMinutePulse: Date?
    /// 水の色の切り替え。0 がふだんの色、1 が休憩の色。切り替わるときは from から to へ混ぜていく
    private var colorShift: (from: CGFloat, to: CGFloat, start: Date) = (0, 0, .distantPast)

    var isSloshing: Bool { !sloshes.isEmpty }
    var isPouring: Bool { pourStart != nil }

    func slosh(strength: CGFloat, at now: Date = Date()) {
        sloshes.append((now, strength))
    }

    func pour(at now: Date = Date()) {
        pourStart = now
    }

    /// 収まった揺れと注ぎ終わった水を片付ける。残り 1 分は 10 秒ごとに大きく一揺れ
    func update(at now: Date, frontRemaining: Int?, pulses: Bool) {
        sloshes.removeAll { now.timeIntervalSince($0.start) > Self.sloshDuration }
        if let start = pourStart, now.timeIntervalSince(start) > Self.pourDuration { pourStart = nil }
        if let seconds = frontRemaining, seconds <= 60, pulses {
            if lastMinutePulse.map({ now.timeIntervalSince($0) >= 10 }) ?? true {
                lastMinutePulse = now
                sloshes.append((now, 0.8))
            }
        } else {
            lastMinutePulse = nil
        }
    }

    /// その時の水面。傾きはシーソーのように左右に振れて、約 2 秒で収まる。
    /// - Parameters:
    ///   - strength: 揺れの大きさ(1 が標準)
    ///   - frontRemaining: 一番早く終わるタイマーの残りの秒。残り 10 秒は揺れ続ける
    func wave(at now: Date, strength: CGFloat, frontRemaining: Int?) -> StatusIcon.Wave {
        var wave = StatusIcon.Wave.still
        for slosh in sloshes {
            let t = CGFloat(now.timeIntervalSince(slosh.start))
            let decay = exp(-t / 0.9) * slosh.strength * strength
            wave.tilt += 3.2 * decay * cos(t * 5.5)
            wave.amplitude += 1.4 * decay
        }
        wave.phase = CGFloat(now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)) * 7
        if let seconds = frontRemaining, seconds <= 10 {
            wave.amplitude = max(wave.amplitude, 1.0 * strength)
        }
        if let pourStart {
            // 下から注がれて、少し行き過ぎてから落ち着く
            let t = CGFloat(now.timeIntervalSince(pourStart))
            wave.pour = max(0, 1 - exp(-t / 0.16) * cos(t * 7))
        }
        return wave
    }

    /// 色の混ぜ具合(0: ふだんの色 → 1: 休憩の色)。target が変わったら、今の色から 0.9 秒かけて移る
    /// (immediately なら、すぐ変える)。started は、ここで切り替えを始めたか
    func colorShift(toward target: CGFloat, at now: Date, immediately: Bool) -> (value: CGFloat, started: Bool) {
        let t = now.timeIntervalSince(colorShift.start) / Self.colorShiftDuration
        let eased = CGFloat(t >= 1 ? 1 : (t <= 0 ? 0 : (1 - cos(t * .pi)) / 2))
        let value = colorShift.from + (colorShift.to - colorShift.from) * eased
        guard target != colorShift.to else { return (value, false) }
        colorShift = (immediately ? target : value, target, now)
        return (colorShift.from, true)
    }

    func isShiftingColor(at now: Date) -> Bool {
        now.timeIntervalSince(colorShift.start) < Self.colorShiftDuration
    }
}
