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
    var customTop = Color(nsColor: NSColor(hex: Water.presets[0].top))
    var customBottom = Color(nsColor: NSColor(hex: Water.presets[0].bottom))
    /// 水面のきらめき(白い細い線)の濃さ。0 でなし
    var surfaceShine: CGFloat = 0.3
    /// 白い数字の下に敷く影の濃さ。淡い水の上で数字を読めるようにする
    var textShadow: CGFloat = 1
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
        colorPreset: \(colorPreset)
        swapColors: \(swapColors)
        customTop: \(Self.hex(customTop))
        customBottom: \(Self.hex(customBottom))
        surfaceShine: \(String(format: "%.2f", surfaceShine))
        textShadow: \(String(format: "%.2f", textShadow))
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
            row("丸の大きさ", \.iconDiameter, range: 10...20, format: "%.1f")
            row("数字の大きさ", \.menuBarFontSize, range: 8...14, format: "%.1f")
            Toggle("1時間未満で秒を出す", isOn: $tuning.secondsUnderHour)
            row("先の丸の大きさ", \.tipRatio, range: 0.4...2, format: "%.2f")
            row("首の太さ", \.neckWidth, range: 1...10, format: "%.1f")
            row("くびれのなだらかさ", \.fillet, range: 2...40, format: "%.1f")
            HStack {
                Text("タイマーを足す")
                Spacer()
                Button("1分") { addTimer(60) }
                Button("5分") { addTimer(300) }
                Button("25分") { addTimer(1500) }
                Button("2時間") { addTimer(7200) }
            }
            presetPicker
            Toggle("上下の色を入れ替える", isOn: $tuning.swapColors)
            colorRow("カスタム 上", \.customTop)
            colorRow("カスタム 下", \.customBottom)
            row("水面のきらめき", \.surfaceShine, range: 0...1, format: "%.2f")
            row("数字の影", \.textShadow, range: 0...2, format: "%.2f")
            row("縁の太さ", \.rimWidth, range: 0...2.5, format: "%.2f")
            row("縁と水のすき間", \.rimGap, range: 0...2.5, format: "%.2f")
            Toggle("明るいメニューバーでも縁を白にする", isOn: $tuning.whiteRim)
            Toggle("水面を揺らす", isOn: $tuning.waterMotion)
            row("揺れの大きさ", \.waveStrength, range: 0.3...2.5, format: "%.2f")
            row("戻るバネの硬さ", \.stiffness, range: 40...800, format: "%.0f")
            row("揺れの収まり", \.dampingRatio, range: 0.1...1.2, format: "%.2f")
            row("離したあとの弾み", \.bounce, range: 0...2.5, format: "%.2f")
            row("弾ける大きさ", \.pop, range: 0.1...2, format: "%.2f")
            row("カーブの指数", value: Binding(
                get: { CGFloat(tuning.exponent) },
                set: { tuning.exponent = Double($0) }
            ), standard: CGFloat(Tuning.defaults.exponent), range: 1...5, format: "%.2f")
            row("下端からの余白", \.bottomMargin, range: 0...200, format: "%.0f")
            row("振動の間隔", \.hapticSpacing, range: 4...80, format: "%.0f")
            Button("値をコピー") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(tuning.summary, forType: .string)
            }
        }
        .font(.system(size: 13, design: .rounded))
        .padding(20)
    }

    private func row(
        _ title: String,
        _ keyPath: ReferenceWritableKeyPath<Tuning, CGFloat>,
        range: ClosedRange<CGFloat>,
        format: String
    ) -> some View {
        row(
            title,
            value: Binding(get: { tuning[keyPath: keyPath] }, set: { tuning[keyPath: keyPath] = $0 }),
            standard: Tuning.defaults[keyPath: keyPath],
            range: range,
            format: format
        )
    }

    /// 水の色のプリセット。丸い見本を並べ、選んだものは名前を濃く出す。最後はカスタム
    private var presetPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                ForEach(0...Water.presets.count, id: \.self) { index in
                    let colors = Water.colors(preset: index, custom: (tuning.customTop, tuning.customBottom), swapped: tuning.swapColors)
                    Button {
                        tuning.colorPreset = index
                    } label: {
                        Circle()
                            .fill(LinearGradient(
                                colors: [Color(nsColor: colors.top), Color(nsColor: colors.bottom)],
                                startPoint: .top, endPoint: .bottom
                            ))
                            .frame(width: 26, height: 26)
                            .overlay(Circle().stroke(Color.primary.opacity(tuning.colorPreset == index ? 0.8 : 0), lineWidth: 1.5).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .help(Water.name(preset: index))
                }
            }
            Text(Water.name(preset: tuning.colorPreset))
                .foregroundStyle(.secondary)
        }
    }

    /// 色の項目。今の色と初期値の色番号を並べる。
    private func colorRow(_ title: String, _ keyPath: ReferenceWritableKeyPath<Tuning, Color>) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.primary)
            Spacer()
            Text(Tuning.hex(tuning[keyPath: keyPath]))
                .monospacedDigit()
                .foregroundStyle(.primary)
            Text("標準 " + Tuning.hex(Tuning.defaults[keyPath: keyPath]))
                .monospacedDigit()
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(.secondary)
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

    /// 項目名、今の値、初期値、スライダー。
    private func row(
        _ title: String,
        value: Binding<CGFloat>,
        standard: CGFloat,
        range: ClosedRange<CGFloat>,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Text(String(format: format, Double(value.wrappedValue)))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text("標準 " + String(format: format, Double(standard)))
                    .monospacedDigit()
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 64, alignment: .trailing)
            }
            Slider(value: value, in: range)
        }
    }
}
