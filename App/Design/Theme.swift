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
/// グラデーションはここだけで使う。選んだ色は Preferences に残す。
enum Water {
    struct Colors {
        let top: NSColor
        let bottom: NSColor
    }

    /// 水の色のプリセット(上 → 下のグラデーション)。
    /// 最初から入っているものは name が英語のキーで、表示するときに訳す(displayName)。
    /// 自分で足したものは、足したときの言語の名前をそのまま持つ
    struct Preset: Codable, Equatable {
        var name: String
        var top: UInt32
        var bottom: UInt32
    }

    /// 最初から入っているプリセット。最初が標準
    static let builtInPresets: [Preset] = [
        Preset(name: "Water", top: 0xD4F6FF, bottom: 0x62C8F4),
        Preset(name: "Soda", top: 0xDDFFF5, bottom: 0x4FD8C8),
        Preset(name: "Ramune", top: 0xD6E6FF, bottom: 0x86A3FF),
        Preset(name: "Lavender", top: 0xF0E6FF, bottom: 0xB79BFF),
        Preset(name: "Peach", top: 0xFFE6EE, bottom: 0xFF9DBE),
        Preset(name: "Aurora", top: 0xFF93F9, bottom: 0x00FFF8),
        Preset(name: "Sunset", top: 0xFFCB69, bottom: 0x9FCAFF),
        Preset(name: "Neon", top: 0x615EFF, bottom: 0x00F38C),
    ]

    /// 選べるプリセット。最初からあるものの後ろに、自分で足したものが続く。
    /// その次の番号(presets.count)がカスタム
    static var presets: [Preset] { builtInPresets + Preferences.shared.userPresets }

    /// 番号が自分で足したプリセットか
    static func isUserPreset(_ index: Int) -> Bool {
        index >= builtInPresets.count && index < presets.count
    }

    /// 画面に出す名前
    static func name(preset index: Int) -> String {
        if index < builtInPresets.count, index >= 0 {
            return Bundle.main.localizedString(forKey: builtInPresets[index].name, value: nil, table: nil)
        }
        if index < presets.count, index >= 0 {
            return presets[index].name
        }
        return String(localized: "Custom")
    }

    /// - Parameter swapped: 上下の色を入れ替える
    static func colors(preset index: Int, customTop: UInt32, customBottom: UInt32, swapped: Bool = false) -> Colors {
        let list = presets
        let pair: (UInt32, UInt32)
        if index < list.count, index >= 0 {
            pair = (list[index].top, list[index].bottom)
        } else {
            pair = (customTop, customBottom)
        }
        let top = NSColor(hex: swapped ? pair.1 : pair.0)
        let bottom = NSColor(hex: swapped ? pair.0 : pair.1)
        return Colors(top: top, bottom: bottom)
    }

    /// 番号の色を、選んでいる入れ替えの設定で
    static func colors(preset index: Int) -> Colors {
        let prefs = Preferences.shared
        return colors(preset: index, customTop: prefs.customTop, customBottom: prefs.customBottom, swapped: prefs.swapColors)
    }

    /// 今の水の色。明るい・暗いメニューバーのどちらでも同じ色を使う
    static func colors(dark: Bool) -> Colors {
        colors(preset: Preferences.shared.colorPreset)
    }

    /// 休憩の水の色の標準(Peach)
    static let breakDefaultPreset = builtInPresets.firstIndex { $0.name == "Peach" } ?? 0

    /// 休憩の間の水の色
    static var breakColors: Colors {
        colors(preset: Preferences.shared.breakColorPreset)
    }

    /// 2 つの色を混ぜる(0 なら a、1 なら b)。色を切り替えるときの途中の色
    static func mix(_ a: Colors, _ b: Colors, _ t: CGFloat) -> Colors {
        let t = min(max(t, 0), 1)
        if t <= 0 { return a }
        if t >= 1 { return b }
        func blend(_ x: NSColor, _ y: NSColor) -> NSColor {
            let x = x.usingColorSpace(.sRGB) ?? x, y = y.usingColorSpace(.sRGB) ?? y
            return x.blended(withFraction: t, of: y) ?? y
        }
        return Colors(top: blend(a.top, b.top), bottom: blend(a.bottom, b.bottom))
    }

    /// 色を "#上 → #下" で表す
    static func describe(_ colors: Colors) -> String {
        hex(hexValue(colors.top)) + " → " + hex(hexValue(colors.bottom))
    }

    static func hex(_ value: UInt32) -> String {
        String(format: "#%06X", value)
    }

    static func hexValue(_ color: NSColor) -> UInt32 {
        guard let c = color.usingColorSpace(.sRGB) else { return 0 }
        func byte(_ v: CGFloat) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        return (byte(c.redComponent) << 16) | (byte(c.greenComponent) << 8) | byte(c.blueComponent)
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

    /// 読み上げ用の残り時間。1 分以上は分に切り上げる(毎秒変わると読み上げが追いつかない)
    static func spokenRemaining(_ seconds: Int) -> String {
        seconds >= 60 ? spoken((seconds + 59) / 60 * 60) : spoken(seconds)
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

/// 水の見た目の飾り(試作)。どれも形の計算は変えず、水の上に描き足す。
/// 顔: 引っ張った先の玉とメニューバーの丸に、アイコンと同じ 2 つの目。遠くまで引っ張るとぎゅっと目をつぶる
/// 泡: 引っ張っている水の中を、根元へ向かって泡が上っていく
/// ねこ: 顔に、水と同じ色の耳を足す
enum Skin: String, CaseIterable, Identifiable {
    case none, face, bubbles, cat

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .none: "None"
        case .face: "Face"
        case .bubbles: "Bubbles"
        case .cat: "Cat"
        }
    }

    var hasEyes: Bool { self == .face || self == .cat }
    var hasEars: Bool { self == .cat }

    /// 目の色。水の上で読める濃い紺(アイコンの目と同じ)
    static let eye = NSColor(hex: 0x1F2D4D)
}
