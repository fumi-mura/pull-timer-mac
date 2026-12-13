import SwiftUI

/// Pro の機能の設定(水の色・休憩・色の入れ替え・マスコット)。設定画面とペイウォールで同じものを使う。
/// ペイウォールを開いている間はお試しで本物のメニューバーに効くので、ここで選んだものがそのまま見える。
struct ProSettings: View {
    @Bindable var preferences: Preferences
    /// Pro の機能に変える前に呼ぶ(設定画面では、Pro でなければペイウォールを開く)
    var willChangeToPro: () -> Void = {}
    /// 項目の横に鍵を出すか(買っていない人の設定画面)
    var showsProMark = false
    /// ペイウォールの中か(下書きなので自分の色は足さない。高さが変わらないようカスタムの色はいつも出す)
    var inPaywall = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            WaterColorPicker(preferences: preferences, willChangeToPro: willChangeToPro, showsProMark: showsProMark,
                             editsPresets: !inPaywall, alwaysShowsCustom: inPaywall)

            breakSettings

            SwapColorsToggle(preferences: preferences, willChangeToPro: willChangeToPro, showsProMark: showsProMark)

            HStack(spacing: 8) {
                Picker("Mascot", selection: Binding(
                    get: { preferences.skin },
                    set: {
                        if $0 != .none { willChangeToPro() }
                        preferences.skin = $0
                    }
                )) {
                    ForEach(Skin.allCases) { skin in
                        Text(skin.title).tag(skin)
                    }
                }
                .fixedSize()
                .selectableTitle("Mascot")
                if showsProMark { ProMark() }
            }
        }
    }

    /// 休憩。名前が長い言語でも切れないよう、休憩の長さは次の行に置く
    private var breakSettings: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SelectableToggle("Start a Break When a Timer Ends", isOn: Binding(
                    get: { preferences.breakEnabled },
                    set: {
                        if $0 { willChangeToPro() }
                        preferences.breakEnabled = $0
                    }
                ))
                if showsProMark { ProMark() }
            }
            Picker("Break Length", selection: $preferences.breakMinutes) {
                ForEach(Preferences.breakChoices, id: \.self) { minutes in
                    Text(verbatim: TimeFormat.spoken(minutes * 60)).tag(minutes)
                }
            }
            .fixedSize()
            .selectableTitle("Break Length")
            .padding(.leading, 20)
            .disabled(!preferences.breakEnabled)
            BreakColorPicker(preferences: preferences)
                .padding(.leading, 20)
                .disabled(!preferences.breakEnabled)
                .opacity(preferences.breakEnabled ? 1 : 0.4)
        }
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
