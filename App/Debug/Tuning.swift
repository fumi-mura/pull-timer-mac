import AppKit
import SwiftUI

/// 試作用の調整値。調整パネルから変えて、手触りを詰める。
@Observable
final class Tuning {
    static let shared = Tuning()

    /// 水玉の大きさ(待機時の直径)
    var blobBase: CGFloat = 56
    /// メニューバーの下端から水玉までの隙間
    var bodyGap: CGFloat = 6
    /// バネの硬さ。大きいほど機敏に追従する
    var stiffness: CGFloat = 260
    /// 減衰比。小さいほどプルンと大きく揺れる
    var dampingRatio: CGFloat = 0.5
    /// 距離→時間カーブの指数。大きいほど近くが細かい
    var exponent: Double = 3
    /// 真下に引っ張ったとき、画面下端から何 pt 手前で 12 時間にするか
    var bottomMargin: CGFloat = 40
    /// 何 pt 引っ張るごとに振動させるか
    var hapticSpacing: CGFloat = 24

    var summary: String {
        """
        blobBase: \(Int(blobBase))
        bodyGap: \(Int(bodyGap))
        stiffness: \(Int(stiffness))
        dampingRatio: \(String(format: "%.2f", dampingRatio))
        exponent: \(String(format: "%.2f", exponent))
        bottomMargin: \(Int(bottomMargin))
        hapticSpacing: \(Int(hapticSpacing))
        """
    }
}

struct TuningPanelView: View {
    @Bindable var tuning: Tuning

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("水玉の大きさ", value: $tuning.blobBase, range: 24...160, format: "%.0f")
            row("メニューバーとの隙間", value: $tuning.bodyGap, range: 0...40, format: "%.0f")
            row("バネの硬さ", value: $tuning.stiffness, range: 40...800, format: "%.0f")
            row("揺れの収まり", value: $tuning.dampingRatio, range: 0.1...1.2, format: "%.2f")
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
        .font(.system(size: 13, design: .rounded))
    }
}
