import Foundation

/// 終わったタイマーをメニューに残しておく期間。毎日決まった時刻に消す。
/// 標準は午前 3 時(夜ふかしの日でも、日付が変わった瞬間には消えない)。時刻は設定で選べる
enum FinishedCleanup {
    static let defaultHour = 3
    /// 設定で選べる時刻
    static let hourChoices = [0, 2, 3, 4, 5, 6]

    /// now 以前で一番新しい hour 時。これより前に終わったものは消す
    static func cutoff(before now: Date, hour: Int = defaultHour, calendar: Calendar = .current) -> Date {
        guard let today = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) else { return now }
        if today <= now { return today }
        return calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    static func shouldKeep(finishedAt: Date, now: Date, hour: Int = defaultHour, calendar: Calendar = .current) -> Bool {
        finishedAt > cutoff(before: now, hour: hour, calendar: calendar)
    }
}
