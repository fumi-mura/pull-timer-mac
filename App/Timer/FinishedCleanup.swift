import Foundation

/// 終わったタイマーをメニューに残しておく期間。毎日午前 3 時に消す(夜ふかしの日でも、日付が変わった瞬間には消えない)。
enum FinishedCleanup {
    static let hour = 3

    /// now 以前で一番新しい午前 3 時。これより前に終わったものは消す
    static func cutoff(before now: Date, calendar: Calendar = .current) -> Date {
        guard let today = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) else { return now }
        if today <= now { return today }
        return calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    static func shouldKeep(finishedAt: Date, now: Date, calendar: Calendar = .current) -> Bool {
        finishedAt > cutoff(before: now, calendar: calendar)
    }
}
