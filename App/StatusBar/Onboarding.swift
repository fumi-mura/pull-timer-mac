import AppKit
import SwiftUI

/// 初めて起動したとき、アイコンの下に出す案内。
/// メニューバーだけのアプリは起動しても何も出ないので、水玉を引っ張って戻す動きの見本と 1 行の説明で使い方を伝える。
/// 初めてタイマーを始めるか、メニューを開いたら、もう出さない。
/// ほかの所を押したときは閉じるだけで、次に起動したときにもう一度出す。
final class OnboardingController {
    private static let doneKey = "onboardingDone"

    private var panel: KeyPanel?
    private let monitors = EventMonitors()

    static var isDone: Bool { UserDefaults.standard.bool(forKey: doneKey) }

    /// まだ案内を済ませていなければ出す。アイコンが見えない(ノッチに隠れているなど)ときは、画面の上の真ん中に出す
    func showIfNeeded(at placement: PanelPlacement?) {
        guard !Self.isDone, panel == nil, let placement else { return }
        let view = OnboardingView()
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        let panel = MenuChrome.makePanel(content: hosting)
        self.panel = panel
        MenuChrome.fit(panel, rootView: view, width: OnboardingView.width, anchorTop: placement.point, screen: placement.screen)
        panel.orderFrontRegardless()
        VoiceOver.announce(String(localized: "Drag down from the icon to start a timer."))
        // ほかの所を押したら閉じる(済んだことにはしない)
        monitors.onClickElsewhere { [weak self] in self?.close() }
    }

    /// 使い方が伝わった(タイマーを始めた・メニューを開いた)。閉じて、もう出さない
    func finish() {
        guard !Self.isDone else { return }
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        close()
    }

    /// 開発用: 済んだ記録を消す。開いていれば閉じる
    func reset() {
        close()
        UserDefaults.standard.removeObject(forKey: Self.doneKey)
    }

    func close() {
        monitors.removeAll()
        panel?.orderOut(nil)
        panel = nil
    }
}

struct OnboardingView: View {
    static let width: CGFloat = 240

    var body: some View {
        VStack(spacing: 8) {
            // 使い方の見本: アイコンから真下へ引っ張ると時間が出て、離すとカプセルが開いて数え、丸へ戻る。
            // ペイウォールの見本と同じ仕組み(本物の描き方と引っ張る形)なので、本物を直せば案内も同じになる
            ProPreview(preferences: .shared, secondsStyle: Preferences.shared.secondsStyle,
                       width: Self.width - 32, margin: 16, options: .onboarding)
            Text("Drag down from the icon to start a timer.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13, design: .rounded))
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(width: Self.width)
    }
}
