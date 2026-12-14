import AppKit
import UserNotifications
import os

/// 完了通知。開始時に OS へ予約しておくので、アプリが落ちても届く。
final class NotificationScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationScheduler()

    /// 通知が断られていないか。false のときだけ、メニューと設定画面に「通知を許可」を出す。
    /// まだ聞いていないときは true(最初のタイマーを始めたときにシステムが聞くので、先に設定アプリへ案内しない)
    private(set) var isAuthorized = true

    private var center: UNUserNotificationCenter { .current() }

    /// 通知の［＋5分］が押されたとき(タイマーの ID)
    var onExtend: ((UUID) -> Void)?

    static let categoryID = "timer"
    static let extendActionID = "extend"

    /// 起動時に呼ぶ。通知の許可は、起動した直後ではなく最初のタイマーを始めたときに求める(理由が伝わりやすい)
    func activate() {
        center.delegate = self
        let extend = UNNotificationAction(identifier: Self.extendActionID, title: String(localized: "Extend 5 min"), options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.categoryID, actions: [extend], intentIdentifiers: [], options: []),
        ])
        refreshStatus()
    }

    /// まだ許可を聞いていなければ聞いてから、then を呼ぶ
    private func withAuthorization(_ then: @escaping () -> Void) {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return then() }
            self.center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                Log.notify.debug("authorization granted: \(granted, privacy: .public) error: \(String(describing: error), privacy: .public)")
                self.refreshStatus()
                then()
            }
        }
    }

    /// 許可の状態を読み直す。設定アプリで変えたあとにも呼ぶ。
    func refreshStatus(_ completion: ((Bool) -> Void)? = nil) {
        center.getNotificationSettings { settings in
            Log.notify.debug("""
            settings: authorization \(settings.authorizationStatus.rawValue, privacy: .public), \
            alert \(settings.alertSetting.rawValue, privacy: .public), \
            sound \(settings.soundSetting.rawValue, privacy: .public), \
            style \(settings.alertStyle.rawValue, privacy: .public), \
            timeSensitive \(settings.timeSensitiveSetting.rawValue, privacy: .public)
            """)
            let authorized = settings.authorizationStatus != .denied
            DispatchQueue.main.async {
                self.isAuthorized = authorized
                completion?(authorized)
            }
        }
    }

    /// 断ったあと、タイマーが終わったときに［通知を許可］を出したか(一度だけ出す)
    private static let permissionOfferedKey = "notificationPermissionOffered"

    /// タイマーが終わったときに［通知を許可］を出すか: 断っていて、まだ一度も出していない
    var shouldOfferPermission: Bool {
        !isAuthorized && !UserDefaults.standard.bool(forKey: Self.permissionOfferedKey)
    }

    func didOfferPermission() {
        UserDefaults.standard.set(true, forKey: Self.permissionOfferedKey)
    }

    /// 通知の許可の状態(設定画面の「通知」の行に使う)
    enum Permission { case notAsked, allowed, denied }

    func permission(_ completion: @escaping (Permission) -> Void) {
        center.getNotificationSettings { settings in
            let permission: Permission = switch settings.authorizationStatus {
            case .notDetermined: .notAsked
            case .denied: .denied
            default: .allowed
            }
            DispatchQueue.main.async { completion(permission) }
        }
    }

    /// まだ聞いていなければシステムの許可の確認を出し、聞いたあとならシステム設定の通知の画面を開く
    /// (まだ聞いていないアプリは、システム設定の通知の一覧に出てこないため)
    func askOrOpenSettings(_ completion: @escaping () -> Void = {}) {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else {
                DispatchQueue.main.async {
                    self.openSettings()
                    completion()
                }
                return
            }
            self.center.requestAuthorization(options: [.alert, .sound]) { _, _ in
                self.refreshStatus { _ in completion() }
            }
        }
    }

    /// システム設定の、このアプリの通知の画面を開く。
    func openSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")
            ?? URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
        NSWorkspace.shared.open(url)
    }

    func schedule(_ timer: RunningTimer) {
        let content = UNMutableNotificationContent()
        content.title = timer.name
        // 終わったことは分かりきっているので、設定した長さだけを出す(25分 / 1時間30分 / 45秒)
        content.body = TimeFormat.spoken(timer.duration)
        content.sound = .default
        content.categoryIdentifier = Self.categoryID
        // 集中モード中でも届ける。正式には Time Sensitive の権限が必要(試作では未設定)。
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, timer.endDate.timeIntervalSinceNow),
            repeats: false
        )
        let request = UNNotificationRequest(identifier: timer.id.uuidString, content: content, trigger: trigger)
        withAuthorization { [center] in
            center.add(request) { error in
                if let error {
                    Log.notify.error("schedule failed: \(String(describing: error), privacy: .public)")
                } else {
                    Log.notify.debug("scheduled \(timer.name, privacy: .public) in \(Int(trigger.timeInterval), privacy: .public)s")
                }
            }
            self.refreshStatus()
        }
    }

    func cancel(_ id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        Log.notify.debug("will present \(notification.request.content.title, privacy: .public)")
        return [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == Self.extendActionID,
              let id = UUID(uuidString: response.notification.request.identifier) else { return }
        Log.notify.debug("extend from notification")
        await MainActor.run { self.onExtend?(id) }
    }
}
