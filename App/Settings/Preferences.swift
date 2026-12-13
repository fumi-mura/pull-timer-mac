import AppKit
import Observation
import ServiceManagement
import os

/// 設定画面で選ぶ値。次に起動しても残す。
/// 手触りの調整値(Tuning)とは分け、ユーザーが変えるものだけを置く。
@Observable
final class Preferences {
    static let shared = Preferences()

    @ObservationIgnored private let defaults: UserDefaults
    /// Pro の機能が使えるか。選んだ値はそのまま残し、使うときに `active…` で Pro を確かめる
    @ObservationIgnored let pro: Pro

    /// 水の色。`presets` の番号。最後(presets.count)はカスタム
    var colorPreset: Int {
        didSet { defaults.set(colorPreset, forKey: Key.colorPreset) }
    }
    /// 水の色の上下を入れ替えるか(どのプリセットにも効く)
    var swapColors: Bool {
        didSet { defaults.set(swapColors, forKey: Key.swapColors) }
    }
    /// カスタムの水の色(上・下)
    var customTop: UInt32 {
        didSet { defaults.set(Int(customTop), forKey: Key.customTop) }
    }
    var customBottom: UInt32 {
        didSet { defaults.set(Int(customBottom), forKey: Key.customBottom) }
    }
    /// 自分で足した水の色
    var userPresets: [Water.Preset] {
        didSet {
            if let data = try? JSONEncoder().encode(userPresets) {
                defaults.set(data, forKey: Key.userPresets)
            }
        }
    }
    /// 秒を出すのを 1 時間未満からにするか(オフなら 1 分未満から)
    var secondsUnderHour: Bool {
        didSet { defaults.set(secondsUnderHour, forKey: Key.secondsUnderHour) }
    }
    /// 引っ張っている間、トラックパッドを振動させるか
    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Key.hapticsEnabled) }
    }
    /// タイマーが動いている間、画面をオフにしないか(Mac 本体はいつもスリープさせない)
    var keepDisplayOn: Bool {
        didSet { defaults.set(keepDisplayOn, forKey: Key.keepDisplayOn) }
    }
    /// タイマーが終わったら、続けて休憩のタイマーを始めるか(ポモドーロのように使う)
    var breakEnabled: Bool {
        didSet { defaults.set(breakEnabled, forKey: Key.breakEnabled) }
    }
    /// 休憩の間の水の色。`presets` の番号(カスタムは選べない)
    var breakColorPreset: Int {
        didSet { defaults.set(breakColorPreset, forKey: Key.breakColorPreset) }
    }
    /// 終わったタイマーをメニューから消す時刻(時)
    var historyClearHour: Int {
        didSet { defaults.set(historyClearHour, forKey: Key.historyClearHour) }
    }
    /// 水の見た目の飾り(試作)
    var skin: Skin {
        didSet { defaults.set(skin.rawValue, forKey: Key.skin) }
    }
    /// 休憩のタイマーの長さ(分)
    var breakMinutes: Int {
        didSet { defaults.set(breakMinutes, forKey: Key.breakMinutes) }
    }
    /// メニューを開くキー(ほかのアプリを使っている間も効く)。最初は決めていない
    var startShortcut: KeyShortcut? {
        didSet {
            if let data = startShortcut.flatMap({ try? JSONEncoder().encode($0) }) {
                defaults.set(data, forKey: Key.startShortcut)
            } else {
                defaults.removeObject(forKey: Key.startShortcut)
            }
        }
    }
    /// 設定画面でキーを記録している間。今のキーを押しても記録できるよう、その間はキーを外しておく(残さない)
    var recordingShortcut = false
    /// ログイン時に起動するか。システムの登録の状態をそのまま映す
    private(set) var launchAtLogin: Bool

    private enum Key {
        static let colorPreset = "colorPreset"
        static let swapColors = "swapColors"
        static let customTop = "customTop"
        static let customBottom = "customBottom"
        static let userPresets = "userPresets"
        static let secondsUnderHour = "secondsUnderHour"
        static let hapticsEnabled = "hapticsEnabled"
        static let keepDisplayOn = "keepDisplayOn"
        static let breakEnabled = "breakEnabled"
        static let breakMinutes = "breakMinutes"
        static let breakColorPreset = "breakColorPreset"
        static let skin = "skin"
        static let historyClearHour = "historyClearHour"
        static let startShortcut = "startShortcut"
    }

    init(defaults: UserDefaults = .standard, pro: Pro = .shared) {
        self.defaults = defaults
        self.pro = pro
        let standard = Water.builtInPresets[0]
        colorPreset = defaults.object(forKey: Key.colorPreset) as? Int ?? 0
        swapColors = defaults.bool(forKey: Key.swapColors)
        customTop = (defaults.object(forKey: Key.customTop) as? Int).map { UInt32(truncatingIfNeeded: $0) } ?? standard.top
        customBottom = (defaults.object(forKey: Key.customBottom) as? Int).map { UInt32(truncatingIfNeeded: $0) } ?? standard.bottom
        userPresets = defaults.data(forKey: Key.userPresets)
            .flatMap { try? JSONDecoder().decode([Water.Preset].self, from: $0) } ?? []
        secondsUnderHour = defaults.object(forKey: Key.secondsUnderHour) as? Bool ?? true
        hapticsEnabled = defaults.object(forKey: Key.hapticsEnabled) as? Bool ?? true
        keepDisplayOn = defaults.object(forKey: Key.keepDisplayOn) as? Bool ?? true
        breakEnabled = defaults.bool(forKey: Key.breakEnabled)
        breakMinutes = defaults.object(forKey: Key.breakMinutes) as? Int ?? 5
        breakColorPreset = defaults.object(forKey: Key.breakColorPreset) as? Int ?? Water.breakDefaultPreset
        skin = defaults.string(forKey: Key.skin).flatMap(Skin.init(rawValue:)) ?? .none
        historyClearHour = defaults.object(forKey: Key.historyClearHour) as? Int ?? FinishedCleanup.defaultHour
        startShortcut = defaults.data(forKey: Key.startShortcut)
            .flatMap { try? JSONDecoder().decode(KeyShortcut.self, from: $0) }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        // 消したプリセットを選んだまま終わっていたら、標準に戻す
        if colorPreset < 0 || colorPreset > Water.builtInPresets.count + userPresets.count {
            colorPreset = 0
        }
        // 前の版で選べた「カスタム」(保存していない色)を選んでいたら、自分の色に移して選ぶ
        if colorPreset == Water.builtInPresets.count + userPresets.count {
            userPresets.append(Water.Preset(name: Self.nextPresetName(after: userPresets), top: customTop, bottom: customBottom))
            if let data = try? JSONEncoder().encode(userPresets) {
                defaults.set(data, forKey: Key.userPresets)
            }
        }
        if !FinishedCleanup.hourChoices.contains(historyClearHour) {
            historyClearHour = FinishedCleanup.defaultHour
        }
        if breakColorPreset < 0 || breakColorPreset >= Water.builtInPresets.count + userPresets.count {
            breakColorPreset = Water.breakDefaultPreset
        }
    }

    var secondsStyle: MenuBarTime.SecondsStyle { secondsUnderHour ? .underHour : .underMinute }

    // MARK: - Pro の機能(使えないときは無料の値)

    /// 今使うマスコット
    var activeSkin: Skin { pro.isPurchased ? skin : .none }
    /// 今使う水の色の番号と、上下の入れ替え。無料では最初の色(Water)だけ
    var activeColorPreset: Int { pro.isPurchased ? colorPreset : 0 }
    var activeSwapColors: Bool { pro.isPurchased && swapColors }
    /// 終わったあとに休憩を始めるか
    var activeBreakEnabled: Bool { pro.isPurchased && breakEnabled }
    /// 休憩の長さ(秒)
    var breakSeconds: Int { breakMinutes * 60 }

    /// Pro の機能で選ぶ値の一覧。設定とペイウォールの下書きの間で写すとき(`ProChoices`)はこれを使う。
    /// Pro の機能を足したら、ここに 1 行と、上の `active…` を足す。
    /// 自分の色は番号より先に写す(番号が自分の色を指していても、写した先で外れないように)
    fileprivate static let proValues: [(Preferences) -> (Preferences) -> Void] = [
        snapshot(\.userPresets),
        snapshot(\.customTop),
        snapshot(\.customBottom),
        snapshot(\.colorPreset),
        snapshot(\.swapColors),
        snapshot(\.skin),
        snapshot(\.breakEnabled),
        snapshot(\.breakMinutes),
        snapshot(\.breakColorPreset),
    ]

    /// 値を読んでおき、あとで別の設定に書く
    private static func snapshot<Value>(
        _ keyPath: ReferenceWritableKeyPath<Preferences, Value>
    ) -> (Preferences) -> (Preferences) -> Void {
        { from in
            let value = from[keyPath: keyPath]
            return { $0[keyPath: keyPath] = value }
        }
    }

    /// 休憩の長さとして選べる分
    static let breakChoices = [1, 3, 5, 10, 15, 20, 30]

    /// 選べるプリセットの数。この番号が色を足す「＋」
    var customIndex: Int { Water.builtInPresets.count + userPresets.count }

    /// 選べるプリセット(最初からあるものの後ろに、この設定で足したもの)
    var presets: [Water.Preset] { Water.builtInPresets + userPresets }

    /// 番号が自分で足したプリセットか
    func isUserPreset(_ index: Int) -> Bool {
        index >= Water.builtInPresets.count && index < customIndex
    }

    /// 番号の色(この設定のカスタムの色・入れ替え・自分の色で)
    func colors(preset index: Int) -> Water.Colors {
        Water.colors(preset: index, customTop: customTop, customBottom: customBottom, swapped: swapColors, in: presets)
    }

    /// 今の水の色。明るい・暗いメニューバーのどちらでも同じ色を使う。Pro でなければ最初の色(Water)
    var waterColors: Water.Colors {
        Water.colors(preset: activeColorPreset, customTop: customTop, customBottom: customBottom,
                     swapped: activeSwapColors, in: presets)
    }

    /// 休憩の間の水の色
    var breakWaterColors: Water.Colors { colors(preset: breakColorPreset) }

    /// 番号の色の名前
    func presetName(_ index: Int) -> String {
        Water.name(preset: index, in: presets)
    }

    /// 選んでいる色の上と下(入れ替える前)
    var selectedColors: (top: UInt32, bottom: UInt32) {
        let list = presets
        if colorPreset >= 0, colorPreset < list.count { return (list[colorPreset].top, list[colorPreset].bottom) }
        return (customTop, customBottom)
    }

    /// 自分の色を足して、それを選ぶ(「＋」を押したとき)。渡さなかった方は、今選んでいる色から始める
    func addPreset(top: UInt32? = nil, bottom: UInt32? = nil) {
        let start = selectedColors
        userPresets.append(Water.Preset(name: Self.nextPresetName(after: userPresets),
                                        top: top ?? start.top, bottom: bottom ?? start.bottom))
        colorPreset = customIndex - 1
    }

    /// 選んでいる色の上か下を変える。自分の色ならその色をその場で直し(保存のボタンはない)、
    /// 最初からある色なら、変えた色で自分の色を足して選ぶ
    func setSelectedColor(top: UInt32? = nil, bottom: UInt32? = nil) {
        guard isUserPreset(colorPreset) else {
            addPreset(top: top, bottom: bottom)
            return
        }
        let i = colorPreset - Water.builtInPresets.count
        if let top { userPresets[i].top = top }
        if let bottom { userPresets[i].bottom = bottom }
    }

    /// 自分の色の名前(マイカラー 1, 2, …。使っていない番号)
    private static func nextPresetName(after presets: [Water.Preset]) -> String {
        let used = Set(presets.map(\.name))
        var number = presets.count + 1
        while used.contains(String(localized: "My Color \(number)")) { number += 1 }
        return String(localized: "My Color \(number)")
    }

    /// 自分で足したプリセットを消す。選んでいた番号がずれないように直す
    func removePreset(at index: Int) {
        guard isUserPreset(index) else { return }
        userPresets.remove(at: index - Water.builtInPresets.count)
        if colorPreset == index {
            colorPreset = 0
        } else if colorPreset > index {
            colorPreset -= 1
        }
        if breakColorPreset == index {
            breakColorPreset = Water.breakDefaultPreset
        } else if breakColorPreset > index {
            breakColorPreset -= 1
        }
    }

    /// ログイン時に起動する・しないを切り替える。失敗したら今の状態のままにする
    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Log.app.error("launch at login: \(String(describing: error), privacy: .public)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// システム設定のログイン項目で変えられたときのために、状態を読み直す
    func refreshLaunchAtLogin() {
        let enabled = SMAppService.mainApp.status == .enabled
        if launchAtLogin != enabled { launchAtLogin = enabled }
    }
}

/// Pro の機能で選んだもの(`Preferences.proValues` の値)。設定とペイウォールの下書きの間で写す
struct ProChoices {
    private let writes: [(Preferences) -> Void]

    init(_ preferences: Preferences) {
        writes = Preferences.proValues.map { $0(preferences) }
    }

    func restore(to preferences: Preferences) {
        writes.forEach { $0(preferences) }
    }
}

/// Pro の項目の変え方(値を変える処理)
typealias ProChange = (Preferences) -> Void

/// 買っていない人の設定画面で Pro の項目を選んだとき、設定は変えずに、その変更を入れたペイウォールを開く
struct ProGate {
    var openPaywall: (@escaping ProChange) -> Void
}

extension Preferences {
    /// Pro の項目を変える。`gate` があれば(買っていない人の設定画面)ペイウォールへ回し、なければそのまま変える
    func changePro(via gate: ProGate?, _ change: @escaping ProChange) {
        if let gate {
            gate.openPaywall(change)
        } else {
            change(self)
        }
    }
}
