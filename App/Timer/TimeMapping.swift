import Foundation

/// 引っ張った距離(最大距離に対する割合)から設定時間(秒)を求める。
///
/// Pull Timer(iOS)と同じく距離の累乗カーブを使い、近いうちは秒単位で細かく、
/// 離れるほど一気に長い時間まで届くようにする。1 分未満は 1 秒、10 分未満は 10 秒、それ以上はいつも 1 分ごと。
enum TimeMapping {
    static let minSeconds = 10
    static let maxSeconds = 12 * 3600

    /// 節目。またいだときは触覚を少し強くする。
    static let milestones = [60, 600, 3600]

    static func seconds(progress: Double, exponent: Double = 3) -> Int {
        let p = min(max(progress, 0), 1)
        let raw = Double(minSeconds) + Double(maxSeconds - minSeconds) * pow(p, exponent)
        return snap(Int(raw.rounded()))
    }

    static func snap(_ seconds: Int) -> Int {
        let unit: Int
        switch seconds {
        case ..<60: unit = 1
        case ..<600: unit = 10
        default: unit = 60
        }
        let snapped = Int((Double(seconds) / Double(unit)).rounded()) * unit
        return min(max(snapped, minSeconds), maxSeconds)
    }
}
