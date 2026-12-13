import AppKit
import SwiftUI

/// ペイウォール。開いている間は Pro をお試しで使え、ここで選んだもの(設定画面と同じ部品)が本物のメニューバーに効く。
/// 「10秒のタイマーで試す」で、走る・終わる・休憩までを本物のタイマーで見られる(休憩は短くなる)。
/// 買わずに閉じたら、Pro の選択を開く前に戻し、お試しのタイマーと、それに続く休憩を止める。
final class PaywallController: NSObject, NSWindowDelegate {
    private let store: TimerStore
    private let preferences: Preferences
    private var pro: Pro { preferences.pro }
    private var window: NSWindow?
    /// 開く前の Pro の選択(買わずに閉じたら戻す)
    private var saved: ProChoices?
    /// お試しで始めたタイマー
    private var trialIDs: Set<UUID> = []

    static let trialSeconds = 10

    init(store: TimerStore, preferences: Preferences) {
        self.store = store
        self.preferences = preferences
    }

    func show() {
        if window?.isVisible != true, !pro.isPurchased {
            saved = ProChoices(preferences)
            pro.isTrying = true
        }
        let view = PaywallView(
            preferences: preferences,
            pro: pro,
            tryTimer: { [weak self] in self?.startTrialTimer() }
        )
        let window = window ?? NSWindow.utility(title: "Pull Timer Pro", rootView: view, floating: true)
        (window.contentViewController as? NSHostingController<PaywallView>)?.rootView = view
        window.delegate = self
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        endTrial()
    }

    private func startTrialTimer() {
        store.start(seconds: Self.trialSeconds, name: String(localized: "Trial"))
        if let id = store.timers.last?.id { trialIDs.insert(id) }
    }

    private func endTrial() {
        defer {
            saved = nil
            trialIDs = []
        }
        guard pro.isTrying else { return }
        pro.isTrying = false
        guard !pro.isPurchased else { return }
        saved?.restore(to: preferences)
        for timer in store.timers where trialIDs.contains(timer.id) || timer.followsID.map(trialIDs.contains) == true {
            store.cancel(timer.id)
        }
        for timer in store.finished where trialIDs.contains(timer.id) {
            store.removeFinished(timer.id)
        }
    }
}

/// Pro の機能で選んだもの。ペイウォールを開く前に覚えておき、買わずに閉じたら戻す
struct ProChoices {
    var skin: Skin
    var colorPreset: Int
    var swapColors: Bool
    var customTop: UInt32
    var customBottom: UInt32
    var userPresets: [Water.Preset]
    var breakEnabled: Bool
    var breakMinutes: Int
    var breakColorPreset: Int

    init(_ p: Preferences) {
        skin = p.skin
        colorPreset = p.colorPreset
        swapColors = p.swapColors
        customTop = p.customTop
        customBottom = p.customBottom
        userPresets = p.userPresets
        breakEnabled = p.breakEnabled
        breakMinutes = p.breakMinutes
        breakColorPreset = p.breakColorPreset
    }

    func restore(to p: Preferences) {
        p.userPresets = userPresets
        p.skin = skin
        p.colorPreset = colorPreset
        p.swapColors = swapColors
        p.customTop = customTop
        p.customBottom = customBottom
        p.breakEnabled = breakEnabled
        p.breakMinutes = breakMinutes
        p.breakColorPreset = breakColorPreset
    }
}

/// ペイウォールの中身: 設定画面と同じ Pro の部品、試すボタン、購入と復元。見出しや説明文は付けない
struct PaywallView: View {
    @Bindable var preferences: Preferences
    var pro: Pro
    var tryTimer: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ProSettings(preferences: preferences)

            Button("Try with a 10-Second Timer", action: tryTimer)

            if pro.isPurchased {
                Text("Purchased")
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 12) {
                    Button {
                        Task { await pro.purchase() }
                    } label: {
                        if let product = pro.product {
                            Text("Buy for \(product.displayPrice)")
                        } else {
                            Text("Buy")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .keyboardShortcut(.defaultAction)
                    Button("Restore Purchase") { Task { await pro.restore() } }
                }
                .disabled(pro.isBusy)
            }
        }
        .font(.system(size: 13, design: .rounded))
        .textSelection(.enabled)
        .padding(24)
        .frame(width: 380, alignment: .leading)
        .task { if pro.product == nil { await pro.loadProduct() } }
    }
}
