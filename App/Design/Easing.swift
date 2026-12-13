import CoreGraphics
import Foundation

/// 動きの速さの変え方。アプリ全体で同じ式を使う
enum Easing {
    /// なめらかに動き始めて、なめらかに止まる(0 → 1)。範囲の外は端で止める
    static func smooth(_ x: CGFloat) -> CGFloat {
        let x = min(max(x, 0), 1)
        return x * x * (3 - 2 * x)
    }

    static func smooth(_ x: Double) -> Double { Double(smooth(CGFloat(x))) }

    /// 小さな所からぷるんと出る大きさ(0 → 少し行き過ぎて → 1)。弾けたあとに戻る動きなどに使う
    static func popIn(_ u: CGFloat) -> CGFloat {
        max(0.001, 1 - exp(-u * 6) * cos(u * 9))
    }
}
