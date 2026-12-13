import AppKit
import SwiftUI

/// 設定画面。見出しや枠は付けず、余白でまとまりを分ける。
struct SettingsView: View {
    @Bindable var preferences: Preferences
    /// 開発用の項目(調整パネル・初回の案内)を出すか
    var showsDeveloper: Bool
    var openTuningPanel: () -> Void
    var showOnboarding: () -> Void

    @State private var notificationsAllowed = true

    static let supportURL = URL(string: "https://fumi-mura.github.io/pulltimer-mac/support/")!
    static let privacyURL = URL(string: "https://fumi-mura.github.io/pulltimer-mac/privacy/")!

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            WaterColorPicker(preferences: preferences)

            Picker("Skin", selection: $preferences.skin) {
                ForEach(Skin.allCases) { skin in
                    Text(skin.title).tag(skin)
                }
            }
            .fixedSize()

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Show Seconds Under 1 Hour", isOn: $preferences.secondsUnderHour)
                Toggle("Haptic Feedback", isOn: $preferences.hapticsEnabled)
                Toggle("Keep Display On While a Timer Runs", isOn: $preferences.keepDisplayOn)
                // 名前が長い言語でも切れないよう、休憩の長さは次の行に置く
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $preferences.breakEnabled) {
                        Text("Start a Break When a Timer Ends")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Picker("Break Length", selection: $preferences.breakMinutes) {
                        ForEach(Preferences.breakChoices, id: \.self) { minutes in
                            Text(verbatim: TimeFormat.spoken(minutes * 60)).tag(minutes)
                        }
                    }
                    .fixedSize()
                    .padding(.leading, 20)
                    .disabled(!preferences.breakEnabled)
                    BreakColorPicker(preferences: preferences)
                        .padding(.leading, 20)
                        .disabled(!preferences.breakEnabled)
                        .opacity(preferences.breakEnabled ? 1 : 0.4)
                }
                // 終わったタイマーをメニューから消す時刻
                Picker("Clear Finished Timers At", selection: $preferences.historyClearHour) {
                    ForEach(FinishedCleanup.hourChoices, id: \.self) { hour in
                        Text(verbatim: String(format: "%d:00", hour)).tag(hour)
                    }
                }
                .fixedSize()
                Toggle("Open at Login", isOn: Binding(
                    get: { preferences.launchAtLogin },
                    set: { preferences.setLaunchAtLogin($0) }
                ))
                if !notificationsAllowed {
                    Button("Allow Notifications") {
                        NotificationScheduler.shared.openSettings()
                    }
                }
            }

            // 開発用の項目は製品の設定と見分けられるよう、例外として見出しを付ける
            if showsDeveloper {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Developer")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button("Tuning Panel", action: openTuningPanel)
                        Button("Show Onboarding", action: showOnboarding)
                    }
                }
            }

            HStack(spacing: 14) {
                Text(verbatim: Self.versionText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Link("Support", destination: Self.supportURL)
                Link("Privacy Policy", destination: Self.privacyURL)
            }
            .font(.system(size: 11, design: .rounded))
        }
        .font(.system(size: 13, design: .rounded))
        .padding(24)
        .frame(width: 380, alignment: .leading)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private func refresh() {
        preferences.refreshLaunchAtLogin()
        NotificationScheduler.shared.refreshStatus { allowed in
            notificationsAllowed = allowed
        }
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Pull Timer \(version) (\(build))"
    }
}

/// 設定のウインドウ。メニューバーだけのアプリなので、開くときはアプリを前に出す。
final class SettingsWindowController {
    private var window: NSWindow?
    private let openTuningPanel: () -> Void
    private let showOnboarding: () -> Void

    init(openTuningPanel: @escaping () -> Void, showOnboarding: @escaping () -> Void) {
        self.openTuningPanel = openTuningPanel
        self.showOnboarding = showOnboarding
    }

    func show() {
        // 開発中はいつも、配布版では option キーを押しながら開いたときだけ、開発用の項目を出す
        #if DEBUG
        let showsDeveloper = true
        #else
        let showsDeveloper = NSEvent.modifierFlags.contains(.option)
        #endif
        let view = SettingsView(
            preferences: .shared,
            showsDeveloper: showsDeveloper,
            openTuningPanel: openTuningPanel,
            showOnboarding: showOnboarding
        )
        let window = window ?? {
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = String(localized: "Settings")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            return w
        }()
        (window.contentViewController as? NSHostingController<SettingsView>)?.rootView = view
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
