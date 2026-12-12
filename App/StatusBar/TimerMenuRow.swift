import AppKit

/// メニューの中のタイマー 1 行。名前・残り時間・キャンセル。
/// 普通のメニュー項目は押すとメニューが閉じるので、行そのものをビューにして、
/// キャンセルを押してもメニューを開いたまま続けて取り消せるようにする。
final class TimerMenuRow: NSView {
    let timerID: UUID
    private let nameLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")
    private let cancelButton: NSButton
    private let onCancel: (UUID) -> Void

    init(timer: RunningTimer, onCancel: @escaping (UUID) -> Void) {
        timerID = timer.id
        self.onCancel = onCancel
        cancelButton = NSButton(title: String(localized: "Cancel"), target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 26))

        nameLabel.stringValue = timer.name
        nameLabel.font = NSFont.systemFont(ofSize: 13)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail

        timeLabel.font = Fonts.roundedDigits(size: 13, weight: .regular)
        timeLabel.textColor = .secondaryLabelColor
        timeLabel.alignment = .right

        cancelButton.bezelStyle = .inline
        cancelButton.isBordered = false
        cancelButton.font = NSFont.systemFont(ofSize: 13)
        cancelButton.contentTintColor = NSColor(Theme.accent)
        cancelButton.target = self
        cancelButton.action = #selector(cancel)
        cancelButton.setAccessibilityLabel(String(localized: "Cancel \(timer.name)"))

        for view in [nameLabel, timeLabel, cancelButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        cancelButton.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            timeLabel.leadingAnchor.constraint(greaterThanOrEqualTo: nameLabel.trailingAnchor, constant: 12),
            timeLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            cancelButton.leadingAnchor.constraint(equalTo: timeLabel.trailingAnchor, constant: 12),
            cancelButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            cancelButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func update(remaining: Int) {
        let text = TimeFormat.duration(remaining)
        if timeLabel.stringValue != text {
            timeLabel.stringValue = text
            timeLabel.setAccessibilityLabel(TimeFormat.spokenRemaining(remaining))
        }
    }

    @objc private func cancel() {
        onCancel(timerID)
    }
}
