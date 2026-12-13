import AppKit
import SwiftUI

/// ペイウォールを出す場所: パネルの上端の中央と画面(メニューバーのアイコンの真下)、メニューバーが暗いか
struct PanelPlacement {
    var point: NSPoint
    var screen: NSScreen
    var darkMenuBar: Bool
}

/// ペイウォール。メニューバーのアイコンの真下に垂れるパネルで出す(設定のウインドウと見分けられるように)。
/// パネルはアプリの地の色(`Theme.base`。明るい・暗いはシステムに合わせる)。見本の上の帯だけをメニューバーの明るさにする。
/// 上に選んでいる Pro の見た目で動く見本(`ProPreview`)を置き、その下で設定画面と同じ部品(`ProSettings`)で選ぶ。
/// ここで選ぶものは設定とは別(開いたときに設定の選択を写した下書き)。買ったら、ここで選んだものを設定にして閉じる。
final class PaywallController {
    private let preferences: Preferences
    private var pro: Pro { preferences.pro }
    private let placement: () -> PanelPlacement?
    private var panel: KeyPanel?
    private var anchorTop = NSPoint.zero
    private var screen: NSScreen?
    /// ペイウォールで選んでいるもの(設定とは別の、使い捨ての置き場)
    private var draft: Preferences?

    private static let draftSuite = "com.fumi.pulltimer.mac.paywall"

    init(preferences: Preferences, placement: @escaping () -> PanelPlacement?) {
        self.preferences = preferences
        self.placement = placement
    }

    /// - Parameter choices: 最初に選んでおくもの(設定画面で押した Pro の項目)。nil なら今の設定のまま
    func show(choices: ProChoices? = nil) {
        if let panel, let draft {
            choices?.restore(to: draft)
            panel.makeKeyAndOrderFront(nil)
            return
        }
        guard let placement = placement() else { return }
        let draft = Self.makeDraft()
        (choices ?? ProChoices(preferences)).restore(to: draft)
        // 初めての人にも、タイマーのあとに休憩が続く流れが見えるよう、休憩はオンで開く(下書きだけ。買うとこのまま設定になる)
        draft.breakEnabled = true
        self.draft = draft
        let view = PaywallView(
            choices: draft,
            pro: pro,
            secondsStyle: preferences.secondsStyle,
            darkMenuBar: placement.darkMenuBar,
            close: { [weak self] in self?.close() },
            purchased: { [weak self] in self?.purchased() },
            resized: { [weak self] size in self?.fit(height: size.height) }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        let panel = MenuChrome.makePanel(content: hosting)
        // 色のパネルやポップアップがこの上に出るよう、メニューより低い高さにする。閉じるのは × と Esc だけ
        panel.level = .floating
        self.panel = panel
        anchorTop = placement.point
        screen = placement.screen
        MenuChrome.fit(panel, rootView: view, width: PaywallView.width, anchorTop: anchorTop, screen: screen)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    /// 設定とは別の置き場。前に開いたときの残りは消しておく
    private static func makeDraft() -> Preferences {
        UserDefaults.standard.removePersistentDomain(forName: draftSuite)
        let defaults = UserDefaults(suiteName: draftSuite) ?? UserDefaults()
        return Preferences(defaults: defaults, pro: Pro(defaults: defaults, purchased: true))
    }

    /// 買えた(または復元できた)。ここで選んだものを設定にして閉じる
    private func purchased() {
        if let draft { ProChoices(draft).restore(to: preferences) }
        close()
    }

    /// 中身の高さが変わったら、上端をアイコンの下にそろえたまま合わせる
    private func fit(height: CGFloat) {
        guard let panel, height > 0 else { return }
        let size = NSSize(width: PaywallView.width, height: ceil(height))
        var frame = NSRect(x: anchorTop.x - size.width / 2, y: anchorTop.y - size.height, width: size.width, height: size.height)
        if let visible = screen?.visibleFrame {
            frame.origin.x = min(max(frame.origin.x, visible.minX + 4), visible.maxX - frame.width - 4)
        }
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        // 透明な角丸のパネルは、大きさを変えたら影を描き直さないと前の大きさの影が残る
        panel.invalidateShadow()
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
        draft = nil
        UserDefaults.standard.removePersistentDomain(forName: Self.draftSuite)
    }
}

/// Pro の機能で選んだもの。設定とペイウォールの下書きの間で写す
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

/// ペイウォールの中身。設定画面と見分けられるよう、例外として大きな名前(Pull Timer Pro)を上に置き、
/// 購入のボタンを幅いっぱいにする。見本・選ぶ部品・購入と復元だけで、説明文は付けない
struct PaywallView: View {
    /// ペイウォールで選んでいるもの(設定とは別)
    @Bindable var choices: Preferences
    var pro: Pro
    var secondsStyle: MenuBarTime.SecondsStyle
    var darkMenuBar: Bool
    var close: () -> Void
    /// 買えた(復元できた)とき
    var purchased: () -> Void
    var resized: (CGSize) -> Void

    static let width: CGFloat = 420
    static let margin: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            // × は名前の高さの真ん中にそろえる
            HStack(alignment: .center) {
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

            // 見本の下は、引っ張った形の下に余白があるので、設定の部品を詰めて置く
            VStack(alignment: .leading, spacing: 4) {
                ProPreview(preferences: choices, secondsStyle: secondsStyle, width: Self.width - Self.margin * 2,
                           margin: Self.margin, darkMenuBar: darkMenuBar)

                // 設定画面と同じ部品(下書きなので、自分の色を足したり消したりしても、買うまで設定には効かない)
                ProSettings(preferences: choices)
            }

            VStack(spacing: 10) {
                if pro.isPurchased {
                    Text("Purchased")
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        Task { if await pro.purchase() { purchased() } }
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
                    Button("Restore Purchase") {
                        Task {
                            await pro.restore()
                            if pro.isPurchased { purchased() }
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .disabled(pro.isBusy)
        }
        .font(.system(size: 13, design: .rounded))
        .textSelection(.enabled)
        .padding(Self.margin)
        .frame(width: Self.width, alignment: .leading)
        .background(Theme.base)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resized($0) }
        .task { if pro.product == nil { await pro.loadProduct() } }
    }
}
