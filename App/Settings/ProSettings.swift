import SwiftUI

/// Pro の機能の設定(水の色・休憩・見た目)。まとまりごとに薄い箱で囲む。設定画面とペイウォールで同じものを使う
/// (ペイウォールでは下書きの設定を渡すので、本物の設定やメニューバーには効かない)。
struct ProSettings: View {
    @Bindable var preferences: Preferences
    /// Pro の機能の変え方。買っていない人の設定画面では、設定は変えずに、変えたものを入れたペイウォールを開く
    var proGate: ProGate?
    /// 項目の横に鍵を出すか(買っていない人の設定画面)
    var showsProMark = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup("Water Color") {
                WaterColorPicker(preferences: preferences, proGate: proGate, showsProMark: showsProMark)
            }

            SettingsGroup("Pomodoro") {
                breakSettings
            }

            SettingsGroup("Appearance") {
                SwapColorsToggle(preferences: preferences, proGate: proGate, showsProMark: showsProMark)
                RowDivider()
                SettingRow("Mascot", showsProMark: showsProMark) {
                    Picker("Mascot", selection: Binding(
                        get: { preferences.skin },
                        set: { skin in
                            if skin == .none {
                                preferences.skin = .none
                            } else {
                                preferences.changePro(via: proGate) { $0.skin = skin }
                            }
                        }
                    )) {
                        ForEach(Skin.allCases) { skin in
                            Text(skin.title).tag(skin)
                        }
                    }
                }
            }
        }
    }

    /// 休憩。休憩の長さと色は、休憩がオフなら薄くする
    @ViewBuilder
    private var breakSettings: some View {
        SelectableToggle("Start a Break When a Timer Ends", isOn: Binding(
            get: { preferences.breakEnabled },
            set: { on in
                if on {
                    preferences.changePro(via: proGate) { $0.breakEnabled = true }
                } else {
                    preferences.breakEnabled = false
                }
            }
        ), showsProMark: showsProMark)
        RowDivider()
        Group {
            SettingRow("Break Length") {
                Picker("Break Length", selection: $preferences.breakMinutes) {
                    ForEach(Preferences.breakChoices, id: \.self) { minutes in
                        Text(verbatim: TimeFormat.spoken(minutes * 60)).tag(minutes)
                    }
                }
            }
            RowDivider()
            BreakColorPicker(preferences: preferences)
        }
        .disabled(!preferences.breakEnabled)
        .opacity(preferences.breakEnabled ? 1 : 0.4)
    }
}
/// Pro の機能の印。買っていない人に、買うと使える項目を鍵で示す(お試し中と購入後は出さない)
struct ProMark: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .help(Text(verbatim: "Pull Timer Pro"))
            .accessibilityLabel(Text(verbatim: "Pull Timer Pro"))
    }
}
