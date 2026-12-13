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

    /// お試しの間は使えるが、休憩はすぐ終わるよう短い
    func testTrialUnlocksWithShortBreak() {
        let preferences = makePreferences(purchased: false)
        preferences.pro.isTrying = true
        XCTAssertEqual(preferences.activeSkin, .cat)
        XCTAssertTrue(preferences.activeBreakEnabled)
        XCTAssertEqual(preferences.breakSeconds, Preferences.trialBreakSeconds)
    }

    /// 購入済みかどうかは覚えておき、次に起動したときもすぐ使える
    func testPurchaseIsRemembered() {
        XCTAssertFalse(Pro(defaults: defaults).isPurchased)
        defaults.set(true, forKey: "proPurchased")
        XCTAssertTrue(Pro(defaults: defaults).isPurchased)
    }

    /// 買わずに閉じたら、開く前の選択に戻す
    func testChoicesRestore() {
        let preferences = makePreferences(purchased: false)
        let saved = ProChoices(preferences)
        preferences.skin = .none
        preferences.colorPreset = 1
        preferences.breakEnabled = false
        saved.restore(to: preferences)
        XCTAssertEqual(preferences.skin, .cat)
        XCTAssertEqual(preferences.colorPreset, 3)
        XCTAssertTrue(preferences.breakEnabled)
    }
}
