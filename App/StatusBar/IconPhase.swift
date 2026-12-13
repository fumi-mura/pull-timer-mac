import CoreGraphics
import Foundation

/// メニューバーに今出すもの。タイマーの状態だけから決め、スキン(水・動物)によらない。
/// スキンは決まったものを描くだけにして、スキンごとに挙動がずれないようにする。
enum IconPhase: Equatable {
    /// 待機中
    case idle
    /// 動いている(一番早く終わるタイマー)
    case running(StatusIcon.Running)
    /// 終わったとき(`StatusIcon.finishDuration` の間): 縮んでふくらみ、弾けて、次の表示がぷるんと出る。
    /// t は終わってからの秒、width と level は終わったときのカプセルの幅と水位。
    /// next は弾けたあとに出るもの。弾け終わるまでの画像の幅もこれに合わせ、メニューバーの項目を伸び縮みさせない
    case finishing(t: TimeInterval, width: CGFloat, level: CGFloat, next: Next)
    /// 休憩までのカウントダウン。t は数え始めてからの秒、next は数え終わったあとに出るもの(器の幅と水位を合わせる)
    case countdown(t: TimeInterval, next: StatusIcon.Running)

    /// 終わったあとに出るもの
    enum Next: Equatable {
        case idle
        /// ほかに動いているタイマー
        case running(StatusIcon.Running)
        /// 休憩までのカウントダウン(数え終わったあとに出るもの)
        case countdown(StatusIcon.Running)

        /// 出るカプセル(待機中なら nil)
        var capsule: StatusIcon.Running? {
            switch self {
            case .idle: return nil
            case .running(let running), .countdown(let running): return running
            }
        }
    }

    /// - Parameters:
    ///   - running: 動いているタイマーのうち、一番早く終わるもの
    ///   - finish: 終わる動きを始めた時刻と、そのときのカプセルの幅と水位
    ///   - countdownStart: 休憩までのカウントダウンを始める時刻(休憩を待たないなら nil)
    ///   - countdownNext: 数え終わったあとに出るもの
    static func decide(
        now: Date,
        running: StatusIcon.Running?,
        finish: (start: Date, width: CGFloat, level: CGFloat)?,
        countdownStart: Date?,
        countdownNext: StatusIcon.Running?
    ) -> IconPhase {
        // 休憩までの数秒は、ほかのタイマーより先に数字を数える(弾け終わったところから)
        if let countdownStart, now >= countdownStart, let countdownNext {
            return .countdown(t: now.timeIntervalSince(countdownStart), next: countdownNext)
        }
        // 終わる動きの間は、ほかのタイマーが動いていても終わったタイマーのまま
        if let finish {
            let t = now.timeIntervalSince(finish.start)
            if t < StatusIcon.finishDuration {
                let next: Next
                if countdownStart != nil {
                    next = countdownNext.map { .countdown($0) } ?? .idle
                } else {
                    next = running.map { .running($0) } ?? .idle
                }
                return .finishing(t: t, width: finish.width, level: finish.level, next: next)
            }
        }
        return running.map { .running($0) } ?? .idle
    }
}
