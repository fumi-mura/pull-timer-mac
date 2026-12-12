import AppKit
import SwiftUI

/// 水の色を選ぶ。丸い見本を並べ、選んだものは輪で示す。最後はカスタム。
/// 見本を右クリックすると色をコピーでき、自分で足したものは消せる。
/// 設定画面と調整パネルの両方で使う。
struct WaterColorPicker: View {
    @Bindable var preferences: Preferences
    /// 色をコピーしたときに呼ぶ(調整パネルで「コピーしました」を出すため)
    var onCopy: (String) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 30), spacing: 6, alignment: .leading)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(0...preferences.customIndex, id: \.self) { index in
                    swatch(index)
                }
            }
            HStack {
                Text(Water.name(preset: preferences.colorPreset))
                    .foregroundStyle(.secondary)
                Spacer()
                // 自分で足した色は、選んだときにここから消せる(見本の右クリックからも消せる)
                if Water.isUserPreset(preferences.colorPreset) {
                    Button("Delete") { preferences.removePreset(at: preferences.colorPreset) }
                }
            }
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
