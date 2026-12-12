import SwiftUI

@main
struct PullTimerMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // メニューバー常駐アプリなので通常のウィンドウは持たない。
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = TimerStore()
    private var statusController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationScheduler.shared.activate()
        statusController = StatusItemController(store: store)
    }
}
