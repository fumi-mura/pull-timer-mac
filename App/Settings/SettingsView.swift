import AppKit
import SwiftUI

/// 設定画面。ふつうの macOS の設定と同じく、まとまりを薄い箱で囲んで短い名前を付け、行は左に名前、右端にコントロール。
struct SettingsView: View {
    @Bindable var preferences: Preferences
    /// 開発用の項目(調整パネル・初回の案内)を出すか
    var showsDeveloper: Bool
    var openTuningPanel: () -> Void
    var showOnboarding: () -> Void
    /// ペイウォールを開く。渡すのは最初に選んでおくもの(nil なら今の設定のまま)
    var openPaywall: (ProChoices?) -> Void

    @State private var notificationsAllowed = true


    static let supportURL = URL(string: "https://fumi-mura.github.io/pulltimer-mac/support/")!
    static let privacyURL = URL(string: "https://fumi-mura.github.io/pulltimer-mac/privacy/")!

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ProSettings(
                preferences: preferences,
                willChangeToPro: willChangeToPro,
                showsProMark: !preferences.pro.isPurchased
            )

            SettingsGroup("General") {
                // 終わったタイマーをメニューから消す時刻
                SettingRow("Clear Finished Timers At") {
                    Picker("Clear Finished Timers At", selection: $preferences.historyClearHour) {
                        ForEach(FinishedCleanup.hourChoices, id: \.self) { hour in
                            Text(verbatim: String(format: "%d:00", hour)).tag(hour)
                        }
                    }
                }
                RowDivider()
                SelectableToggle("Haptic Feedback", isOn: $preferences.hapticsEnabled)
                RowDivider()
                SelectableToggle("Keep Display On While a Timer Runs", isOn: $preferences.keepDisplayOn)
                RowDivider()
                SelectableToggle("Open at Login", isOn: Binding(
                    get: { preferences.launchAtLogin },
                    set: { preferences.setLaunchAtLogin($0) }
                ))
                if !notificationsAllowed {
                    RowDivider()
                    Button("Allow Notifications") {
                        NotificationScheduler.shared.openSettings()
                    }
                    .settingRowPadding()
                }
            }

            // Pro を買っていなければ、ペイウォールと同じ形で、色の付いたボタン(ペイウォールを開く)と、その下に薄く購入の復元
            if !preferences.pro.isPurchased {
                VStack(spacing: 10) {
                    Button { openPaywall(nil) } label: {
                        Text(verbatim: "Pull Timer Pro")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(Theme.accent)
                    Button("Restore Purchase") { Task { await preferences.pro.restore() } }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .disabled(preferences.pro.isBusy)
            }

            // 開発用の項目。Xcode や TestFlight で動いているときも、無料と Pro を切り替えられるように出す
            if showsDeveloper || preferences.pro.canTry {
                SettingsGroup("Developer") {
                    HStack(spacing: 10) {
                        Button("Tuning Panel", action: openTuningPanel)
                        Button("Show Onboarding", action: showOnboarding)
                    }
                    .settingRowPadding()
                    if preferences.pro.canTry {
                        RowDivider()
                        // 無料と Pro を切り替えて、ペイウォールや鍵の出方を試す(Xcode・TestFlight・Debug ビルドだけ)
                        SettingRow("Plan") {
                            Picker("Plan", selection: Binding(
                                get: { preferences.pro.isPurchased },
                                set: { preferences.pro.tryPurchased = $0 }
                            )) {
                                Text("Free").tag(false)
                                Text(verbatim: "Pro").tag(true)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 14) {
                Text(verbatim: Self.versionText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                QuietLink("Support", destination: Self.supportURL)
                QuietLink("Privacy Policy", destination: Self.privacyURL)
            }
            .font(.system(size: 11, design: .rounded))
        }
        .font(.system(size: 13, design: .rounded))
        // 設定の名前や版を選んでコピーできるように(`SettingRow`・`SelectableToggle`)
        .textSelection(.enabled)
        .padding(24)
        .frame(width: 440, alignment: .leading)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    /// 買っていない人が Pro の項目を選んだ: 設定は今のまま(メニューバーに出ているもの)にして、
    /// 選んだものを入れたペイウォールを開く。値が変わったあとで写すので、次の一巡で行う
    private func willChangeToPro() {
        guard !preferences.pro.isPurchased else { return }
        let before = ProChoices(preferences)
        DispatchQueue.main.async {
            let wanted = ProChoices(preferences)
            before.restore(to: preferences)
            openPaywall(wanted)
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

/// 目立たせないリンク。ふだんは版の表示と同じ薄い文字で、カーソルを乗せると下線と指のカーソルでリンクだとわかる
private struct QuietLink: View {
    let title: LocalizedStringKey
    let destination: URL
    @State private var hovering = false

    init(_ title: LocalizedStringKey, destination: URL) {
        self.title = title
        self.destination = destination
    }

    var body: some View {
        Link(destination: destination) {
            Text(title)
                .underline(hovering)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { inside in
            hovering = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }
}

/// 設定のウインドウ。メニューバーだけのアプリなので、開くときはアプリを前に出す。
final class SettingsWindowController {
    private var window: NSWindow?
    private let openTuningPanel: () -> Void
    private let showOnboarding: () -> Void
    private let openPaywall: (ProChoices?) -> Void

    init(openTuningPanel: @escaping () -> Void, showOnboarding: @escaping () -> Void,
         openPaywall: @escaping (ProChoices?) -> Void) {
        self.openTuningPanel = openTuningPanel
        self.showOnboarding = showOnboarding
        self.openPaywall = openPaywall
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
            showOnboarding: showOnboarding,
            openPaywall: openPaywall
        )
        let window = window ?? NSWindow.utility(title: String(localized: "Settings"), rootView: view)
        (window.contentViewController as? NSHostingController<SettingsView>)?.rootView = view
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
