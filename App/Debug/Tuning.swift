import AppKit
import SwiftUI

/// 試作用の調整値。調整パネルから変えて、手触りを詰める。
@Observable
final class Tuning {
    static let shared = Tuning()

    /// メニューバーの丸の直径。カプセルの高さもこれに合わせる
    var iconDiameter: CGFloat = 14
    /// メニューバーの残り時間の文字の大きさ
    var menuBarFontSize: CGFloat = 10.5
    /// 秒を出すのを 1 時間未満からにするか(オフなら 1 分未満から)
    var secondsUnderHour = true
    /// 引っ張った先の丸の大きさ(根元の丸に対する比)
    var tipRatio: CGFloat = 1
    /// 首の太さ
    var neckWidth: CGFloat = 3.5
    /// くびれのなだらかさ
    var fillet: CGFloat = 10
    /// 明るいメニューバーでも縁を白にするか(オフなら水の色の縁。暗いメニューバーではいつも白)
    var whiteRim = false
    /// メニューバーの器の縁の太さ(0 で縁なし)
    var rimWidth: CGFloat = 1
    /// 縁と水のすき間
    var rimGap: CGFloat = 0.75
    /// 水面の揺れの大きさ(1 が標準)
    var waveStrength: CGFloat = 1
    /// 始めたとき・残り 1 分で水面を揺らすか(システムの「視差効果を減らす」がオンなら揺らさない)
    var waterMotion = true
    /// 離したあと戻るバネの硬さ。大きいほど速く戻る
    var stiffness: CGFloat = 260
    /// 減衰比。小さいほど速く戻る
    var dampingRatio: CGFloat = 0.5
    /// 離したあと根元で弾む大きさ(1 が標準)
    var bounce: CGFloat = 1
    /// 終わったとき、画面に飛び散るしずくの量(1 が標準、0 で飛び散らない)
    var splash: CGFloat = 1
    /// 距離→時間カーブの指数。大きいほど近くが細かい
    var exponent: Double = 3
    /// 真下に引っ張ったとき、画面下端から何 pt 手前で 12 時間にするか
    var bottomMargin: CGFloat = 40
    /// 何 pt 引っ張るごとに振動させるか
    var hapticSpacing: CGFloat = 24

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
        splash: \(String(format: "%.2f", splash))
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
        VStack(alignment: .leading, spacing: 14) {
            row("丸の大きさ", value: $tuning.iconDiameter, range: 10...20, format: "%.1f")
            row("数字の大きさ", value: $tuning.menuBarFontSize, range: 8...14, format: "%.1f")
            Toggle("1時間未満で秒を出す", isOn: $tuning.secondsUnderHour)
            row("先の丸の大きさ", value: $tuning.tipRatio, range: 0.4...2, format: "%.2f")
            row("首の太さ", value: $tuning.neckWidth, range: 1...10, format: "%.1f")
            row("くびれのなだらかさ", value: $tuning.fillet, range: 2...30, format: "%.1f")
            HStack {
                Text("タイマーを足す")
                Spacer()
                Button("1分") { addTimer(60) }
                Button("5分") { addTimer(300) }
                Button("25分") { addTimer(1500) }
                Button("2時間") { addTimer(7200) }
            }
            row("縁の太さ", value: $tuning.rimWidth, range: 0...2.5, format: "%.2f")
            row("縁と水のすき間", value: $tuning.rimGap, range: 0...2.5, format: "%.2f")
            Toggle("明るいメニューバーでも縁を白にする", isOn: $tuning.whiteRim)
            Toggle("水面を揺らす", isOn: $tuning.waterMotion)
            row("揺れの大きさ", value: $tuning.waveStrength, range: 0.3...2.5, format: "%.2f")
            row("戻るバネの硬さ", value: $tuning.stiffness, range: 40...800, format: "%.0f")
            row("揺れの収まり", value: $tuning.dampingRatio, range: 0.1...1.2, format: "%.2f")
            row("離したあとの弾み", value: $tuning.bounce, range: 0...2.5, format: "%.2f")
            row("弾けるしずくの量", value: $tuning.splash, range: 0...2.5, format: "%.2f")
            row("カーブの指数", value: Binding(
                get: { CGFloat(tuning.exponent) },
                set: { tuning.exponent = Double($0) }
            ), range: 1...5, format: "%.2f")
            row("下端からの余白", value: $tuning.bottomMargin, range: 0...200, format: "%.0f")
            row("振動の間隔", value: $tuning.hapticSpacing, range: 4...80, format: "%.0f")
            Button("値をコピー") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(tuning.summary, forType: .string)
            }
        }
        .font(.system(size: 13, design: .rounded))
        .padding(20)
        .frame(width: 340)
    }

    private func row(_ title: String, value: Binding<CGFloat>, range: ClosedRange<CGFloat>, format: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Text(String(format: format, Double(value.wrappedValue)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }
}
