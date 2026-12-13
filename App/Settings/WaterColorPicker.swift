import AppKit
import SwiftUI

/// 水の上と下の色を入れ替える(Pro)。設定画面では色と離して置くので、色の選択とは別の部品にしている
struct SwapColorsToggle: View {
    @Bindable var preferences: Preferences
    var proGate: ProGate?
    var showsProMark = false

    var body: some View {
        SelectableToggle("Swap Top and Bottom Colors", isOn: Binding(
            get: { preferences.swapColors },
            set: { on in
                if on {
                    preferences.changePro(via: proGate) { $0.swapColors = true }
                } else {
                    preferences.swapColors = false
                }
            }
        ), showsProMark: showsProMark)
    }
}

/// 水の色を選ぶ。丸い見本を並べ、選んだものは輪で示す。
/// 1 段目は最初から入っている色、2 段目は自分で足した色と、色を足す「＋」。
/// 「＋」を押すと、今の色から始まる自分の色がすぐ足されて選ばれ、その右にまた「＋」が出る。
/// その下に選んでいる色の上と下をいつも出す(高さが変わらないように)。自分の色を選んでいればその場で直り(保存のボタンはない)、
/// 最初からある色を選んでいるときは薄くし、変えるとその色から自分の色が足される。
/// 自分で足した色は、カーソルを乗せると右上に出る × で消せる。見本を右クリックすると色をコピーできる。
/// 設定画面と調整パネルの両方で使う。
struct WaterColorPicker: View {
    @Bindable var preferences: Preferences
    /// 色をコピーしたときに呼ぶ(調整パネルで「コピーしました」を出すため)
    var onCopy: (String) -> Void = { _ in }
    /// Pro の色(最初の色のほかと自分の色)の変え方。買っていない人の設定画面では、変えずにペイウォールを開く
    var proGate: ProGate?
    /// Pro の色(最初の色のほかとカスタム)の見本に鍵を出すか
    var showsProMark = false
    @State private var hoveredIndex: Int?

    private var grid: [GridItem] {
        [GridItem(.adaptive(minimum: 30), spacing: 6, alignment: .leading)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: grid, alignment: .leading, spacing: 8) {
                    ForEach(0..<Water.builtInPresets.count, id: \.self) { index in
                        swatch(index)
                    }
                }
                LazyVGrid(columns: grid, alignment: .leading, spacing: 8) {
                    ForEach(Water.builtInPresets.count...preferences.customIndex, id: \.self) { index in
                        swatch(index)
                    }
                }
            }
            .padding(12)
            RowDivider()
            colorEditor
                .settingRowPadding()
        }
    }

    private func swatch(_ index: Int) -> some View {
        let colors = preferences.colors(preset: index)
        let name = preferences.presetName(index)
        let description = Water.describe(colors)
        let selected = preferences.colorPreset == index
        let isAdd = index == preferences.customIndex
        return Button {
            if index == 0 {
                preferences.colorPreset = 0
            } else if isAdd {
                preferences.changePro(via: proGate) { $0.addPreset() }
            } else {
                preferences.changePro(via: proGate) { $0.colorPreset = index }
            }
        } label: {
            Group {
                if isAdd {
                    addSwatch
                } else {
                    WaterSwatch(colors: colors, diameter: 26, selected: selected)
                }
            }
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            // 買っていない人には、Pro の色に小さな鍵を付ける(最初の色だけが無料)
            if showsProMark, index != 0 {
                Image(systemName: "lock.circle.fill")
                    .font(.system(size: 11))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .secondary)
                    .offset(x: 3, y: 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            if preferences.isUserPreset(index), hoveredIndex == index {
                Button {
                    preferences.removePreset(at: index)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .secondary)
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
                .help(Text("Delete"))
                .accessibilityLabel(Text("Delete"))
            }
        }
        .onHover { inside in
            if inside { hoveredIndex = index } else if hoveredIndex == index { hoveredIndex = nil }
        }
        .accessibilityAction(named: Text("Delete")) {
            if preferences.isUserPreset(index) { preferences.removePreset(at: index) }
        }
        .help(isAdd ? Text("Add Color") : Text(verbatim: "\(name)  \(description)"))
        .accessibilityLabel(isAdd ? Text("Add Color") : Text(verbatim: name))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Copy Colors") { copy("\(name): \(description)") }
            if preferences.isUserPreset(index) {
                Button("Delete", role: .destructive) { preferences.removePreset(at: index) }
            }
        }
    }

    /// 自分の色を足す「＋」
    private var addSwatch: some View {
        Circle()
            .strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2.5]))
            .frame(width: 26, height: 26)
            .overlay(
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            )
    }

    /// 選んでいる色の上と下。自分の色でなければ薄くする
    private var colorEditor: some View {
        let editable = preferences.isUserPreset(preferences.colorPreset)
        return HStack(spacing: 12) {
            ColorPicker("Top", selection: colorBinding(top: true), supportsOpacity: false)
                .selectableTitle("Top")
            ColorPicker("Bottom", selection: colorBinding(top: false), supportsOpacity: false)
                .selectableTitle("Bottom")
        }
        .opacity(editable ? 1 : 0.4)
    }

    private func colorBinding(top: Bool) -> Binding<Color> {
        Binding(
            get: {
                let colors = preferences.selectedColors
                return Color(nsColor: NSColor(hex: top ? colors.top : colors.bottom))
            },
            set: {
                let hex = Water.hexValue(NSColor($0))
                preferences.changePro(via: proGate) {
                    if top {
                        $0.setSelectedColor(top: hex)
                    } else {
                        $0.setSelectedColor(bottom: hex)
                    }
                }
            }
        )
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        onCopy(text)
    }
}

/// 休憩の間の水の色。右端に今の色の小さな見本を置き、押すとふだんの色と同じ見本が並ぶ小さな窓を出す
/// (選んだものは輪で示す。カスタムの「＋」はない)
struct BreakColorPicker: View {
    @Bindable var preferences: Preferences
    @State private var choosing = false

    var body: some View {
        SettingRow("Break Color") {
            Button {
                choosing = true
            } label: {
                circle(preferences.breakColorPreset, selected: false)
            }
            .buttonStyle(.plain)
            .help(Text(verbatim: preferences.presetName(preferences.breakColorPreset)))
            .accessibilityLabel(Text("Break Color"))
            .accessibilityValue(Text(verbatim: preferences.presetName(preferences.breakColorPreset)))
            .popover(isPresented: $choosing, arrowEdge: .bottom) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 6),
                                         count: min(6, preferences.presets.count)),
                          alignment: .leading, spacing: 6) {
                    ForEach(0..<preferences.presets.count, id: \.self) { index in
                        swatch(index)
                    }
                }
                .padding(12)
            }
        }
    }

    private func circle(_ index: Int, selected: Bool) -> some View {
        WaterSwatch(colors: preferences.colors(preset: index), diameter: 18, selected: selected)
            .frame(width: 22, height: 22)
            .contentShape(Circle())
    }

    private func swatch(_ index: Int) -> some View {
        let selected = preferences.breakColorPreset == index
        return Button {
            preferences.breakColorPreset = index
            choosing = false
        } label: {
            circle(index, selected: selected)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: preferences.presetName(index)))
        .accessibilityLabel(Text(verbatim: preferences.presetName(index)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 水の色の丸い見本(上から下へのグラデーション)。選んでいれば外に輪を付ける
struct WaterSwatch: View {
    var colors: Water.Colors
    var diameter: CGFloat
    var selected = false

    var body: some View {
        Circle()
            .fill(LinearGradient(
                colors: [Color(nsColor: colors.top), Color(nsColor: colors.bottom)],
                startPoint: .top, endPoint: .bottom
            ))
            .frame(width: diameter, height: diameter)
            .overlay(Circle().stroke(Color.primary.opacity(selected ? 0.8 : 0), lineWidth: 1.5).padding(-diameter * 0.12))
    }
}
