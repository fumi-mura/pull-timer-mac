import AppKit
import SwiftUI

/// 試作用の調整値。調整パネルから変えて、手触りを詰める。
@Observable
final class Tuning {
    static let shared = Tuning()
    /// 初期値。調整パネルで今の値と並べて見せる
    static let defaults = Tuning()

    /// メニューバーの丸の直径。カプセルの高さもこれに合わせる
    var iconDiameter: CGFloat = 18
    /// メニューバーの残り時間の文字の大きさ
    var menuBarFontSize: CGFloat = 10
    /// 秒を出すのを 1 時間未満からにするか(オフなら 1 分未満から)
    var secondsUnderHour = true
    /// 引っ張った先の丸の大きさ(根元の丸に対する比)
    var tipRatio: CGFloat = 1
    /// 首の太さ
    var neckWidth: CGFloat = 3.5
    /// くびれのなだらかさ
    var fillet: CGFloat = 30
    /// 明るいメニューバーでも縁を白にするか(オフなら水の色の縁。暗いメニューバーではいつも白)
    var whiteRim = false
    /// メニューバーの器の縁の太さ(0 で縁なし)
    var rimWidth: CGFloat = 0.7
    /// 縁と水のすき間
    var rimGap: CGFloat = 0.7
    /// 水の色。Water.presets の番号。最後(presets.count)はカスタム
    var colorPreset = 0
    /// 水の色の上下を入れ替えるか(どのプリセットにも効く)
    var swapColors = false
    /// カスタムの水の色(上・下)
    var customTop = Color(nsColor: NSColor(hex: Water.builtInPresets[0].top))
    var customBottom = Color(nsColor: NSColor(hex: Water.builtInPresets[0].bottom))
    /// 自分で足した水の色。次に起動しても残す
    var userPresets: [Water.Preset] = Tuning.loadUserPresets() {
        didSet { Tuning.saveUserPresets(userPresets) }
    }
    /// 水面のきらめき(白い細い線)の濃さ。0 でなし
    var surfaceShine: CGFloat = 0.3
    /// 白い数字の下に敷く影の濃さ。淡い水の上で数字を読めるようにする
    var textShadow: CGFloat = 0.5
    /// 数字の影の太さ(ぼかしの広がり)。小さいほどパキッとする
    var textShadowBlur: CGFloat = 0.2
    /// 水面の揺れの大きさ(1 が標準)
    var waveStrength: CGFloat = 1
    /// 始めたとき・残り 1 分で水面を揺らすか(システムの「視差効果を減らす」がオンなら揺らさない)
    var waterMotion = true
    /// 離したあと戻るバネの硬さ。大きいほど速く戻る
    var stiffness: CGFloat = 250
    /// 減衰比。小さいほど速く戻る
    var dampingRatio: CGFloat = 0.5
    /// 離したあと根元で弾む大きさ(1 が標準)
    var bounce: CGFloat = 1
    /// 終わったとき、メニューバーで弾ける大きさ(1 が標準)
    var pop: CGFloat = 0.3
    /// 距離→時間カーブの指数。大きいほど近くが細かい
    var exponent: Double = 3
    /// 真下に引っ張ったとき、画面下端から何 pt 手前で 12 時間にするか
    var bottomMargin: CGFloat = 40
    /// 何 pt 引っ張るごとに振動させるか
    var hapticSpacing: CGFloat = 19

    private static let userPresetsKey = "userPresets"

    private static func loadUserPresets() -> [Water.Preset] {
        guard let data = UserDefaults.standard.data(forKey: userPresetsKey) else { return [] }
        return (try? JSONDecoder().decode([Water.Preset].self, from: data)) ?? []
    }

    private static func saveUserPresets(_ presets: [Water.Preset]) {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        UserDefaults.standard.set(data, forKey: userPresetsKey)
    }

    /// 今のカスタムの色を、新しいプリセットとして足して選ぶ
    func addCustomAsPreset() {
        let used = Set(userPresets.map(\.name))
        var number = userPresets.count + 1
        while used.contains("マイカラー\(number)") { number += 1 }
        userPresets.append(Water.Preset(
            name: "マイカラー\(number)",
            top: Self.hexValue(customTop),
            bottom: Self.hexValue(customBottom)
        ))
        colorPreset = Water.presets.count - 1
    }

    /// 自分で足したプリセットを消す。選んでいた番号がずれないように直す
    func removePreset(at index: Int) {
        guard Water.isUserPreset(index) else { return }
        userPresets.remove(at: index - Water.builtInPresets.count)
        if colorPreset == index {
            colorPreset = 0
        } else if colorPreset > index {
            colorPreset -= 1
        }
    }

    /// 今の水の色を "#上 → #下" で表す(入れ替えの設定も反映する)
    var colorDescription: String {
        let colors = Water.colors(dark: false)
        return Self.hex(Color(nsColor: colors.top)) + " → " + Self.hex(Color(nsColor: colors.bottom))
    }

    static func hexValue(_ color: Color) -> UInt32 {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return 0 }
        let r = UInt32((c.redComponent * 255).rounded())
        let g = UInt32((c.greenComponent * 255).rounded())
        let b = UInt32((c.blueComponent * 255).rounded())
        return (min(r, 255) << 16) | (min(g, 255) << 8) | min(b, 255)
    }

    static func hex(_ color: Color) -> String {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return "?" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }

    var secondsStyle: MenuBarTime.SecondsStyle { secondsUnderHour ? .underHour : .underMinute }

    var summary: String {
        """
        iconDiameter: \(String(format: "%.1f", iconDiameter))
        menuBarFontSize: \(String(format: "%.1f", menuBarFontSize))
        secondsUnderHour: \(secondsUnderHour)
        tipRatio: \(String(format: "%.2f", tipRatio))
        neckWidth: \(String(format: "%.1f", neckWidth))
        fillet: \(String(format: "%.1f", fillet))
        colorPreset: \(colorPreset) (\(Water.name(preset: colorPreset)) \(colorDescription))
        swapColors: \(swapColors)
        customTop: \(Self.hex(customTop))
        customBottom: \(Self.hex(customBottom))
        surfaceShine: \(String(format: "%.2f", surfaceShine))
        textShadow: \(String(format: "%.2f", textShadow))
        textShadowBlur: \(String(format: "%.2f", textShadowBlur))
        waveStrength: \(String(format: "%.2f", waveStrength))
        whiteRim: \(whiteRim)
        rimWidth: \(String(format: "%.2f", rimWidth))
        rimGap: \(String(format: "%.2f", rimGap))
        waterMotion: \(waterMotion)
        stiffness: \(Int(stiffness))
        dampingRatio: \(String(format: "%.2f", dampingRatio))
        bounce: \(String(format: "%.2f", bounce))
        pop: \(String(format: "%.2f", pop))
        exponent: \(String(format: "%.2f", exponent))
        bottomMargin: \(Int(bottomMargin))
        hapticSpacing: \(Int(hapticSpacing))
        """
    }
}

struct TuningPanelView: View {
    @Bindable var tuning: Tuning
    /// 複数のタイマーを試すため、決まった長さのタイマーを足す
    var addTimer: (Int) -> Void = { _ in }
    /// 直前にコピーした項目。少しの間「コピーしました」と出す
    @State private var copiedKey: String?

    init(tuning: Tuning, addTimer: @escaping (Int) -> Void = { _ in }) {
        _tuning = Bindable(tuning)
        self.addTimer = addTimer
    }

    var body: some View {
        // 項目が多いので、画面に収まらないときはスクロールする。
        // ScrollView は自分の高さを持たないので、画面の高さに合わせて決める(決めないとウインドウの高さが 0 になる)
        ScrollView {
            content
        }
        .frame(width: 380, height: Self.panelHeight)
    }

    private static var panelHeight: CGFloat {
        let available = (NSScreen.main?.visibleFrame.height ?? 800) - 80
        return max(320, min(780, available))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("丸の大きさ", \.iconDiameter, key: "iconDiameter", range: 10...20, format: "%.1f")
            row("数字の大きさ", \.menuBarFontSize, key: "menuBarFontSize", range: 8...14, format: "%.1f")
            toggle("1時間未満で秒を出す", \.secondsUnderHour, key: "secondsUnderHour")
            row("先の丸の大きさ", \.tipRatio, key: "tipRatio", range: 0.4...2, format: "%.2f")
            row("首の太さ", \.neckWidth, key: "neckWidth", range: 1...10, format: "%.1f")
            row("くびれのなだらかさ", \.fillet, key: "fillet", range: 2...40, format: "%.1f")
            HStack {
                Text("タイマーを足す")
                Spacer()
                Button("1分") { addTimer(60) }
                Button("5分") { addTimer(300) }
                Button("25分") { addTimer(1500) }
                Button("2時間") { addTimer(7200) }
            }
            presetPicker
            toggle("上下の色を入れ替える", \.swapColors, key: "swapColors")
            colorRow("カスタム 上", \.customTop, key: "customTop")
            colorRow("カスタム 下", \.customBottom, key: "customBottom")
            Button("カスタムをプリセットに追加") {
                tuning.addCustomAsPreset()
            }
            row("水面のきらめき", \.surfaceShine, key: "surfaceShine", range: 0...1, format: "%.2f")
            row("数字の影の濃さ", \.textShadow, key: "textShadow", range: 0...2, format: "%.2f")
            row("数字の影の太さ", \.textShadowBlur, key: "textShadowBlur", range: 0...3, format: "%.2f")
            row("縁の太さ", \.rimWidth, key: "rimWidth", range: 0...2.5, format: "%.2f")
            row("縁と水のすき間", \.rimGap, key: "rimGap", range: 0...2.5, format: "%.2f")
            toggle("明るいメニューバーでも縁を白にする", \.whiteRim, key: "whiteRim")
            toggle("水面を揺らす", \.waterMotion, key: "waterMotion")
            row("揺れの大きさ", \.waveStrength, key: "waveStrength", range: 0.3...2.5, format: "%.2f")
            row("戻るバネの硬さ", \.stiffness, key: "stiffness", range: 40...800, format: "%.0f")
            row("揺れの収まり", \.dampingRatio, key: "dampingRatio", range: 0.1...1.2, format: "%.2f")
            row("離したあとの弾み", \.bounce, key: "bounce", range: 0...2.5, format: "%.2f")
            row("弾ける大きさ", \.pop, key: "pop", range: 0.1...2, format: "%.2f")
            row("カーブの指数", key: "exponent", value: Binding(
                get: { CGFloat(tuning.exponent) },
                set: { tuning.exponent = Double($0) }
            ), standard: CGFloat(Tuning.defaults.exponent), range: 1...5, format: "%.2f")
            row("下端からの余白", \.bottomMargin, key: "bottomMargin", range: 0...200, format: "%.0f")
            row("振動の間隔", \.hapticSpacing, key: "hapticSpacing", range: 4...80, format: "%.0f")
            Button(copiedKey == "all" ? "コピーしました" : "値をすべてコピー") {
                copy(tuning.summary, key: "all")
            }
        }
        .font(.system(size: 13, design: .rounded))
        .padding(20)
    }

    // MARK: - コピー

    private func copy(_ text: String, key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedKey = key
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if copiedKey == key { copiedKey = nil }
        }
    }

    /// クリックすると "key: 値" をコピーする値の表示。右クリックのメニューからもコピーできる
    private func copyableValue(_ value: String, key: String) -> some View {
        let line = "\(key): \(value)"
        return Button {
            copy(line, key: key)
        } label: {
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .help("クリックでコピー")
        .contextMenu {
            Button("コピー") { copy(line, key: key) }
        }
        .accessibilityLabel("\(key) \(value)")
        .accessibilityHint("コピーする")
    }

    /// 初期値の表示。コピーした直後は「コピーしました」に変わる
    private func standardLabel(_ text: String, key: String) -> some View {
        Text(copiedKey == key ? "コピーしました" : "標準 " + text)
            .monospacedDigit()
            .font(.system(size: 11, design: .rounded))
            .foregroundStyle(.secondary)
            .frame(minWidth: 64, alignment: .trailing)
    }

    // MARK: - 項目

    private func toggle(_ title: String, _ keyPath: ReferenceWritableKeyPath<Tuning, Bool>, key: String) -> some View {
        Toggle(title, isOn: Binding(get: { tuning[keyPath: keyPath] }, set: { tuning[keyPath: keyPath] = $0 }))
            .contextMenu {
                Button("コピー") { copy("\(key): \(tuning[keyPath: keyPath])", key: key) }
            }
    }

    private func row(
        _ title: String,
        _ keyPath: ReferenceWritableKeyPath<Tuning, CGFloat>,
        key: String,
        range: ClosedRange<CGFloat>,
        format: String
    ) -> some View {
        row(
            title,
            key: key,
            value: Binding(get: { tuning[keyPath: keyPath] }, set: { tuning[keyPath: keyPath] = $0 }),
            standard: Tuning.defaults[keyPath: keyPath],
            range: range,
            format: format
        )
    }

    /// 項目名、今の値(クリックでコピー)、初期値、スライダー。
    private func row(
        _ title: String,
        key: String,
        value: Binding<CGFloat>,
        standard: CGFloat,
        range: ClosedRange<CGFloat>,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(.primary)
                Spacer()
                copyableValue(String(format: format, Double(value.wrappedValue)), key: key)
                standardLabel(String(format: format, Double(standard)), key: key)
            }
            Slider(value: value, in: range)
        }
    }

    /// 水の色のプリセット。丸い見本を並べ、選んだものは輪で示す。最後はカスタム。
    /// 右クリックで色をコピーでき、自分で足したものは消せる
    private var presetPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 30), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(0...Water.presets.count, id: \.self) { index in
                    swatch(index)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(Water.name(preset: tuning.colorPreset))
                    .foregroundStyle(.secondary)
                Spacer()
                copyableValue(tuning.colorDescription, key: "colors")
                if copiedKey == "colors" {
                    Text("コピーしました")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func swatch(_ index: Int) -> some View {
        let colors = Water.colors(preset: index, custom: (tuning.customTop, tuning.customBottom), swapped: tuning.swapColors)
        let name = Water.name(preset: index)
        let description = Tuning.hex(Color(nsColor: colors.top)) + " → " + Tuning.hex(Color(nsColor: colors.bottom))
        return Button {
            tuning.colorPreset = index
        } label: {
            Circle()
                .fill(LinearGradient(
                    colors: [Color(nsColor: colors.top), Color(nsColor: colors.bottom)],
                    startPoint: .top, endPoint: .bottom
                ))
                .frame(width: 26, height: 26)
                .overlay(Circle().stroke(Color.primary.opacity(tuning.colorPreset == index ? 0.8 : 0), lineWidth: 1.5).padding(-3))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .help("\(name)  \(description)")
        .accessibilityLabel(name)
        .contextMenu {
            Button("色をコピー") { copy("\(name): \(description)", key: "colors") }
            if Water.isUserPreset(index) {
                Button("削除", role: .destructive) { tuning.removePreset(at: index) }
            }
        }
    }

    /// 色の項目。今の色(クリックでコピー)と初期値の色番号を並べる。
    private func colorRow(_ title: String, _ keyPath: ReferenceWritableKeyPath<Tuning, Color>, key: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.primary)
            Spacer()
            copyableValue(Tuning.hex(tuning[keyPath: keyPath]), key: key)
            standardLabel(Tuning.hex(Tuning.defaults[keyPath: keyPath]), key: key)
            ColorPicker("", selection: Binding(
                get: { tuning[keyPath: keyPath] },
                set: {
                    tuning[keyPath: keyPath] = $0
                    // カスタムの色を変えたら、カスタムを選んだことにする
                    tuning.colorPreset = Water.presets.count
                }
            ), supportsOpacity: false)
            .labelsHidden()
        }
    }
}
