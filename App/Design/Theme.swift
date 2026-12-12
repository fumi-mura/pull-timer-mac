import AppKit
import SwiftUI

/// 色はこの 3 つと、標準の .primary / .secondary だけを使う。
enum Theme {
    /// ベース: 背景
    static let base = Color(nsColor: .dynamic(light: 0xF6F8FD, dark: 0x151A24))
    /// メイン: 水玉など、このアプリの顔になる色
    static let main = Color(nsColor: .dynamic(light: 0xA9C8F5, dark: 0x6F93C9))
    /// アクセント: 選択中・残りわずかなど、注意を向けたい所だけ
    static let accent = Color(nsColor: .dynamic(light: 0x7A86C8, dark: 0xA3ADEB))
}

/// 水の色。メニューバーの丸・カプセル・引っ張る形に使う、このアプリの顔になる色。
/// グラデーションはここだけで使う。メニューバーは明るい/暗いの両方があるので、それぞれに組を持つ。
enum Water {
    struct Colors {
        let top: NSColor
        let bottom: NSColor
    }

    /// 水の色のプリセット(上 → 下のグラデーション)。最初が標準
    static let presets: [(name: String, top: UInt32, bottom: UInt32)] = [
        ("水", 0xD4F6FF, 0x62C8F4),
        ("ソーダ", 0xDDFFF5, 0x4FD8C8),
        ("ラムネ", 0xD6E6FF, 0x86A3FF),
        ("ラベンダー", 0xF0E6FF, 0xB79BFF),
        ("ピーチ", 0xFFE6EE, 0xFF9DBE),
        ("オーロラ", 0xFF93F9, 0x00FFF8),
        ("サンセット", 0xFFCB69, 0x9FCAFF),
    ]

    static func name(preset index: Int) -> String {
        index < presets.count ? presets[index].name : "カスタム"
    }

    /// - Parameter swapped: 上下の色を入れ替える
    static func colors(preset index: Int, custom: (top: Color, bottom: Color), swapped: Bool = false) -> Colors {
        let pair: (NSColor, NSColor)
        if index < presets.count, index >= 0 {
            pair = (NSColor(hex: presets[index].top), NSColor(hex: presets[index].bottom))
        } else {
            pair = (NSColor(custom.top), NSColor(custom.bottom))
        }
        return swapped ? Colors(top: pair.1, bottom: pair.0) : Colors(top: pair.0, bottom: pair.1)
    }

    /// 今の水の色。明るい・暗いメニューバーのどちらでも同じ色を使う
    static func colors(dark: Bool) -> Colors {
        let tuning = Tuning.shared
        return colors(preset: tuning.colorPreset, custom: (tuning.customTop, tuning.customBottom), swapped: tuning.swapColors)
    }

    /// 数字はいつも白
    static let text = NSColor.white
}

enum Fonts {
    /// 丸みのある等幅数字。桁が変わっても幅が揺れない。
    static func roundedDigits(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.rounded),
           let font = NSFont(descriptor: descriptor, size: size) {
            return font
        }
        return base
    }
}

enum TimeFormat {
    /// 25:00 / 1:30:00
    static func duration(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 文章の中で使う長さ: 25分 / 1時間30分 / 45秒(言語は端末の設定に従う)
    static func spoken(_ seconds: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .full
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: TimeInterval(seconds)) ?? duration(seconds)
    }

    /// 終了時刻。12/24 時間制は地域設定に従う。
    static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// 日付は YYYY.MM.DD
    static let date: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy.MM.dd"
        return f
    }()
}

extension NSColor {
    static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        }
    }

    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
