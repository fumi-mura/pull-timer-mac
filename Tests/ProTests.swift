import XCTest
@testable import PullTimerMac

final class ProTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        suiteName = "ProTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makePreferences(purchased: Bool) -> Preferences {
        let preferences = Preferences(defaults: defaults, pro: Pro(defaults: defaults, purchased: purchased))
        preferences.skin = .cat
        preferences.colorPreset = 3
        preferences.swapColors = true
        preferences.breakEnabled = true
        preferences.breakMinutes = 5
        return preferences
    }

    /// 買っていなければ、選んだ値は残したまま、使うのは無料の値
    func testLockedUsesFreeValues() {
        let preferences = makePreferences(purchased: false)
        XCTAssertEqual(preferences.activeSkin, Skin.none)
        XCTAssertEqual(preferences.activeColorPreset, 0)
        XCTAssertFalse(preferences.activeSwapColors)
        XCTAssertFalse(preferences.activeBreakEnabled)
        XCTAssertEqual(preferences.skin, .cat)
    }

    func testPurchasedUsesChosenValues() {
        let preferences = makePreferences(purchased: true)
        XCTAssertEqual(preferences.activeSkin, .cat)
        XCTAssertEqual(preferences.activeColorPreset, 3)
        XCTAssertTrue(preferences.activeSwapColors)
        XCTAssertTrue(preferences.activeBreakEnabled)
        XCTAssertEqual(preferences.breakSeconds, 300)
    }

    /// 購入済みかどうかは覚えておき、次に起動したときもすぐ使える
    func testPurchaseIsRemembered() {
        XCTAssertFalse(Pro(defaults: defaults).isPurchased)
        defaults.set(true, forKey: "proPurchased")
        XCTAssertTrue(Pro(defaults: defaults).isPurchased)
    }
}

final class ProPreviewTests: XCTestCase {
    /// 見本は一周のどの時刻でも、どのマスコットでも、休憩のあり・なしでも描ける。引っ張っている間はメニューバーの絵を出さない
    func testPreviewDrawsWholeCycle() {
        let style = StatusIcon.Style(tuning: Tuning.shared, dark: true, water: Water.colors(preset: 0))
        for skin in Skin.allCases {
            for breakEnabled in [false, true] {
                let model = ProPreviewModel()
                let layout = model.layout(skin: skin, style: style, breakSeconds: 300, secondsStyle: .underHour, width: 332)
                XCTAssertGreaterThan(layout.scale, 0)
                XCTAssertLessThanOrEqual(layout.scale, 2)
                let start = Date()
                var sawPull = false
                for step in 0..<200 {
                    let frame = model.frame(
                        at: start.addingTimeInterval(Double(step) * 0.1), skin: skin, style: style,
                        breakColors: Water.colors(preset: Water.breakDefaultPreset), breakEnabled: breakEnabled,
                        breakSeconds: 300, secondsStyle: .underHour, layout: layout, reduceMotion: false
                    )
                    if let image = frame.image {
                        XCTAssertGreaterThan(image.size.width, 0)
                    } else {
                        sawPull = true
                    }
                }
                XCTAssertTrue(sawPull)
            }
        }
    }
}

final class ProChoicesTests: XCTestCase {
    /// ペイウォールの下書きと設定の間で、Pro の選択をそのまま写せる
    func testChoicesCopy() {
        let a = UserDefaults(suiteName: "ProChoicesTests.a")!, b = UserDefaults(suiteName: "ProChoicesTests.b")!
        defer {
            a.removePersistentDomain(forName: "ProChoicesTests.a")
            b.removePersistentDomain(forName: "ProChoicesTests.b")
        }
        let from = Preferences(defaults: a, pro: Pro(defaults: a, purchased: false))
        from.skin = .cat
        from.colorPreset = 2
        from.swapColors = true
        from.breakEnabled = true
        from.breakColorPreset = 4
        let to = Preferences(defaults: b, pro: Pro(defaults: b, purchased: false))
        ProChoices(from).restore(to: to)
        XCTAssertEqual(to.skin, .cat)
        XCTAssertEqual(to.colorPreset, 2)
        XCTAssertTrue(to.swapColors)
        XCTAssertTrue(to.breakEnabled)
        XCTAssertEqual(to.breakColorPreset, 4)
    }

    /// 下書きで足した自分の色は下書きの中だけで見え、買うと設定に移る
    func testDraftPresetsStayInDraft() {
        let a = UserDefaults(suiteName: "ProChoicesTests.c")!, b = UserDefaults(suiteName: "ProChoicesTests.d")!
        defer {
            a.removePersistentDomain(forName: "ProChoicesTests.c")
            b.removePersistentDomain(forName: "ProChoicesTests.d")
        }
        let draft = Preferences(defaults: a, pro: Pro(defaults: a, purchased: false))
        let settings = Preferences(defaults: b, pro: Pro(defaults: b, purchased: false))
        draft.addPreset(top: 0x112233, bottom: 0x445566)
        let index = Water.builtInPresets.count
        XCTAssertEqual(draft.colorPreset, index)
        XCTAssertTrue(draft.isUserPreset(index))
        XCTAssertEqual(Water.describe(draft.colors(preset: index)),
                       Water.describe(Water.colors(preset: -1, customTop: 0x112233, customBottom: 0x445566)))
        XCTAssertFalse(settings.isUserPreset(index))
        ProChoices(draft).restore(to: settings)
        XCTAssertTrue(settings.isUserPreset(index))
        XCTAssertEqual(settings.colorPreset, index)
    }

    /// 「＋」は今の色から自分の色を足して選ぶ。自分の色を選んでいれば色はその場で直り、
    /// 最初からある色を選んでいれば、変えた色で自分の色が足される
    func testAddAndEditColors() {
        let a = UserDefaults(suiteName: "ProChoicesTests.e")!
        defer { a.removePersistentDomain(forName: "ProChoicesTests.e") }
        let prefs = Preferences(defaults: a, pro: Pro(defaults: a, purchased: true))
        let builtIn = Water.builtInPresets.count
        prefs.colorPreset = 2
        prefs.addPreset()
        XCTAssertEqual(prefs.colorPreset, builtIn)
        XCTAssertEqual(prefs.userPresets[0].top, Water.builtInPresets[2].top)
        prefs.setSelectedColor(top: 0xABCDEF)
        XCTAssertEqual(prefs.userPresets.count, 1)
        XCTAssertEqual(prefs.userPresets[0].top, 0xABCDEF)
        XCTAssertEqual(prefs.userPresets[0].bottom, Water.builtInPresets[2].bottom)
        prefs.colorPreset = 1
        prefs.setSelectedColor(bottom: 0x123456)
        XCTAssertEqual(prefs.userPresets.count, 2)
        XCTAssertEqual(prefs.colorPreset, builtIn + 1)
        XCTAssertEqual(prefs.userPresets[1].top, Water.builtInPresets[1].top)
        XCTAssertEqual(prefs.userPresets[1].bottom, 0x123456)
        XCTAssertEqual(Set(prefs.userPresets.map(\.name)).count, 2)
    }
}
