import AppKit
import SwiftUI

/// VoiceOver への知らせ
enum VoiceOver {
    /// VoiceOver に読み上げてもらう(VoiceOver を使っていなければ何も起きない)
    static func announce(_ text: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }
}

/// マウスやキーの見張り(NSEvent のモニター)をまとめて持ち、まとめて外す
final class EventMonitors {
    private var tokens: [Any] = []

    /// ほかのアプリの所を押したとき
    func onClickElsewhere(_ action: @escaping () -> Void) {
        if let token = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in action() }) {
            tokens.append(token)
        }
    }

    /// このアプリの中のマウスやキー。nil を返すと、そのできごとはそこで止まる
    func onLocal(_ mask: NSEvent.EventTypeMask, _ handler: @escaping (NSEvent) -> NSEvent?) {
        if let token = NSEvent.addLocalMonitorForEvents(matching: mask, handler: handler) {
            tokens.append(token)
        }
    }

    func removeAll() {
        tokens.forEach(NSEvent.removeMonitor)
        tokens = []
    }
}

extension NSWindow {
    /// 設定や調整パネルのような、閉じるボタンだけの小さな窓(中身は SwiftUI)。閉じても捨てずに使い回す
    static func utility<Content: View>(title: String, rootView: Content, floating: Bool = false) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: rootView))
        window.title = title
        window.styleMask = [.titled, .closable]
        if floating { window.level = .floating }
        window.isReleasedWhenClosed = false
        // 開いたまま別のデスクトップへ移ってから開き直すと、標準では窓のあるデスクトップへ画面ごと移ってしまう。今のデスクトップへ窓を呼ぶ
        window.collectionBehavior = [.moveToActiveSpace]
        window.center()
        return window
    }
}
