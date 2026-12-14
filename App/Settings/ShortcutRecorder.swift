import AppKit
import SwiftUI

/// メニューを開くキーを決めるボタン。押すと「キーを押してください」になり、次に押した組み合わせを記録する。
/// Esc でやめる。⌘ ⌥ ⌃ のどれかがない組み合わせ(ファンクションキーは別)は鳴らして待ち続ける。左の ⓧ で消す
struct ShortcutRecorder: View {
    @Bindable var preferences: Preferences
    @State private var monitor: Any?

    private var recording: Bool { monitor != nil }

    var body: some View {
        HStack(spacing: 6) {
            // 消すボタンはキーの左。行の右端(ボタンの右端)をほかの行とそろえる
            if preferences.startShortcut != nil, !recording {
                Button {
                    preferences.startShortcut = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(Text("Clear Shortcut"))
                .accessibilityLabel(Text("Clear Shortcut"))
            }
            Button {
                if recording { stop() } else { start() }
            } label: {
                Group {
                    if recording {
                        Text("Press Keys")
                    } else if let shortcut = preferences.startShortcut {
                        Text(verbatim: shortcut.display)
                            .font(.system(size: 13, design: .rounded))
                    } else {
                        Text("Record Shortcut")
                    }
                }
                .frame(minWidth: 120)
            }
            .accessibilityLabel(Text("Keyboard Shortcut"))
            .accessibilityValue(recording ? Text("Press Keys") : preferences.startShortcut.map { Text(verbatim: $0.display) } ?? Text("Record Shortcut"))
        }
        .onDisappear(perform: stop)
        // 設定の窓から離れたら(閉じたときも)やめる。記録したままだと、ほかの所のキーまで止めてしまう
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        preferences.recordingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(KeyShortcut.usedModifiers)
            if event.keyCode == 53, flags.isEmpty {
                stop()
            } else if let shortcut = KeyShortcut(event: event) {
                preferences.startShortcut = shortcut
                stop()
            } else {
                NSSound.beep()
            }
            // 記録している間のキーは、ほかの所(⌘Q や ⌘W も)へ渡さない
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        preferences.recordingShortcut = false
    }
}
