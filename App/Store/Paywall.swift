import AppKit
import SwiftUI

/// ペイウォール。メニューバーのアイコンの真下に垂れるパネルで出す(設定のウインドウと見分けられるように)。
/// 上に選んでいる Pro の見た目で動く見本(`ProPreview`)を置き、その下で設定画面と同じ部品(`ProSettings`)で選ぶ。
/// 選んだものは設定に残るが、買うまではメニューバーには出ない(見本と、設定画面の鍵の付いた項目にだけ出る)。
/// 買うとそのままメニューバーに出るので、パネルを閉じる。
final class PaywallController {
    private let preferences: Preferences
    private var pro: Pro { preferences.pro }
    /// パネルの上端の中央と画面(メニューバーのアイコンの真下)
    private let placement: () -> (point: NSPoint, screen: NSScreen)?
    private var panel: KeyPanel?
    private var anchorTop = NSPoint.zero
    private var screen: NSScreen?

    init(preferences: Preferences, placement: @escaping () -> (point: NSPoint, screen: NSScreen)?) {
        self.preferences = preferences
        self.placement = placement
    }

    func show() {
        if let panel {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        guard let placement = placement() else { return }
        let view = PaywallView(
            preferences: preferences,
            pro: pro,
            close: { [weak self] in self?.close() },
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
    }
}

/// ペイウォールの中身。設定画面と見分けられるよう、例外として大きな名前(Pull Timer Pro)を上に置き、
/// 購入のボタンを幅いっぱいにする。見本・選ぶ部品・購入と復元だけで、説明文は付けない
struct PaywallView: View {
    @Bindable var preferences: Preferences
    var pro: Pro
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

            ProPreview(preferences: preferences)

            ProSettings(preferences: preferences)

            VStack(spacing: 10) {
                if pro.isPurchased {
                    Text("Purchased")
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        Task { if await pro.purchase() { close() } }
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
                            if pro.isPurchased { close() }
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
        .padding(24)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resized($0) }
        .task { if pro.product == nil { await pro.loadProduct() } }
    }
}
