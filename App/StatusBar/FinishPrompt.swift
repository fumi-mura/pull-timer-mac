import AppKit
import SwiftUI

/// タイマーが終わって弾けたあと、アイコンの下に出る小さなパネル。
/// - 休憩がオンなら、メニューバーのアイコンが 10 から数え(水が注がれて満ちていく)、何もしなければ満ちたところで休憩が始まる。
///   パネルでは［＋5分］［休憩しない］を選べる(数字はパネルには出さない)
/// - 休憩がオフ(または終わったのが休憩)なら、［＋5分］だけを少しの間出して消える
/// アプリを前面に出さないので、ほかの作業の邪魔をしない。うっかり押して休憩が消えないよう、
/// どこを押しても取り消しにはせず、ボタンだけで選ぶ。
final class FinishPromptController {
    struct Actions {
        var extend: (RunningTimer) -> Void
        var startBreak: (RunningTimer) -> Void
    }

    static let breakCountdown = 10
    /// 休憩がないとき［＋5分］を出しておく秒数
    static let extendOnlyDuration: TimeInterval = 6

    private var panel: KeyPanel?
    private var timer: RunningTimer?
    private var breakPending = false
    private var ticker: Timer?
    private var actions: Actions?
    private let model = FinishPromptModel()

    var isShown: Bool { panel != nil }
    /// 休憩までを数えている間だけ、数え始めた時刻。メニューバーのアイコンが数字を出すのに使う
    private(set) var countdownStart: Date?
    /// 数え始め・数字が変わったとき・数え終わったときに呼ぶ(アイコンを描き直す)
    var onCountdownChange: (() -> Void)?

    /// start の時刻にパネルを出し、休憩を待つならそこから数える(弾ける演出が散り終わるころ)
    func show(
        for timer: RunningTimer,
        breakPending: Bool,
        startingAt start: Date,
        actions: Actions,
        below rect: NSRect,
        on screen: NSScreen
    ) {
        // 前のパネルが出ていたら、選ばれなかったものとして決める
        commitDefault()
        self.timer = timer
        self.breakPending = breakPending
        self.actions = actions
        model.timerName = timer.name
        model.breakPending = breakPending
        // アイコンは今から数え始めの時刻を知っておく(弾けたあと、もとの表示に戻らずに数え始める)
        if breakPending {
            countdownStart = start
            onCountdownChange?()
        }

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

        let announcement = breakPending
            ? String(localized: "\(timer.name) ended. Break in \(Self.breakCountdown) seconds.")
            : String(localized: "\(timer.name) ended")
        var lastLeft: Int?
        var appeared = false
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let elapsed = Date().timeIntervalSince(start)
            guard elapsed >= 0 else { return }
            if !appeared {
                appeared = true
                panel.orderFrontRegardless()
                NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                    .announcement: announcement,
                    .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ])
            }
            if self.breakPending {
                let left = max(0, Self.breakCountdown - Int(elapsed))
                if left != lastLeft {
                    lastLeft = left
                    self.onCountdownChange?()
                }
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
        if countdownStart != nil {
            countdownStart = nil
            onCountdownChange?()
        }
    }
}

@Observable
final class FinishPromptModel {
    var timerName = ""
    var breakPending = false
}

struct FinishPromptView: View {
    var model: FinishPromptModel
    var extend: () -> Void
    var skip: () -> Void

    static let width: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(model.timerName) ended")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 4)
            HStack(spacing: 6) {
                Button("+5 min", action: extend)
                if model.breakPending {
                    Button("Skip Break", action: skip)
                }
            }
            .buttonStyle(PromptButtonStyle())
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(width: Self.width)
    }
}

/// 押せることが分かるよう、うすいアクセント色の面を敷いたボタン。乗ると濃く、押すとさらに濃くなる
private struct PromptButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PromptButton(configuration: configuration)
    }

    private struct PromptButton: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Theme.accent.opacity(configuration.isPressed ? 0.36 : hovering ? 0.26 : 0.15))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
        }
    }
}
