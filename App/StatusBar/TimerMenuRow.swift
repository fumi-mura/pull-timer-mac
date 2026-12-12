import AppKit

/// メニューの中のタイマー 1 行。
/// - 動いているタイマー: 名前・残り時間・キャンセル
/// - 終わったタイマー: 名前・終わった時刻・もう一度
/// 名前を押すと名前を変えられる。
/// 普通のメニュー項目は押すとメニューが閉じるので、行そのものをビューにして、
/// キャンセルを押してもメニューを開いたまま続けて取り消せるようにする。
final class TimerMenuRow: NSView {
    enum Kind {
        case running
        case finished
    }

    let timerID: UUID
    let kind: Kind
    private let nameButton: NSButton
    private let timeLabel = NSTextField(labelWithString: "")
    private let actionButton: NSButton
    private let onAction: (UUID) -> Void
    private let onRename: (UUID) -> Void

    init(timer: RunningTimer, kind: Kind, onAction: @escaping (UUID) -> Void, onRename: @escaping (UUID) -> Void) {
        timerID = timer.id
        self.kind = kind
        self.onAction = onAction
        self.onRename = onRename
        let actionTitle = kind == .running ? String(localized: "Cancel") : String(localized: "Restart")
        actionButton = NSButton(title: actionTitle, target: nil, action: nil)
        nameButton = NSButton(title: timer.name, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 280, height: 26))

        nameButton.bezelStyle = .inline
        nameButton.isBordered = false
        nameButton.alignment = .left
        nameButton.font = NSFont.systemFont(ofSize: 13)
        nameButton.contentTintColor = kind == .running ? .labelColor : .secondaryLabelColor
        nameButton.lineBreakMode = .byTruncatingTail
        nameButton.target = self
        nameButton.action = #selector(rename)
        nameButton.setAccessibilityLabel(timer.name)
        nameButton.setAccessibilityHelp(String(localized: "Rename Timer"))
        nameButton.toolTip = String(localized: "Rename Timer")

        timeLabel.font = Fonts.roundedDigits(size: 13, weight: .regular)
        timeLabel.textColor = .secondaryLabelColor
        timeLabel.alignment = .right
        if kind == .finished {
            let text = String(localized: "Ended \(TimeFormat.clock(timer.endDate))")
            timeLabel.stringValue = text
            timeLabel.setAccessibilityLabel(text)
        }

        actionButton.bezelStyle = .inline
        actionButton.isBordered = false
        actionButton.font = NSFont.systemFont(ofSize: 13)
        actionButton.contentTintColor = NSColor(Theme.accent)
        actionButton.target = self
        actionButton.action = #selector(performAction)
        actionButton.setAccessibilityLabel(kind == .running
            ? String(localized: "Cancel \(timer.name)")
            : String(localized: "Restart \(timer.name)"))

        for view in [nameButton, timeLabel, actionButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        nameButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        actionButton.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            nameButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            nameButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            timeLabel.leadingAnchor.constraint(greaterThanOrEqualTo: nameButton.trailingAnchor, constant: 12),
            timeLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            actionButton.leadingAnchor.constraint(equalTo: timeLabel.trailingAnchor, constant: 12),
            actionButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            actionButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func update(remaining: Int) {
        guard kind == .running else { return }
        let text = TimeFormat.duration(remaining)
        if timeLabel.stringValue != text {
            timeLabel.stringValue = text
            timeLabel.setAccessibilityLabel(TimeFormat.spokenRemaining(remaining))
        }
    }

    @objc private func performAction() {
        onAction(timerID)
    }

    @objc private func rename() {
        onRename(timerID)
    }
}
