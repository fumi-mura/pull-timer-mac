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
        // テストはこのアプリの中で動く。そのときはメニューバーの項目や通知を用意しない
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        NotificationScheduler.shared.activate()
        Pro.shared.start()
        statusController = StatusItemController(store: store)
    }

    /// 動いている最中に Finder などからもう一度開かれたら、設定を出す
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { statusController?.showSettings() }
        return true
    }
}
