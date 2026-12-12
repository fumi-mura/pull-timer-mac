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

    /// 0: ブランドの青。1〜3: 色分けで 2 つ目以降のタイマーに使う(水色・薄紫・ミント)
    static func colors(_ index: Int, dark: Bool) -> Colors {
        let light: [(UInt32, UInt32)] = [
            (0x8DB4F0, 0x6673C2),
            (0x7FCFE0, 0x3E97B5),
            (0xB9A6EE, 0x7D64C4),
            (0x8FD9BC, 0x3FA584),
        ]
        let darkSet: [(UInt32, UInt32)] = [
            (0xB7D0FA, 0x8E9AE6),
            (0xA6E4F0, 0x62B6CF),
            (0xD2C4F7, 0xA08AE6),
            (0xB2EBD4, 0x66C4A2),
        ]
        let pair = (dark ? darkSet : light)[index % light.count]
        return Colors(top: NSColor(hex: pair.0), bottom: NSColor(hex: pair.1))
    }

    /// 水が抜けた所(水の色を薄く)
    static func empty(_ index: Int, dark: Bool) -> NSColor {
        colors(index, dark: dark).top.withAlphaComponent(dark ? 0.32 : 0.36)
    }

    /// 水の上の数字
    static func textOnWater(dark: Bool) -> NSColor {
        dark ? NSColor(hex: 0x1B2140) : .white
    }

    /// 水が抜けた所の数字
    static func textOnEmpty(dark: Bool) -> NSColor {
        dark ? NSColor(hex: 0xD6E2FB) : NSColor(hex: 0x4A56A6)
    }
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
