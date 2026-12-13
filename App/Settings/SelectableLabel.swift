import SwiftUI

// 設定の名前を選んでコピーできるようにする(問い合わせや会話で、名前をそのまま貼れるように)。
// コントロールの中の名前は選べないので、コントロールの名前は隠し(読み上げには残る)、選べる文字として隣に並べる。
// 文字を選べるようにするのは、画面の外側の `.textSelection(.enabled)`。

/// チェックボックスと、その右の選べる名前
struct SelectableToggle: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool

    init(_ title: LocalizedStringKey, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        HStack(spacing: 6) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    /// ポップアップや色の見本の前に、選べる名前を置く
    func selectableTitle(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            Text(title)
            labelsHidden()
        }
    }
}
