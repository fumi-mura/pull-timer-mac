import Foundation
import UserNotifications

/// 完了通知。開始時に OS へ予約しておくので、アプリが落ちても届く。
final class NotificationScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationScheduler()

    private var center: UNUserNotificationCenter { .current() }

    func activate() {
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func schedule(_ timer: RunningTimer) {
        let content = UNMutableNotificationContent()
        content.title = timer.name
        content.body = "時間になりました"
        content.sound = .default
        // 集中モード中でも届ける。正式には Time Sensitive の権限が必要(試作では未設定)。
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, timer.endDate.timeIntervalSinceNow),
            repeats: false
        )
        center.add(UNNotificationRequest(identifier: timer.id.uuidString, content: content, trigger: trigger))
    }

    func cancel(_ id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
