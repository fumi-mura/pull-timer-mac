import AppKit
import SwiftUI

/// 手触りの調整値。設定画面のデベロッパー項目から開く調整パネルで変える。
/// ここの初期値が製品の値になる。ユーザーが選ぶ値(色・秒の出し方)は Preferences にある。
/// 値を足すときは、ここに値を足して `fields` に 1 行足す(パネルの行・「値をすべてコピー」・
/// メニューバーの描き直しは `fields` から作る)。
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
    var exponent: CGFloat = 3
    /// 真下に引っ張ったとき、画面下端から何 pt 手前で 12 時間にするか
    var bottomMargin: CGFloat = 40
    /// 何 pt 引っ張るごとに振動させるか
    var hapticSpacing: CGFloat = 20
    /// スキンごとの大きさと位置。スキンを足したら、ここにそのスキンの初期値を足す
    var skins: [Skin: SkinTuning] = [
        .cat: SkinTuning(zone: 1.2, runSize: 0.8, runX: -1, runY: -1, carrySize: 1.5),
    ]

    func skin(_ skin: Skin) -> SkinTuning { skins[skin] ?? SkinTuning() }

    /// 調整パネルの 1 項目。並びはパネルの並び
    struct Field: Identifiable {
        enum Value {
            /// スライダー: 値、範囲、表示の書式
            case number(ReferenceWritableKeyPath<Tuning, CGFloat>, ClosedRange<CGFloat>, String)
            case toggle(ReferenceWritableKeyPath<Tuning, Bool>)
        }

        var title: String
        /// 「値をすべてコピー」での名前
        var key: String
        var value: Value
        var id: String { key }

        /// 値を文字で(「値をすべてコピー」に使う)
        func text(of tuning: Tuning) -> String {
            switch value {
            case .number(let path, _, let format): return String(format: format, Double(tuning[keyPath: path]))
            case .toggle(let path): return "\(tuning[keyPath: path])"
            }
        }

        static func number(
            _ title: String, _ key: String, _ path: ReferenceWritableKeyPath<Tuning, CGFloat>,
            _ range: ClosedRange<CGFloat>, _ format: String
        ) -> Field {
            Field(title: title, key: key, value: .number(path, range, format))
        }

        static func toggle(_ title: String, _ key: String, _ path: ReferenceWritableKeyPath<Tuning, Bool>) -> Field {
            Field(title: title, key: key, value: .toggle(path))
        }
    }

    static let fields: [Field] = [
        .number("丸の大きさ", "iconDiameter", \.iconDiameter, 10...20, "%.1f"),
        .number("数字の大きさ", "menuBarFontSize", \.menuBarFontSize, 8...14, "%.1f"),
        .number("先の丸の大きさ", "tipRatio", \.tipRatio, 0.4...2, "%.2f"),
        .number("首の太さ", "neckWidth", \.neckWidth, 1...10, "%.1f"),
        .number("くびれのなだらかさ", "fillet", \.fillet, 2...40, "%.1f"),
        .number("水面のきらめき", "surfaceShine", \.surfaceShine, 0...1, "%.2f"),
        .number("数字の影の濃さ", "textShadow", \.textShadow, 0...2, "%.2f"),
        .number("数字の影の太さ", "textShadowBlur", \.textShadowBlur, 0...3, "%.2f"),
        .number("縁の太さ", "rimWidth", \.rimWidth, 0...2.5, "%.2f"),
        .number("縁と水のすき間", "rimGap", \.rimGap, 0...2.5, "%.2f"),
        .toggle("明るいメニューバーでも縁を白にする", "whiteRim", \.whiteRim),
        .toggle("水面を揺らす", "waterMotion", \.waterMotion),
        .number("揺れの大きさ", "waveStrength", \.waveStrength, 0.3...2.5, "%.2f"),
        .number("戻るバネの硬さ", "stiffness", \.stiffness, 40...800, "%.0f"),
        .number("揺れの収まり", "dampingRatio", \.dampingRatio, 0.1...1.2, "%.2f"),
        .number("離したあとの弾み", "bounce", \.bounce, 0...2.5, "%.2f"),
        .number("弾ける大きさ", "pop", \.pop, 0.1...2, "%.2f"),
        .number("カーブの指数", "exponent", \.exponent, 1...5, "%.2f"),
        .number("下端からの余白", "bottomMargin", \.bottomMargin, 0...200, "%.0f"),
        .number("振動の間隔", "hapticSpacing", \.hapticSpacing, 4...80, "%.0f"),
    ]

    /// すべての値を読む。withObservationTracking の中で呼ぶと、どれかが変わったときに知らせを受けられる
    func readAll() {
        for field in Self.fields { _ = field.text(of: self) }
        _ = skins
    }

    var summary: String {
        let prefs = Preferences.shared
        let preferences = """
        secondsUnderHour: \(prefs.secondsUnderHour)
        colorPreset: \(prefs.colorPreset) (\(Water.name(preset: prefs.colorPreset)) \(Water.describe(Water.colors(preset: prefs.colorPreset))))
        swapColors: \(prefs.swapColors)
        customTop: \(Water.hex(prefs.customTop))
        customBottom: \(Water.hex(prefs.customBottom))
        """
        let values = Self.fields.map { "\($0.key): \($0.text(of: self))" }
        let skinValues = Skin.animals.map { skin($0).summary(for: $0) }
        return ([preferences] + values + skinValues).joined(separator: "\n")
    }
}

/// 動物スキンの大きさと位置(調整パネルでスキンごとに変える)
struct SkinTuning: Equatable {
    /// メニューバーのカプセルの左端の、動物の場所の幅(丸の直径に対する比)
    var zone: CGFloat = 1.22
    /// 走っている動物の大きさ(動物の場所に収まる大きさを 1 として)
    var runSize: CGFloat = 1
    /// 走っている動物の位置のずれ(pt。右と上が正)
    var runX: CGFloat = 0
    var runY: CGFloat = 0
    /// 待機中、丸の中に座る大きさ(足もとを丸の底に付けたまま変える)
    var sitSize: CGFloat = 1
    /// つまんで運ぶときの大きさ(丸から離れたときの大きさに掛ける)
    var carrySize: CGFloat = 1

    /// 調整パネルの 1 項目。key は「値をすべてコピー」の名前
    struct Field: Identifiable {
        var title: String
        var key: String
        var path: WritableKeyPath<SkinTuning, CGFloat>
        var range: ClosedRange<CGFloat>
        var format: String
        var id: String { key }
    }

    static var fields: [Field] {
        [
            Field(title: "動物の場所の幅", key: "zone", path: \.zone, range: 0.8...2, format: "%.2f"),
            Field(title: "走る大きさ", key: "runSize", path: \.runSize, range: 0.5...1.5, format: "%.2f"),
            Field(title: "走る位置(横)", key: "runX", path: \.runX, range: -4...4, format: "%.1f"),
            Field(title: "走る位置(縦)", key: "runY", path: \.runY, range: -4...4, format: "%.1f"),
            Field(title: "座る大きさ", key: "sitSize", path: \.sitSize, range: 0.5...1.3, format: "%.2f"),
            Field(title: "つまんだときの大きさ", key: "carrySize", path: \.carrySize, range: 0.5...1.6, format: "%.2f"),
        ]
    }

    func summary(for skin: Skin) -> String {
        Self.fields.map { "\(skin.rawValue).\($0.key): " + String(format: $0.format, Double(self[keyPath: $0.path])) }
            .joined(separator: "\n")
    }
}

struct TuningPanelView: View {
    @Bindable var tuning: Tuning
    @Bindable var preferences: Preferences
    /// 複数のタイマーを試すため、決まった長さのタイマーを足す
    var addTimer: (Int) -> Void
    /// 直前にコピーした項目。少しの間「コピーしました」と出す
    @State private var copiedKey: String?
    /// 大きさを調整するスキン(はじめは選んでいるスキン)
    @State private var skin: Skin = Skin.animals.contains(Preferences.shared.skin) ? Preferences.shared.skin : .cat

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
            ForEach(Tuning.fields) { field in
                fieldRow(field)
                extras(after: field.key)
            }
            Button {
                copy(tuning.summary, key: "all")
            } label: {
                Text(verbatim: copiedKey == "all" ? "コピーしました" : "値をすべてコピー")
            }
        }
        .font(.system(size: 13, design: .rounded))
        .padding(20)
    }

    /// 調整値のあいだに挟む、ユーザーが選ぶ値(Preferences)や試すためのボタン
    @ViewBuilder private func extras(after key: String) -> some View {
        switch key {
        case "menuBarFontSize":
            toggle("1時間未満で秒を出す", isOn: $preferences.secondsUnderHour, key: "secondsUnderHour")
        case "fillet":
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
        case "hapticSpacing":
            skinRows
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func fieldRow(_ field: Tuning.Field) -> some View {
        switch field.value {
        case .number(let path, let range, let format):
            row(
                field.title,
                key: field.key,
                value: Binding(get: { tuning[keyPath: path] }, set: { tuning[keyPath: path] = $0 }),
                standard: Tuning.defaults[keyPath: path],
                range: range,
                format: format
            )
        case .toggle(let path):
            toggle(field.title, isOn: Binding(get: { tuning[keyPath: path] }, set: { tuning[keyPath: path] = $0 }), key: field.key)
        }
    }

    /// スキンごとの大きさと位置。スキンを足したら、ここにそのスキンの初期値を足す
    var skins: [Skin: SkinTuning] = [
        .cat: SkinTuning(zone: 1.2, runSize: 0.8, runX: -1, runY: -1, carrySize: 1.5),
    ]

    func skin(_ skin: Skin) -> SkinTuning { skins[skin] ?? SkinTuning() }

    /// 調整パネルの 1 項目。並びはパネルの並び
    struct Field: Identifiable {
        enum Value {
            /// スライダー: 値、範囲、表示の書式
            case number(ReferenceWritableKeyPath<Tuning, CGFloat>, ClosedRange<CGFloat>, String)
            case toggle(ReferenceWritableKeyPath<Tuning, Bool>)
        }

        var title: String
        /// 「値をすべてコピー」での名前
        var key: String
        var value: Value
        var id: String { key }

        /// 値を文字で(「値をすべてコピー」に使う)
        func text(of tuning: Tuning) -> String {
            switch value {
            case .number(let path, _, let format): return String(format: format, Double(tuning[keyPath: path]))
            case .toggle(let path): return "\(tuning[keyPath: path])"
            }
        }

        static func number(
            _ title: String, _ key: String, _ path: ReferenceWritableKeyPath<Tuning, CGFloat>,
            _ range: ClosedRange<CGFloat>, _ format: String
        ) -> Field {
            Field(title: title, key: key, value: .number(path, range, format))
        }

        static func toggle(_ title: String, _ key: String, _ path: ReferenceWritableKeyPath<Tuning, Bool>) -> Field {
            Field(title: title, key: key, value: .toggle(path))
        }
    }

    static let fields: [Field] = [
        .number("丸の大きさ", "iconDiameter", \.iconDiameter, 10...20, "%.1f"),
        .number("数字の大きさ", "menuBarFontSize", \.menuBarFontSize, 8...14, "%.1f"),
        .number("先の丸の大きさ", "tipRatio", \.tipRatio, 0.4...2, "%.2f"),
        .number("首の太さ", "neckWidth", \.neckWidth, 1...10, "%.1f"),
        .number("くびれのなだらかさ", "fillet", \.fillet, 2...40, "%.1f"),
        .number("水面のきらめき", "surfaceShine", \.surfaceShine, 0...1, "%.2f"),
        .number("数字の影の濃さ", "textShadow", \.textShadow, 0...2, "%.2f"),
        .number("数字の影の太さ", "textShadowBlur", \.textShadowBlur, 0...3, "%.2f"),
        .number("縁の太さ", "rimWidth", \.rimWidth, 0...2.5, "%.2f"),
        .number("縁と水のすき間", "rimGap", \.rimGap, 0...2.5, "%.2f"),
        .toggle("明るいメニューバーでも縁を白にする", "whiteRim", \.whiteRim),
        .toggle("水面を揺らす", "waterMotion", \.waterMotion),
        .number("揺れの大きさ", "waveStrength", \.waveStrength, 0.3...2.5, "%.2f"),
        .number("戻るバネの硬さ", "stiffness", \.stiffness, 40...800, "%.0f"),
        .number("揺れの収まり", "dampingRatio", \.dampingRatio, 0.1...1.2, "%.2f"),
        .number("離したあとの弾み", "bounce", \.bounce, 0...2.5, "%.2f"),
        .number("弾ける大きさ", "pop", \.pop, 0.1...2, "%.2f"),
        .number("カーブの指数", "exponent", \.exponent, 1...5, "%.2f"),
        .number("下端からの余白", "bottomMargin", \.bottomMargin, 0...200, "%.0f"),
        .number("振動の間隔", "hapticSpacing", \.hapticSpacing, 4...80, "%.0f"),
    ]

    /// すべての値を読む。withObservationTracking の中で呼ぶと、どれかが変わったときに知らせを受けられる
    func readAll() {
        for field in Self.fields { _ = field.text(of: self) }
        _ = skins
    }

    var summary: String {
        let prefs = Preferences.shared
        let preferences = """
        secondsUnderHour: \(prefs.secondsUnderHour)
        colorPreset: \(prefs.colorPreset) (\(Water.name(preset: prefs.colorPreset)) \(Water.describe(Water.colors(preset: prefs.colorPreset))))
        swapColors: \(prefs.swapColors)
        customTop: \(Water.hex(prefs.customTop))
        customBottom: \(Water.hex(prefs.customBottom))
        """
        let values = Self.fields.map { "\($0.key): \($0.text(of: self))" }
        let skinValues = Skin.animals.map { skin($0).summary(for: $0) }
        return ([preferences] + values + skinValues).joined(separator: "\n")
    }
}

/// 動物スキンの大きさと位置(調整パネルでスキンごとに変える)
struct SkinTuning: Equatable {
    /// メニューバーのカプセルの左端の、動物の場所の幅(丸の直径に対する比)
    var zone: CGFloat = 1.22
    /// 走っている動物の大きさ(動物の場所に収まる大きさを 1 として)
    var runSize: CGFloat = 1
    /// 走っている動物の位置のずれ(pt。右と上が正)
    var runX: CGFloat = 0
    var runY: CGFloat = 0
    /// 待機中、丸の中に座る大きさ(足もとを丸の底に付けたまま変える)
    var sitSize: CGFloat = 1
    /// つまんで運ぶときの大きさ(丸から離れたときの大きさに掛ける)
    var carrySize: CGFloat = 1

    /// 調整パネルの 1 項目。key は「値をすべてコピー」の名前
    struct Field: Identifiable {
        var title: String
        var key: String
        var path: WritableKeyPath<SkinTuning, CGFloat>
        var range: ClosedRange<CGFloat>
        var format: String
        var id: String { key }
    }

    static var fields: [Field] {
        [
            Field(title: "動物の場所の幅", key: "zone", path: \.zone, range: 0.8...2, format: "%.2f"),
            Field(title: "走る大きさ", key: "runSize", path: \.runSize, range: 0.5...1.5, format: "%.2f"),
            Field(title: "走る位置(横)", key: "runX", path: \.runX, range: -4...4, format: "%.1f"),
            Field(title: "走る位置(縦)", key: "runY", path: \.runY, range: -4...4, format: "%.1f"),
            Field(title: "座る大きさ", key: "sitSize", path: \.sitSize, range: 0.5...1.3, format: "%.2f"),
            Field(title: "つまんだときの大きさ", key: "carrySize", path: \.carrySize, range: 0.5...1.6, format: "%.2f"),
        ]
    }

    func summary(for skin: Skin) -> String {
        Self.fields.map { "\(skin.rawValue).\($0.key): " + String(format: $0.format, Double(self[keyPath: $0.path])) }
            .joined(separator: "\n")
    }
}

struct TuningPanelView: View {
    @Bindable var tuning: Tuning
    @Bindable var preferences: Preferences
    /// 複数のタイマーを試すため、決まった長さのタイマーを足す
    var addTimer: (Int) -> Void
    /// 直前にコピーした項目。少しの間「コピーしました」と出す
    @State private var copiedKey: String?
    /// 大きさを調整するスキン(はじめは選んでいるスキン)
    @State private var skin: Skin = Skin.animals.contains(Preferences.shared.skin) ? Preferences.shared.skin : .cat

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
            skinRows
            Button {
                copy(tuning.summary, key: "all")
            } label: {
                Text(verbatim: copiedKey == "all" ? "コピーしました" : "値をすべてコピー")
            }
        }
        .font(.system(size: 13, design: .rounded))
        .padding(20)
    }

    /// スキンごとの大きさと位置。スキンを選んでから値を変える
    @ViewBuilder private var skinRows: some View {
        HStack {
            Text(verbatim: "スキン")
            Spacer()
            Picker(selection: $skin) {
                ForEach(Skin.animals) { item in
                    Text(verbatim: item.rawValue).tag(item)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()
            Button {
                preferences.skin = skin
            } label: {
                Text(verbatim: preferences.skin == skin ? "表示中" : "このスキンにする")
            }
            .disabled(preferences.skin == skin)
        }
        ForEach(SkinTuning.fields) { field in
            row(
                field.title,
                key: "\(skin.rawValue).\(field.key)",
                value: Binding(
                    get: { tuning.skin(skin)[keyPath: field.path] },
                    set: { tuning.skins[skin, default: SkinTuning()][keyPath: field.path] = $0 }
                ),
                standard: Tuning.defaults.skin(skin)[keyPath: field.path],
                range: field.range,
                format: field.format
            )
        }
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
