import AppKit
import SwiftUI
import XCTest
@testable import PullTimerMac

/// App Store のスクリーンショットを作るための書き出し(CI では build/screenshots に出し、成果物として受け取る)。
/// 書き出せない所(手元の Mac のサンドボックスの中など)では飛ばす。
@MainActor
final class ScreenshotTests: XCTestCase {
    /// リポジトリの build/screenshots
    static let outputDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("build/screenshots")

    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "ScreenshotTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        do {
            try FileManager.default.createDirectory(at: Self.outputDirectory, withIntermediateDirectories: true)
        } catch {
            throw XCTSkip("cannot write screenshots: \(error)")
        }
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - 試し: どの描き方で部品がきちんと描けるか

    func testProbe() throws {
        let preferences = Preferences(defaults: defaults, pro: Pro(defaults: defaults, purchased: true))
        let store = TimerStore(defaults: defaults, preferences: preferences, notifications: SilentNotifications())
        store.start(seconds: 1500, name: "Focus")
        store.start(seconds: 180, name: "Tea")
        let keyboard = MenuKeyboard()
        keyboard.entry = "1h30"

        for language in ["en", "ja"] {
            let locale = Locale(identifier: language)
            let menu = MenuPanelView(store: store, notificationsAllowed: true, actions: .silent, keyboard: keyboard)
                .environment(\.locale, locale)
            try write(menu, width: MenuPanelView.width, name: "probe-menu-\(language)")

            let model = FinishPromptModel()
            model.timerName = "Focus"
            model.breakPending = true
            model.asksNotifications = true
            let prompt = FinishPromptView(model: model, extend: {}, skip: {}, allowNotifications: {})
                .environment(\.locale, locale)
            try write(prompt, width: FinishPromptView.width, name: "probe-finish-\(language)")

            let settings = SettingsView(preferences: preferences, showsDeveloper: false, openTuningPanel: {},
                                        showOnboarding: {}, openPaywall: { _ in })
                .environment(\.locale, locale)
            try write(settings, width: 440, name: "probe-settings-\(language)")
        }
    }

    // MARK: - 書き出し

    /// 2 通りで書き出して比べる: 窓に置いて描く(AppKit の部品も描ける)と、ImageRenderer
    private func write<V: View>(_ view: V, width: CGFloat, name: String) throws {
        let measured = NSHostingController(rootView: view).sizeThatFits(in: NSSize(width: width, height: 4000))
        let size = NSSize(width: ceil(measured.width), height: ceil(measured.height))
        let framed = view
            .frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor))
        try save(Self.hosted(framed, size: size), name: "\(name)-hosted")
        let renderer = ImageRenderer(content: framed)
        renderer.scale = 2
        if let image = renderer.cgImage {
            try save(NSBitmapImageRep(cgImage: image), name: "\(name)-renderer")
        }
    }

    /// 画面の外の窓に置いて、2 倍の細かさで描く
    static func hosted<V: View>(_ view: V, size: NSSize, scale: CGFloat = 2) -> NSBitmapImageRep {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.orderOut(nil)
        return rep
    }

    private func save(_ rep: NSBitmapImageRep, name: String) throws {
        guard let data = rep.representation(using: .png, properties: [:]) else { return XCTFail("no png for \(name)") }
        try data.write(to: Self.outputDirectory.appendingPathComponent("\(name).png"))
    }
}

/// 通知を出さない
private final class SilentNotifications: TimerNotifications {
    func schedule(_ timer: RunningTimer) {}
    func cancel(_ id: UUID) {}
}

private extension MenuPanelController.Actions {
    static var silent: Self {
        Self(cancel: { _ in }, restart: { _ in }, remove: { _ in }, rename: { _, _ in }, start: { _ in },
             openSettings: {}, openNotificationSettings: {}, quit: {})
    }
}
