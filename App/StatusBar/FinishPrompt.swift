import AppKit
import SwiftUI

/// タイマーが終わって弾けたあと、アイコンの下に出る小さなパネル。
/// - 休憩がオンなら「休憩まで 5」と数え、何もしなければ 0 で休憩が始まる。［＋5分］［休憩しない］を選べる
/// - 休憩がオフ(または終わったのが休憩)なら、［＋5分］だけを少しの間出して消える
/// アプリを前面に出さないので、ほかの作業の邪魔をしない。うっかり押して休憩が消えないよう、
/// どこを押しても取り消しにはせず、ボタンだけで選ぶ。
final class FinishPromptController {
    struct Actions {
        var extend: (RunningTimer) -> Void
        var startBreak: (RunningTimer) -> Void
    }

    static let breakCountdown = 5
    /// 休憩がないとき［＋5分］を出しておく秒数
    static let extendOnlyDuration: TimeInterval = 6

    private var panel: KeyPanel?
    private var timer: RunningTimer?
    private var breakPending = false
    private var ticker: Timer?
    private var actions: Actions?
    private let model = FinishPromptModel()

    var isShown: Bool { panel != nil }

    func show(for timer: RunningTimer, breakPending: Bool, actions: Actions, below rect: NSRect, on screen: NSScreen) {
        // 前のパネルが出ていたら、選ばれなかったものとして決める
        commitDefault()
        self.timer = timer
        self.breakPending = breakPending
        self.actions = actions
        model.timerName = timer.name
        model.breakPending = breakPending
        model.secondsLeft = Self.breakCountdown

        let view = FinishPromptView(
            model: model,
            extend: { [weak self] in self?.choose { $0.extend($1) } },
            skip: { [weak self] in self?.choose { _, _ in } }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        let panel = MenuChrome.makePanel(content: hosting)
        self.panel = panel
        MenuChrome.fit(panel, rootView: view, width: FinishPromptView.width, anchorTop: NSPoint(x: rect.midX, y: rect.minY - 4), screen: screen)
        panel.orderFrontRegardless()

        let announcement = breakPending
            ? String(localized: "\(timer.name) ended. Break in \(Self.breakCountdown) seconds.")
            : String(localized: "\(timer.name) ended")
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: announcement,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])

        let started = Date()
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self else { return }
            let elapsed = Date().timeIntervalSince(started)
            if self.breakPending {
                let left = max(0, Self.breakCountdown - Int(elapsed))
                if self.model.secondsLeft != left { self.model.secondsLeft = left }
                if elapsed >= TimeInterval(Self.breakCountdown) { self.commitDefault() }
            } else if elapsed >= Self.extendOnlyDuration {
                self.commitDefault()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    /// ボタンが選ばれなかったときの動き: 休憩を待っていれば始める。パネルを閉じる
    func commitDefault() {
        guard let timer, let actions else { return }
        let startBreak = breakPending
        close()
        if startBreak { actions.startBreak(timer) }
    }

    /// その通知のタイマーのパネルなら、休憩を始めずに閉じる(通知の［＋5分］を押したとき)
    func dismiss(for id: UUID) {
        guard timer?.id == id else { return }
        close()
    }

    private func choose(_ action: (Actions, RunningTimer) -> Void) {
        guard let timer, let actions else { return }
        close()
        action(actions, timer)
    }

    private func close() {
        ticker?.invalidate()
        ticker = nil
        panel?.orderOut(nil)
        panel = nil
        timer = nil
        actions = nil
        breakPending = false
    }
}

@Observable
final class FinishPromptModel {
    var timerName = ""
    var breakPending = false
    var secondsLeft = FinishPromptController.breakCountdown
}

struct FinishPromptView: View {
    var model: FinishPromptModel
    var extend: () -> Void
    var skip: () -> Void

    static let width: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(model.timerName) ended")
                    .foregroundStyle(.secondary)
                if model.breakPending {
                    Text("Break in \(model.secondsLeft)")
                        .font(.system(size: 15, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            HStack(spacing: 0) {
                HoverButton(action: extend) {
                    Text("+5 min").foregroundStyle(Theme.accent)
                }
                if model.breakPending {
                    HoverButton(action: skip) {
                        Text("Skip Break").foregroundStyle(Theme.accent)
                    }
                }
            }
        }
        .font(.system(size: 13))
        .padding(5)
        .frame(width: Self.width)
    }
}
