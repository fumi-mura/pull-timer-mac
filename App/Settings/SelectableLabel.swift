import SwiftUI

// 設定の行。ふつうの macOS の設定と同じく、左に名前、右端にスイッチやポップアップを置く(枠では囲まない)。
// 名前は選んでコピーできるようにする(問い合わせや会話で、名前をそのまま貼れるように)。
// コントロールの中の名前は選べないので、コントロールの名前は隠し(読み上げには残る)、選べる文字として左に置く。
// 文字を選べるようにするのは、画面の外側の `.textSelection(.enabled)`。

/// 設定の 1 行: 左に選べる名前(買っていない人には Pro の鍵も)、右端にコントロール
struct SettingRow<Control: View>: View {
    let title: LocalizedStringKey
    let showsProMark: Bool
    let control: Control

    init(_ title: LocalizedStringKey, showsProMark: Bool = false, @ViewBuilder control: () -> Control) {
        self.title = title
        self.showsProMark = showsProMark
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
            if showsProMark { ProMark() }
            Spacer(minLength: 12)
            control
                .labelsHidden()
                .fixedSize()
        }
    }
}

/// 左に選べる名前、右端にスイッチ
struct SelectableToggle: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool
    var showsProMark = false

    init(_ title: LocalizedStringKey, isOn: Binding<Bool>, showsProMark: Bool = false) {
        self.title = title
        _isOn = isOn
        self.showsProMark = showsProMark
    }

    var body: some View {
        SettingRow(title, showsProMark: showsProMark) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

extension View {
    /// 色の見本などの前に、選べる名前を置く
    func selectableTitle(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            Text(title)
            labelsHidden()
        }
    }
}
