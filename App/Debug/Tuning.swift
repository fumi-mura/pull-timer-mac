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
    var rimWidth: CGFloat = 0.8
    /// 縁と水のすき間
    var rimGap: CGFloat = 0.3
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

    var secondsStyle: MenuBarTime.SecondsStyle { secondsUnderHour ? .underHour : .underMinute }

    var summary: String {
        """
        iconDiameter: \(String(format: "%.1f", iconDiameter))
        menuBarFontSize: \(String(format: "%.1f", menuBarFontSize))
        secondsUnderHour: \(secondsUnderHour)
        tipRatio: \(String(format: "%.2f", tipRatio))
        neckWidth: \(String(format: "%.1f", neckWidth))
        fillet: \(String(format: "%.1f", fillet))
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
        // 項目が多いので、画面に収まらないときはスクロールする
        ScrollView {
            content
        }
        .frame(width: 380)
        .frame(maxHeight: 760)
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
