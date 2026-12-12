import AppKit
import SwiftUI

/// 手触りの調整値。設定画面のデベロッパー項目から開く調整パネルで変える。
/// ここの初期値が製品の値になる。ユーザーが選ぶ値(色・秒の出し方)は Preferences にある。
/// 調整パネルは開発用なので、文字は訳さない(verbatim)。
@Observable
final class Tuning {
    static let shared = Tuning()
    /// 初期値。調整パネルで今の値と並べて見せる
    static let defaults = Tuning()

    /// メニューバーの丸の直径。カプセルの高さもこれに合わせる
    var iconDiameter: CGFloat = 18
    /// メニューバーの残り時間の文字の大きさ
    var menuBarFontSize: CGFloat = 10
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

    var summary: String {
        let prefs = Preferences.shared
        return """
        iconDiameter: \(String(format: "%.1f", iconDiameter))
        menuBarFontSize: \(String(format: "%.1f", menuBarFontSize))
        secondsUnderHour: \(prefs.secondsUnderHour)
        tipRatio: \(String(format: "%.2f", tipRatio))
        neckWidth: \(String(format: "%.1f", neckWidth))
        fillet: \(String(format: "%.1f", fillet))
        colorPreset: \(prefs.colorPreset) (\(Water.name(preset: prefs.colorPreset)) \(Water.describe(Water.colors(preset: prefs.colorPreset))))
        swapColors: \(prefs.swapColors)
        customTop: \(Water.hex(prefs.customTop))
        customBottom: \(Water.hex(prefs.customBottom))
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
    @Bindable var preferences: Preferences
    /// 複数のタイマーを試すため、決まった長さのタイマーを足す
    var addTimer: (Int) -> Void
    /// 直前にコピーした項目。少しの間「コピーしました」と出す
    @State private var copiedKey: String?

    init(tuning: Tuning, preferences: Preferences, addTimer: @escaping (Int) -> Void = { _ in }) {
        _tuning = Bindable(tuning)
        _preferences = Bindable(preferences)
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

    private static let timerButtons: [(seconds: Int, title: String)] = [
        (60, "1分"), (300, "5分"), (1500, "25分"), (7200, "2時間"),
    ]

    private static var panelHeight: CGFloat {
        let available = (NSScreen.main?.visibleFrame.height ?? 800) - 80
        return max(320, min(780, available))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("丸の大きさ", \.iconDiameter, key: "iconDiameter", range: 10...20, format: "%.1f")
            row("数字の大きさ", \.menuBarFontSize, key: "menuBarFontSize", range: 8...14, format: "%.1f")
            toggle("1時間未満で秒を出す", isOn: $preferences.secondsUnderHour, key: "secondsUnderHour")
            row("先の丸の大きさ", \.tipRatio, key: "tipRatio", range: 0.4...2, format: "%.2f")
            row("首の太さ", \.neckWidth, key: "neckWidth", range: 1...10, format: "%.1f")
            row("くびれのなだらかさ", \.fillet, key: "fillet", range: 2...40, format: "%.1f")
            HStack {
                Text(verbatim: "タイマーを足す")
                Spacer()
                ForEach(Self.timerButtons, id: \.seconds) { item in
                    Button { addTimer(item.seconds) } label: { Text(verbatim: item.title) }
                }
            }
            WaterColorPicker(preferences: preferences) { _ in flash("colors") }
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "今の色")
                Spacer()
                copyableValue(Water.describe(Water.colors(preset: preferences.colorPreset)), key: "colors")
                standardLabel(Water.describe(Water.colors(preset: 0, customTop: 0, customBottom: 0)), key: "colors")
            }
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "カスタム")
                Spacer()
                copyableValue(Water.hex(preferences.customTop), key: "customTop")
                copyableValue(Water.hex(preferences.customBottom), key: "customBottom")
            }
            row("水面のきらめき", \.surfaceShine, key: "surfaceShine", range: 0...1, format: "%.2f")
            row("数字の影の濃さ", \.textShadow, key: "textShadow", range: 0...2, format: "%.2f")
            row("数字の影の太さ", \.textShadowBlur, key: "textShadowBlur", range: 0...3, format: "%.2f")
            row("縁の太さ", \.rimWidth, key: "rimWidth", range: 0...2.5, format: "%.2f")
            row("縁と水のすき間", \.rimGap, key: "rimGap", range: 0...2.5, format: "%.2f")
            toggle("明るいメニューバーでも縁を白にする", isOn: $tuning.whiteRim, key: "whiteRim")
            toggle("水面を揺らす", isOn: $tuning.waterMotion, key: "waterMotion")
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
            Button {
                copy(tuning.summary, key: "all")
            } label: {
                Text(verbatim: copiedKey == "all" ? "コピーしました" : "値をすべてコピー")
            }
        }
        .font(.system(size: 13, design: .rounded))
        .padding(20)
    }

    // MARK: - コピー

    private func copy(_ text: String, key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flash(key)
    }

    /// 少しの間「コピーしました」と出す
    private func flash(_ key: String) {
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
            Text(verbatim: value)
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: "クリックでコピー"))
        .contextMenu {
            Button { copy(line, key: key) } label: { Text(verbatim: "コピー") }
        }
        .accessibilityLabel(Text(verbatim: line))
    }

    /// 初期値の表示。コピーした直後は「コピーしました」に変わる
    private func standardLabel(_ text: String, key: String) -> some View {
        Text(verbatim: copiedKey == key ? "コピーしました" : "標準 " + text)
            .monospacedDigit()
            .font(.system(size: 11, design: .rounded))
            .foregroundStyle(.secondary)
            .frame(minWidth: 64, alignment: .trailing)
    }

    // MARK: - 項目

    private func toggle(_ title: String, isOn: Binding<Bool>, key: String) -> some View {
        Toggle(isOn: isOn) { Text(verbatim: title) }
            .contextMenu {
                Button { copy("\(key): \(isOn.wrappedValue)", key: key) } label: { Text(verbatim: "コピー") }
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
                Text(verbatim: title).foregroundStyle(.primary)
                Spacer()
                copyableValue(String(format: format, Double(value.wrappedValue)), key: key)
                standardLabel(String(format: format, Double(standard)), key: key)
            }
            Slider(value: value, in: range)
        }
    }
}
