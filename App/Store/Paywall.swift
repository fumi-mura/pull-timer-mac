import AppKit
import SwiftUI

/// ペイウォール。メニューバーのアイコンの真下に垂れるパネルで出し、試した変化がすぐ上のメニューバーに見えるようにする。
/// 開いている間は Pro をお試しで使え、ここで選んだもの(設定画面と同じ部品)が本物のメニューバーに効く。
/// 「10秒のタイマーで試す」で、走る・終わる・休憩までを本物のタイマーで見られる(休憩は短くなる)。
/// 買わずに閉じたら、Pro の選択を開く前に戻し、お試しのタイマーと、それに続く休憩を止める。
final class PaywallController {
    private let store: TimerStore
    private let preferences: Preferences
    private var pro: Pro { preferences.pro }
    /// パネルの上端の中央と画面(メニューバーのアイコンの真下)
    private let placement: () -> (point: NSPoint, screen: NSScreen)?
    private var panel: KeyPanel?
    private var anchorTop = NSPoint.zero
    private var screen: NSScreen?
    /// 開く前の Pro の選択(買わずに閉じたら戻す)
    private var saved: ProChoices?
    /// お試しで始めたタイマー
    private var trialIDs: Set<UUID> = []

    static let trialSeconds = 10

    init(store: TimerStore, preferences: Preferences, placement: @escaping () -> (point: NSPoint, screen: NSScreen)?) {
        self.store = store
        self.preferences = preferences
        self.placement = placement
    }

    func show() {
        if let panel {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        guard let placement = placement() else { return }
        if !pro.isPurchased {
            saved = ProChoices(preferences)
            pro.isTrying = true
        }
        let view = PaywallView(
            preferences: preferences,
            pro: pro,
            tryTimer: { [weak self] in self?.startTrialTimer() },
            close: { [weak self] in self?.close() },
            resized: { [weak self] size in self?.fit(height: size.height) }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        let panel = MenuChrome.makePanel(content: hosting)
        // 色のパネルやポップアップがこの上に出るよう、メニューより低い高さにする。
        // お試しの間にアイコンを引っ張ったりほかの所を押したりしても閉じない(閉じるのは × と Esc だけ)
        panel.level = .floating
        self.panel = panel
        anchorTop = placement.point
        screen = placement.screen
        MenuChrome.fit(panel, rootView: view, width: PaywallView.width, anchorTop: anchorTop, screen: screen)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    /// 中身の高さが変わったら(カスタムの色を開いたなど)、上端をアイコンの下にそろえたまま合わせる
    private func fit(height: CGFloat) {
        guard let panel, height > 0 else { return }
        let size = NSSize(width: PaywallView.width, height: ceil(height))
        var frame = NSRect(x: anchorTop.x - size.width / 2, y: anchorTop.y - size.height, width: size.width, height: size.height)
        if let visible = screen?.visibleFrame {
            frame.origin.x = min(max(frame.origin.x, visible.minX + 4), visible.maxX - frame.width - 4)
        }
        if frame != panel.frame { panel.setFrame(frame, display: true) }
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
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

/// ペイウォールの中身。メニューバーのアイコンから垂れるパネルで、設定画面と見分けられるよう、
/// 例外として大きな名前(Pull Timer Pro)を上に置き、購入のボタンを幅いっぱいにする。
/// 中は設定画面と同じ Pro の部品と、試すボタン、購入と復元。説明文は付けない
struct PaywallView: View {
    @Bindable var preferences: Preferences
    var pro: Pro
    var tryTimer: () -> Void
    var close: () -> Void
    var resized: (CGSize) -> Void

    static let width: CGFloat = 380

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "Pull Timer Pro")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help(Text("Close"))
                .accessibilityLabel(Text("Close"))
            }

            ProSettings(preferences: preferences)

            Button("Try with a 10-Second Timer", action: tryTimer)

            VStack(spacing: 10) {
                if pro.isPurchased {
                    Text("Purchased")
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        Task { await pro.purchase() }
                    } label: {
                        Group {
                            if let product = pro.product {
                                Text("Buy for \(product.displayPrice)")
                            } else {
                                Text("Buy")
                            }
                        }
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(Theme.accent)
                    .keyboardShortcut(.defaultAction)
                    Button("Restore Purchase") { Task { await pro.restore() } }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .disabled(pro.isBusy)
        }
        .font(.system(size: 13, design: .rounded))
        .textSelection(.enabled)
        .padding(24)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resized($0) }
        .task { if pro.product == nil { await pro.loadProduct() } }
    }
}
