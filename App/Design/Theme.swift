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

    /// 0: ブランドの青。1〜3: 2 つ目以降のタイマーなどに使う予備(水色・薄紫・ミント)
    /// 数字はいつも白で載せるので、白が読める深さにしてある。
    static func colors(_ index: Int, dark: Bool) -> Colors {
        let light: [(UInt32, UInt32)] = [
            (0x7FA6EC, 0x5865BA),
            (0x6CC0D6, 0x2F86A6),
            (0xA593E6, 0x6C53B8),
            (0x78C9AA, 0x2F9474),
        ]
        let darkSet: [(UInt32, UInt32)] = [
            (0x86A6EA, 0x5866BE),
            (0x74C2D8, 0x3A8CAA),
            (0xAC9BEA, 0x7259BE),
            (0x80CDB0, 0x379A7A),
        ]
        let pair = (dark ? darkSet : light)[index % light.count]
        return Colors(top: NSColor(hex: pair.0), bottom: NSColor(hex: pair.1))
    }

    /// 水が抜けた所。白い数字が読めるよう、水の色を半分ほど残す
    static func empty(_ index: Int, dark: Bool) -> NSColor {
        dark ? colors(index, dark: dark).top.withAlphaComponent(0.34)
            : colors(index, dark: dark).bottom.withAlphaComponent(0.48)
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
