import AppKit
import SwiftUI

/// 水の上と下の色を入れ替える(Pro)。設定画面では色と離して置くので、色の選択とは別の部品にしている
struct SwapColorsToggle: View {
    @Bindable var preferences: Preferences
    var willChangeToPro: () -> Void = {}
    var showsProMark = false

    var body: some View {
        HStack(spacing: 8) {
            SelectableToggle("Swap Top and Bottom Colors", isOn: Binding(
                get: { preferences.swapColors },
                set: {
                    if $0 { willChangeToPro() }
                    preferences.swapColors = $0
                }
            ))
            if showsProMark { ProMark() }
        }
    }
}

/// 水の色を選ぶ。丸い見本を並べ、選んだものは輪で示す。
/// 1 段目は最初から入っている色、2 段目は自分で足した色と、色を作る「＋」(カスタム)。
/// 自分で足した色は、カーソルを乗せると右上に出る × で消せる。見本を右クリックすると色をコピーできる。
/// 設定画面と調整パネルの両方で使う。
struct WaterColorPicker: View {
    @Bindable var preferences: Preferences
    /// 色をコピーしたときに呼ぶ(調整パネルで「コピーしました」を出すため)
    var onCopy: (String) -> Void = { _ in }
    /// Pro の色(最初の色のほか・カスタム・入れ替え)に変える前に呼ぶ。設定画面では、Pro でなければペイウォールを開く
    var willChangeToPro: () -> Void = {}
    /// Pro の色(最初の色のほかとカスタム)の見本に鍵を出すか
    var showsProMark = false
    /// 自分の色を足したり消したりできるか(ペイウォールの下書きではしない)
    var editsPresets = true
    /// カスタムの上と下の色をいつも出すか(ペイウォールで高さを変えないため。変えるとカスタムを選んだことになる)
    var alwaysShowsCustom = false
    @State private var hoveredIndex: Int?

    private var grid: [GridItem] {
        [GridItem(.adaptive(minimum: 30), spacing: 6, alignment: .leading)]
    }

    var body: some View {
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
            if alwaysShowsCustom || preferences.colorPreset == preferences.customIndex {
                customEditor
            }
        }
    }

    private func swatch(_ index: Int) -> some View {
        let colors = Water.colors(preset: index, customTop: preferences.customTop, customBottom: preferences.customBottom,
                                  swapped: preferences.swapColors)
        let name = Water.name(preset: index)
        let description = Water.describe(colors)
        let selected = preferences.colorPreset == index
        let isCustom = index == preferences.customIndex
        return Button {
            if index != 0 { willChangeToPro() }
            preferences.colorPreset = index
        } label: {
            Group {
                if isCustom {
                    customSwatch(colors, selected: selected)
                } else {
                    gradientCircle(colors)
                }
            }
            .overlay(Circle().stroke(Color.primary.opacity(selected ? 0.8 : 0), lineWidth: 1.5).padding(-3))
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
            if editsPresets, Water.isUserPreset(index), hoveredIndex == index {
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
            if editsPresets, Water.isUserPreset(index) { preferences.removePreset(at: index) }
        }
        .help(Text(verbatim: "\(name)  \(description)"))
        .accessibilityLabel(isCustom ? Text("Custom Color") : Text(verbatim: name))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Copy Colors") { copy("\(name): \(description)") }
            if editsPresets, Water.isUserPreset(index) {
                Button("Delete", role: .destructive) { preferences.removePreset(at: index) }
            }
        }
    }

    private func gradientCircle(_ colors: Water.Colors) -> some View {
        Circle()
            .fill(LinearGradient(
                colors: [Color(nsColor: colors.top), Color(nsColor: colors.bottom)],
                startPoint: .top, endPoint: .bottom
            ))
            .frame(width: 26, height: 26)
    }

    /// カスタムは「＋」で自分の色を作れることを示す。選ぶと作った色が見える
    @ViewBuilder
    private func customSwatch(_ colors: Water.Colors, selected: Bool) -> some View {
        if selected {
            gradientCircle(colors)
                .overlay(
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                )
        } else {
            Circle()
                .strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2.5]))
                .frame(width: 26, height: 26)
                .overlay(
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                )
        }
    }

    /// カスタムの上と下の色。決めた色はプリセットとして残せる
    private var customEditor: some View {
        HStack(spacing: 12) {
            ColorPicker("Top", selection: colorBinding(\.customTop), supportsOpacity: false)
                .selectableTitle("Top")
            ColorPicker("Bottom", selection: colorBinding(\.customBottom), supportsOpacity: false)
                .selectableTitle("Bottom")
            Spacer()
            if editsPresets {
                Button("Save as Preset") { preferences.addCustomAsPreset() }
            }
        }
    }

    private func colorBinding(_ keyPath: ReferenceWritableKeyPath<Preferences, UInt32>) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(hex: preferences[keyPath: keyPath])) },
            set: {
                willChangeToPro()
                preferences[keyPath: keyPath] = Water.hexValue(NSColor($0))
                // カスタムの色を変えたら、カスタムを選んだことにする
                preferences.colorPreset = preferences.customIndex
            }
        )
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        onCopy(text)
    }
}

/// 休憩の間の水の色。ふだんの色と同じ見本を小さく並べ、選んだものは輪で示す(カスタムは選べない)
struct BreakColorPicker: View {
    @Bindable var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Break Color")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 22), spacing: 4, alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(0..<Water.presets.count, id: \.self) { index in
                    swatch(index)
                }
            }
        }
    }

    private func swatch(_ index: Int) -> some View {
        let colors = Water.colors(preset: index, customTop: preferences.customTop, customBottom: preferences.customBottom,
                                  swapped: preferences.swapColors)
        let selected = preferences.breakColorPreset == index
        return Button {
            preferences.breakColorPreset = index
        } label: {
            Circle()
                .fill(LinearGradient(
                    colors: [Color(nsColor: colors.top), Color(nsColor: colors.bottom)],
                    startPoint: .top, endPoint: .bottom
                ))
                .frame(width: 18, height: 18)
                .overlay(Circle().stroke(Color.primary.opacity(selected ? 0.8 : 0), lineWidth: 1.5).padding(-2.5))
                .frame(width: 22, height: 22)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: Water.name(preset: index)))
        .accessibilityLabel(Text(verbatim: Water.name(preset: index)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
