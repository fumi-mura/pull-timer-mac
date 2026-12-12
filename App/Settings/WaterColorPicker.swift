import AppKit
import SwiftUI

/// 水の色を選ぶ。丸い見本を並べ、選んだものは輪で示す。
/// 1 段目は最初から入っている色、2 段目は自分で足した色と、色を作る「＋」(カスタム)。
/// 自分で足した色は、カーソルを乗せると右上に出る × で消せる。見本を右クリックすると色をコピーできる。
/// 設定画面と調整パネルの両方で使う。
struct WaterColorPicker: View {
    @Bindable var preferences: Preferences
    /// 色をコピーしたときに呼ぶ(調整パネルで「コピーしました」を出すため)
    var onCopy: (String) -> Void = { _ in }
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
            Text(Water.name(preset: preferences.colorPreset))
                .foregroundStyle(.secondary)
            if preferences.colorPreset == preferences.customIndex {
                customEditor
            }
            Toggle("Swap Top and Bottom Colors", isOn: $preferences.swapColors)
        }
    }

    private func swatch(_ index: Int) -> some View {
        let colors = Water.colors(preset: index)
        let name = Water.name(preset: index)
        let description = Water.describe(colors)
        let selected = preferences.colorPreset == index
        let isCustom = index == preferences.customIndex
        return Button {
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
        .overlay(alignment: .topTrailing) {
            if Water.isUserPreset(index), hoveredIndex == index {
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
            if Water.isUserPreset(index) { preferences.removePreset(at: index) }
        }
        .help(Text(verbatim: "\(name)  \(description)"))
        .accessibilityLabel(isCustom ? Text("Custom Color") : Text(verbatim: name))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Copy Colors") { copy("\(name): \(description)") }
            if Water.isUserPreset(index) {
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
            ColorPicker("Bottom", selection: colorBinding(\.customBottom), supportsOpacity: false)
            Spacer()
            Button("Save as Preset") { preferences.addCustomAsPreset() }
        }
    }

    private func colorBinding(_ keyPath: ReferenceWritableKeyPath<Preferences, UInt32>) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(hex: preferences[keyPath: keyPath])) },
            set: {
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
