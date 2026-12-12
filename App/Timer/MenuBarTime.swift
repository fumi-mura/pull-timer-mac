import Foundation

/// メニューバーに出す残り時間。幅を取らないよう、長いときは細かい単位を省く。
enum MenuBarTime {
    enum SecondsStyle {
        /// 1 時間未満で秒を出す: 1h05 / 59:59 / 0:45
        case underHour
        /// 1 分未満で秒を出す: 1h05 / 12m / 45s
        case underMinute
    }

    static func text(_ seconds: Int, style: SecondsStyle) -> String {
        let seconds = max(0, seconds)
        // 分は切り上げる(残り 59 秒を「0 分」と見せない)
        let minutesUp = (seconds + 59) / 60
        if seconds >= 3600 || (style == .underMinute && minutesUp >= 60) {
            return String(format: "%dh%02d", minutesUp / 60, minutesUp % 60)
        }
        switch style {
        case .underHour:
            return String(format: "%d:%02d", seconds / 60, seconds % 60)
        case .underMinute:
            return seconds >= 60 ? "\(minutesUp)m" : "\(seconds)s"
        }
    }
}
