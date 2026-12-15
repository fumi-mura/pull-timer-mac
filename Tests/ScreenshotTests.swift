import AppKit
import SwiftUI
import XCTest
@testable import PullTimerMac

/// App Store のスクリーンショット(2880×1800)を作る。CI では build/screenshots に書き出し、成果物として受け取る。
/// 書き出せない所(手元の Mac のサンドボックスの中など)では飛ばす。
///
/// 画面はデスクトップを 2 倍に寄せた形: 上にメニューバー、右寄りに Pull Timer のアイコン、その下にメニューやパネル、
/// 左に一言。アイコン・引っ張る形・メニュー・パネル・設定は本物の部品をそのまま描く(窓に置いて描くので、入力欄やスイッチも描ける)。
@MainActor
final class ScreenshotTests: XCTestCase {
    static let outputDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("build/screenshots")

    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "ScreenshotTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        do {
            try FileManager.default.createDirectory(at: Self.outputDirectory, withIntermediateDirectories: true)
        } catch {
            throw XCTSkip("cannot write screenshots: \(error)")
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    override func tearDown() async throws {
        TimeFormat.locale = nil
        TimeFormat.fixedNow = nil
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testScreenshots() throws {
        // CI ではアプリを前面にできないので、書き出す間だけ前面だと答える(スイッチなどを色付きで描くため)
        let restoreActive = Shot.pretendActive()
        defer { restoreActive() }
        // 時計は 9:41
        TimeFormat.fixedNow = Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: Date())
        for language in Shot.Language.allCases {
            TimeFormat.locale = language.locale
            Shot.iconRight = Shot.size.width - 28 - Shot.rightItemsWidth(language) - 30
            try write(pullScene(language), name: "\(language.rawValue)-1-pull")
            try write(menuScene(language), name: "\(language.rawValue)-2-menu")
            try write(typeScene(language), name: "\(language.rawValue)-3-type")
            try write(pomodoroScene(language), name: "\(language.rawValue)-4-pomodoro")
            try write(colorsScene(language), name: "\(language.rawValue)-5-colors")
        }
        // アプリ内課金の審査用(App Store Connect の Pro に付ける。掲載はしない)
        TimeFormat.locale = Shot.Language.en.locale
        Shot.iconRight = Shot.size.width - 28 - Shot.rightItemsWidth(.en) - 30
        try write(paywallScene(.en), name: "review-paywall")
    }

    // MARK: - 場面

    /// 1. 引っ張って、離すだけ
    private func pullScene(_ language: Shot.Language) -> some View {
        let style = Shot.style(water: Water.colors(builtIn: 0))
        let iconWidth = style.diameter
        let origin = CGPoint(x: (Shot.iconRight - iconWidth * Shot.zoom / 2) / Shot.zoom, y: Shot.bar / Shot.zoom / 2)
        let canvas = CGSize(width: Shot.size.width / Shot.zoom, height: Shot.size.height / Shot.zoom)
        let drag = DragModel()
        drag.reset(origin: origin, radius: style.diameter / 2, colors: style.water, animal: nil,
                   ink: StatusIcon.inkColor(style), trailColor: StatusIcon.trailColor(style), canvas: canvas,
                   maxDistance: 600)
        let tip = CGPoint(x: origin.x - 70, y: origin.y + 170)
        let start = Date()
        for frame in 0...30 {
            let u = CGFloat(Easing.smooth(Double(frame) / 30))
            drag.move(to: CGPoint(x: origin.x + (tip.x - origin.x) * u, y: origin.y + (tip.y - origin.y) * u),
                      at: start.addingTimeInterval(Double(frame) / 30))
        }
        drag.seconds = 25 * 60
        let overlay = Shot.render(
            DragOverlayFrame(model: drag, date: start.addingTimeInterval(1), label: .full)
                .frame(width: canvas.width, height: canvas.height)
                .environment(\.locale, language.locale),
            scale: Shot.zoom * 2
        )
        let cursorTip = CGPoint(x: tip.x * Shot.zoom, y: tip.y * Shot.zoom)
        return Shot.Desktop(language: language, caption: language.captions[0], icon: nil) {
            Image(nsImage: overlay)
                .frame(width: Shot.size.width, height: Shot.size.height)
            Shot.Cursor()
                .position(x: cursorTip.x + 14, y: cursorTip.y + 20)
        }
    }

    /// 2. 残り時間はメニューバーに。メニューにはタイマーの一覧
    private func menuScene(_ language: Shot.Language) -> some View {
        let store = makeStore(language)
        let icon = Shot.icon(.running(Shot.running(store)), water: Water.colors(builtIn: 0))
        let menu = Shot.panel(
            MenuPanelView(store: store, notificationsAllowed: true, actions: .silent, keyboard: MenuKeyboard()),
            width: MenuPanelView.width, language: language
        )
        return Shot.Desktop(language: language, caption: language.captions[1], icon: icon) {
            Shot.below(icon: icon, menu)
        }
    }

    /// 3. 長さを打って始める。キーボードショートカットでどこからでも
    private func typeScene(_ language: Shot.Language) -> some View {
        let store = makeStore(language)
        let icon = Shot.icon(.running(Shot.running(store)), water: Water.colors(builtIn: 0))
        let keyboard = MenuKeyboard()
        let menu = Shot.panel(
            MenuPanelView(store: store, notificationsAllowed: true, actions: .silent, keyboard: keyboard),
            width: MenuPanelView.width, language: language,
            // 入力欄にキー入力が向いてから打つ(先に入れると全体が選ばれた形で描かれる)
            prepare: { keyboard.entry = "1h30" }
        )
        return Shot.Desktop(language: language, caption: language.captions[2], icon: icon, keys: ["⌃", "⌥", language.space]) {
            Shot.below(icon: icon, menu)
        }
    }

    /// 4. ポモドーロ(Pro): 終わったら休憩までを数え、パネルで延長か休憩しないかを選べる
    private func pomodoroScene(_ language: Shot.Language) -> some View {
        let breakColors = Water.colors(builtIn: Water.breakDefaultPreset)
        let next = StatusIcon.Running(text: MenuBarTime.text(5 * 60, style: .underHour), level: 1, layers: 1)
        let icon = Shot.icon(.countdown(t: 6.2, next: next), water: breakColors)
        let model = FinishPromptModel()
        model.timerName = language.focus
        model.breakPending = true
        let prompt = Shot.panel(
            FinishPromptView(model: model, extend: {}, skip: {}, allowNotifications: {}),
            width: FinishPromptView.width, language: language
        )
        return Shot.Desktop(language: language, caption: language.captions[3], icon: icon) {
            Shot.below(icon: icon, prompt)
        }
    }

    /// 5. 水の色とマスコット(Pro): 設定の Pro の項目と、メニューバーを走るねこ
    private func colorsScene(_ language: Shot.Language) -> some View {
        let preferences = Preferences(defaults: defaults, pro: Pro(defaults: defaults, purchased: true))
        preferences.colorPreset = 5
        preferences.skin = .cat
        preferences.breakEnabled = true
        let store = makeStore(language)
        let icon = Shot.icon(.running(Shot.running(store)), water: preferences.waterColors, skin: .cat)
        let settings = Shot.render(
            Shot.SettingsWindow(title: language.settings) {
                ProSettings(preferences: preferences, proGate: nil, showsProMark: false)
                    .padding(24)
            }
            .frame(width: 440)
            .environment(\.locale, language.locale),
            scale: 2 * Shot.settingsZoom, width: 440
        )
        return Shot.Desktop(language: language, caption: language.captions[4], icon: icon) {
            Image(nsImage: settings)
                .shadow(color: .black.opacity(0.22), radius: 30, y: 14)
                .position(x: min(Shot.size.width - 60 - settings.size.width / 2,
                                  Shot.iconRight - 40 - settings.size.width / 2 + 200),
                          y: Shot.bar + 30 + settings.size.height / 2)
        }
    }

    /// 審査用: 買っていない人がアイコンの下に開いたペイウォール(本物の大きさ)
    private func paywallScene(_ language: Shot.Language) -> some View {
        let choices = Preferences(defaults: defaults, pro: Pro(defaults: defaults, purchased: true))
        choices.colorPreset = 5
        choices.skin = .cat
        choices.breakEnabled = true
        let pro = Pro(defaults: defaults, purchased: false, canTry: false)
        let paywall = Shot.render(
            PaywallView(choices: choices, pro: pro, secondsStyle: choices.secondsStyle, darkMenuBar: false,
                        close: {}, purchased: {}, resized: { _ in })
                .clipShape(RoundedRectangle(cornerRadius: MenuChrome.cornerRadius))
                .environment(\.locale, language.locale),
            scale: 1.8, width: PaywallView.width
        )
        let icon = Shot.icon(.idle, water: choices.waterColors)
        return Shot.Desktop(language: language, caption: (title: "", detail: ""), icon: icon) {
            Image(nsImage: paywall)
                .shadow(color: .black.opacity(0.22), radius: 20, y: 10)
                .position(x: Shot.iconRight - paywall.size.width / 2 + 120, y: Shot.bar + 8 + paywall.size.height / 2)
        }
    }

    // MARK: - 部品

    private func makeStore(_ language: Shot.Language) -> TimerStore {
        let preferences = Preferences(defaults: defaults, pro: Pro(defaults: defaults, purchased: true))
        var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let store = TimerStore(defaults: defaults, preferences: preferences, notifications: SilentNotifications()) { now }
        for timer in store.timers { store.cancel(timer.id) }
        store.start(seconds: 25 * 60, name: language.focus)
        store.start(seconds: 3 * 60, name: language.tea)
        now += 43
        store.tick()
        return store
    }

    private func write<V: View>(_ view: V, name: String) throws {
        let rep = Shot.bitmap(view.frame(width: Shot.size.width, height: Shot.size.height), size: Shot.size, scale: 2)
        guard let data = rep.representation(using: .png, properties: [:]) else { return XCTFail("no png for \(name)") }
        try data.write(to: Self.outputDirectory.appendingPathComponent("\(name).png"))
    }
}

// MARK: - 描き方

@MainActor
private enum Shot {
    /// 1 枚の大きさ(pt)。2 倍で書き出して 2880×1800
    static let size = CGSize(width: 1440, height: 900)
    /// メニューバーまわりを何倍に寄せるか
    static let zoom: CGFloat = 2
    static let settingsZoom: CGFloat = 1.35
    /// メニューバーの高さ
    static let bar: CGFloat = 24 * zoom
    /// Pull Timer のアイコンの右端(メニューバーの項目は右端が動かない)。右の項目の幅から言語ごとに決める
    static var iconRight: CGFloat = 1010

    /// 右の項目(電池・Wi-Fi・コントロールセンター・時計)の幅
    static func rightItemsWidth(_ language: Language) -> CGFloat {
        NSHostingController(rootView: RightItems(language: language)).sizeThatFits(in: NSSize(width: 2000, height: 200)).width
    }

    enum Language: String, CaseIterable {
        case en = "en-US", ja

        var locale: Locale { Locale(identifier: self == .ja ? "ja_JP" : "en_US") }
        var focus: String { self == .ja ? "集中" : "Focus" }
        var tea: String { self == .ja ? "お茶" : "Tea" }
        var settings: String { self == .ja ? "設定" : "Settings" }
        var space: String { self == .ja ? "スペース" : "Space" }
        var clock: String { self == .ja ? "12月14日(月)  9:41" : "Mon Dec 14  9:41 AM" }

        var captions: [(title: String, detail: String)] {
            switch self {
            case .ja:
                return [
                    ("引っ張って、\n離すだけ。", "遠くまで引くほど、長いタイマーに。"),
                    ("残り時間は、\nメニューバーに。", "いくつものタイマーを同時に。\n名前も付けられます。"),
                    ("打って、\nすぐ始める。", "「25」で25分、「1h」で1時間。\nショートカットで、どのアプリからでも。"),
                    ("ポモドーロも、\nそのまま。", "終わったら休憩へ。休憩の長さと色も選べます。\nPull Timer Pro"),
                    ("好きな色と、\nマスコット。", "水の色は自分でも作れます。\nねこがメニューバーを走ります。\nPull Timer Pro"),
                ]
            case .en:
                return [
                    ("Pull.\nLet go.", "The farther you pull, the longer the timer."),
                    ("Time left,\nalways in sight.", "Run several timers at once, and name them."),
                    ("Type it.\nStart it.", "\"25\" for 25 minutes, \"1h\" for an hour.\nOpen it from any app with a shortcut."),
                    ("Pomodoro,\nbuilt in.", "Roll straight into a break, with its own length and color.\nPull Timer Pro"),
                    ("Your colors.\nYour mascot.", "Make your own water colors,\nand let a cat run in your menu bar.\nPull Timer Pro"),
                ]
            }
        }
    }

    // メニューバーの絵

    static func style(water: Water.Colors) -> StatusIcon.Style {
        StatusIcon.Style(tuning: .shared, dark: false, water: water)
    }

    static func running(_ store: TimerStore) -> StatusIcon.Running {
        let front = store.timers.min { $0.endDate < $1.endDate }!
        let remaining = store.remaining(front)
        return StatusIcon.Running(text: MenuBarTime.text(remaining, style: .underHour),
                                  level: CGFloat(remaining) / CGFloat(front.duration), layers: store.timers.count)
    }

    /// メニューバーの絵を寄せた大きさで
    static func icon(_ phase: IconPhase, water: Water.Colors, skin: Skin = .none) -> NSImage {
        let iconStyle = Shot.style(water: water)
        let painter = skin.makePainter()
        let frame = IconFrame(now: Date(), style: iconStyle, wave: StatusIcon.Wave(amplitude: 1, phase: 2.4),
                              reduceMotion: false, pop: Tuning.shared.pop, front: nil)
        return ProPreviewModel.scaled(painter.image(for: phase, frame: frame), by: zoom, tint: .black)
    }

    /// メニューと同じ見た目の面に載せて、寄せた大きさの絵にする
    static func panel<V: View>(_ content: V, width: CGFloat, language: Language,
                               prepare: (() -> Void)? = nil) -> NSImage {
        render(
            content
                .frame(width: width)
                .background(RoundedRectangle(cornerRadius: MenuChrome.cornerRadius).fill(Color(white: 0.965)))
                .overlay(RoundedRectangle(cornerRadius: MenuChrome.cornerRadius)
                    .strokeBorder(Color.black.opacity(0.1), lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: MenuChrome.cornerRadius))
                .environment(\.locale, language.locale),
            scale: zoom * 2, width: width, prepare: prepare
        )
    }

    /// アイコンの真下に、真ん中をそろえて置く(本物のメニューと同じ)
    static func below(icon: NSImage?, _ image: NSImage) -> some View {
        let center = iconRight - (icon?.size.width ?? 0) / 2
        let x = min(max(center, image.size.width / 2 + 24), size.width - image.size.width / 2 - 24)
        return Image(nsImage: image)
            .shadow(color: .black.opacity(0.2), radius: 26, y: 12)
            .position(x: x, y: bar + 4 * zoom + image.size.height / 2)
    }

    /// 中身に合わせた大きさで描く。返す絵の大きさ(pt)は scale / 2 倍
    static func render<V: View>(_ view: V, scale: CGFloat, width: CGFloat = 4000,
                                prepare: (() -> Void)? = nil) -> NSImage {
        let measured = NSHostingController(rootView: view).sizeThatFits(in: NSSize(width: width, height: 4000))
        let natural = NSSize(width: ceil(measured.width), height: ceil(measured.height))
        let rep = bitmap(view, size: natural, scale: scale, prepare: prepare)
        let image = NSImage(size: NSSize(width: natural.width * scale / 2, height: natural.height * scale / 2))
        image.addRepresentation(rep)
        rep.size = image.size
        return image
    }

    /// 画面の外の窓に置いて描く(入力欄やスイッチなどの AppKit の部品も描ける)
    /// NSApplication.isActive をいつも true にする。戻す関数を返す
    static func pretendActive() -> () -> Void {
        let selector = #selector(getter: NSApplication.isActive)
        guard let method = class_getInstanceMethod(NSApplication.self, selector) else { return {} }
        let block: @convention(block) (NSApplication) -> Bool = { _ in true }
        let original = method_setImplementation(method, imp_implementationWithBlock(block))
        return { method_setImplementation(method, original) }
    }

    static func bitmap<V: View>(_ view: V, size: NSSize, scale: CGFloat, prepare: (() -> Void)? = nil) -> NSBitmapImageRep {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = ShotWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.makeKeyAndOrderFront(nil)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        if let prepare {
            prepare()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.orderOut(nil)
        return rep
    }

    // 画面

    /// デスクトップ: 壁紙・メニューバー・左の一言、と場面ごとの中身
    struct Desktop<Content: View>: View {
        var language: Language
        var caption: (title: String, detail: String)
        var icon: NSImage?
        var keys: [String] = []
        @ViewBuilder var content: () -> Content

        var body: some View {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(red: 0.80, green: 0.87, blue: 0.98), Color(red: 0.93, green: 0.87, blue: 0.97)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color.white.opacity(0.55), .clear], center: UnitPoint(x: 0.2, y: 0.75),
                               startRadius: 0, endRadius: 700)
                MenuBar(language: language, icon: icon)
                VStack(alignment: .leading, spacing: 26) {
                    Text(caption.title)
                        .font(.system(size: 64, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.11, green: 0.14, blue: 0.22))
                        .lineSpacing(4)
                    Text(caption.detail)
                        .font(.system(size: 26, weight: .medium, design: .rounded))
                        .foregroundStyle(Color(red: 0.11, green: 0.14, blue: 0.22).opacity(0.62))
                        .lineSpacing(6)
                    if !keys.isEmpty {
                        HStack(spacing: 12) {
                            ForEach(keys, id: \.self) { key in
                                Text(key)
                                    .font(.system(size: 30, weight: .medium, design: .rounded))
                                    .foregroundStyle(Color(red: 0.11, green: 0.14, blue: 0.22).opacity(0.8))
                                    .frame(minWidth: 64, minHeight: 64)
                                    .padding(.horizontal, 10)
                                    .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.85)))
                                    .shadow(color: .black.opacity(0.1), radius: 4, y: 3)
                            }
                        }
                        .padding(.top, 6)
                    }
                }
                .frame(width: 560, alignment: .leading)
                .position(x: 96 + 280, y: size.height / 2 + 30)
                content()
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .environment(\.locale, language.locale)
        }
    }

    /// メニューバー: 右に Pull Timer のアイコン、電池・Wi-Fi・検索・コントロールセンター・時計
    struct MenuBar: View {
        var language: Language
        var icon: NSImage?

        var body: some View {
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color.white.opacity(0.45))
                    .frame(width: size.width, height: bar)
                if let icon {
                    Image(nsImage: icon)
                        .position(x: iconRight - icon.size.width / 2, y: bar / 2)
                }
                RightItems(language: language)
                    .frame(width: size.width - 28, height: bar, alignment: .trailing)
            }
            .frame(width: size.width, height: bar, alignment: .topLeading)
        }
    }

    /// メニューバーの右の項目
    struct RightItems: View {
        var language: Language

        var body: some View {
            HStack(spacing: 26) {
                ForEach(["battery.75percent", "wifi", "switch.2"], id: \.self) { name in
                    Image(systemName: name)
                }
                Text(language.clock)
                    .font(.system(size: 13 * zoom, weight: .medium))
            }
            .font(.system(size: 14 * zoom, weight: .medium))
            .foregroundStyle(.black.opacity(0.85))
            .fixedSize()
        }
    }

    /// 設定の窓(閉じるボタンなどと題名)
    struct SettingsWindow<Content: View>: View {
        var title: String
        @ViewBuilder var content: () -> Content

        var body: some View {
            VStack(spacing: 0) {
                ZStack {
                    HStack(spacing: 8) {
                        Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                        Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
                        Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25))
                        Spacer()
                    }
                    .frame(height: 12)
                    Text(title).font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 14)
                .frame(height: 32)
                content()
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.985)))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    /// 矢印のカーソル
    struct Cursor: View {
        var body: some View {
            ZStack {
                Image(systemName: "cursorarrow").font(.system(size: 34, weight: .regular))
                    .foregroundStyle(.white)
                    .offset(x: 1, y: 1)
                Image(systemName: "cursorarrow").font(.system(size: 34, weight: .regular))
                    .foregroundStyle(.black)
            }
        }
    }
}

/// 描くための窓。前面に出なくてもキー入力を受け取れる形にして、スイッチなどを有効な色で描かせる
private final class ShotWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

/// 通知を出さない
private final class SilentNotifications: TimerNotifications {
    func schedule(_ timer: RunningTimer) {}
    func cancel(_ id: UUID) {}
}

private extension MenuPanelController.Actions {
    static var silent: Self {
        Self(cancel: { _ in }, restart: { _ in }, remove: { _ in }, rename: { _, _ in }, start: { _ in },
             openSettings: {}, openNotificationSettings: {}, quit: {})
    }
}
