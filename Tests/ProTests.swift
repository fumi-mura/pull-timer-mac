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

    /// 配布版(審査や TestFlight も含む)では、試しの切り替えで Pro にならない
    func testTryingIsIgnoredWhenNotAllowed() {
        let pro = Pro(defaults: defaults, canTry: false)
        pro.tryPurchased = true
        XCTAssertFalse(pro.canTry)
        XCTAssertFalse(pro.isPurchased)
    }

    /// 開発中に残った試しの切り替えは、配布版では読まない
    func testLeftoverTryIsNotReadWhenNotAllowed() {
        defaults.set(true, forKey: "debugProPurchased")
        let pro = Pro(defaults: defaults, canTry: false)
        XCTAssertNil(pro.tryPurchased)
        XCTAssertFalse(pro.isPurchased)
    }

    func testTryingWorksWhenAllowed() {
        let pro = Pro(defaults: defaults, canTry: true)
        pro.tryPurchased = true
        XCTAssertTrue(pro.isPurchased)
        pro.tryPurchased = false
        XCTAssertFalse(pro.isPurchased)
    }
}

final class ProPreviewTests: XCTestCase {
    /// 見本は一周のどの時刻でも、どのマスコットでも、休憩のあり・なしでも描ける。引っ張っている間はメニューバーの絵を出さない
    func testPreviewDrawsWholeCycle() {
        let style = StatusIcon.Style(tuning: Tuning.shared, dark: true, water: Water.standardColors)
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
                        breakColors: Water.colors(builtIn: Water.breakDefaultPreset), breakEnabled: breakEnabled,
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

    /// 初回の案内の見本も一周描ける。引っ張っている間は時間が決まり、数えたあとは丸へ縮んで戻る
    func testOnboardingPreviewDrawsWholeCycle() {
        let style = StatusIcon.Style(tuning: Tuning.shared, dark: false, water: Water.standardColors)
        let model = ProPreviewModel(options: .onboarding)
        let layout = model.layout(skin: .none, style: style, breakSeconds: 300, secondsStyle: .underHour, width: 208)
        XCTAssertEqual(layout.scale, 1)
        let start = Date()
        var pulled = 0
        for step in 0..<120 {
            let frame = model.frame(
                at: start.addingTimeInterval(Double(step) * 0.05), skin: .none, style: style,
                breakColors: Water.colors(builtIn: Water.breakDefaultPreset), breakEnabled: false,
                breakSeconds: 300, secondsStyle: .underHour, layout: layout, reduceMotion: false
            )
            if frame.caption == .pull { pulled = max(pulled, model.drag.seconds) }
        }
        XCTAssertGreaterThan(pulled, TimeMapping.minSeconds)
    }

    /// 一周の場面の順番(ペイウォール: 弾けて終わり、休憩が続く)
    func testFinishScheduleWithBreak() {
        typealias Schedule = ProPreviewModel.Schedule
        var schedule = Schedule(ending: .finish, release: nil)
        XCTAssertEqual(schedule.scene(at: 0.1, breakEnabled: true).rounded, .idle)
        XCTAssertEqual(schedule.scene(at: Schedule.idle, breakEnabled: true).rounded, .pulling(progress: 0))
        XCTAssertEqual(schedule.scene(at: Schedule.idle + Schedule.pull + 0.1, breakEnabled: true).rounded, .pulling(progress: 1))
        schedule.release = .init(settle: 1, impact: 0.5, returnSpeed: 1)
        let runStart = schedule.releaseAt + 1
        XCTAssertEqual(schedule.scene(at: runStart - 0.5, breakEnabled: true).rounded, .returning(sinceRelease: 0.5))
        XCTAssertEqual(schedule.scene(at: runStart + 1, breakEnabled: true).rounded, .running(elapsed: 1))
        let finish = runStart + Double(ProPreviewModel.timerSeconds)
        XCTAssertEqual(schedule.scene(at: finish + 0.1, breakEnabled: true).rounded, .finishing(0.1))
        let countdown = finish + StatusIcon.finishDuration
        XCTAssertEqual(schedule.scene(at: countdown + 0.1, breakEnabled: true).rounded, .countdown(0.1))
        XCTAssertEqual(schedule.scene(at: countdown + 0.1, breakEnabled: false).rounded, .over)
        let rest = countdown + Schedule.countdown
        XCTAssertEqual(schedule.scene(at: rest + 0.1, breakEnabled: true).rounded, .breakRunning(0.1))
        let restFinish = rest + Schedule.breakShown
        XCTAssertEqual(schedule.scene(at: restFinish + 0.1, breakEnabled: true).rounded, .breakFinishing(0.1))
        XCTAssertEqual(schedule.scene(at: restFinish + StatusIcon.finishDuration + 0.1, breakEnabled: true).rounded, .over)
    }

    /// 根元に届くまでをゆっくり描くときは、届くまでの時間だけが延びる
    func testSlowReturnOnlyStretchesUntilImpact() {
        let schedule = ProPreviewModel.Schedule(ending: .finish, release: .init(settle: 1, impact: 0.5, returnSpeed: 0.5))
        let runStart = schedule.releaseAt + 0.5 / 0.5 + 0.5
        XCTAssertEqual(schedule.scene(at: runStart - 0.01, breakEnabled: false).rounded, .returning(sinceRelease: runStart - 0.01 - schedule.releaseAt).rounded)
        XCTAssertEqual(schedule.scene(at: runStart + 0.01, breakEnabled: false).rounded, .running(elapsed: 0.01))
    }

    /// 初回の案内: 少し数えたら丸へ縮み、初めに戻る
    func testCloseSchedule() {
        typealias Schedule = ProPreviewModel.Schedule
        let schedule = Schedule(ending: .close, release: .init(settle: 1, impact: 0.5, returnSpeed: 1))
        let runStart = schedule.releaseAt + 1
        XCTAssertEqual(schedule.scene(at: runStart + 1, breakEnabled: true).rounded, .running(elapsed: 1))
        if case .closing(_, let progress) = schedule.scene(at: runStart + Schedule.runShown + Schedule.close / 2, breakEnabled: true) {
            XCTAssertEqual(progress, 0.5, accuracy: 0.01)
        } else {
            XCTFail("closing")
        }
        XCTAssertEqual(schedule.scene(at: runStart + Schedule.runShown + Schedule.close + 0.1, breakEnabled: true).rounded, .over)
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

private extension ProPreviewModel.Schedule.Scene {
    /// 時刻の足し引きの小さな誤差をなくして比べる
    var rounded: Self {
        func r(_ x: Double) -> Double { (x * 1_000_000).rounded() / 1_000_000 }
        switch self {
        case .idle, .over: return self
        case .pulling(let p): return .pulling(progress: r(p))
        case .returning(let t): return .returning(sinceRelease: r(t))
        case .running(let t): return .running(elapsed: r(t))
        case .closing(let t, let p): return .closing(elapsed: r(t), progress: r(p))
        case .finishing(let t): return .finishing(r(t))
        case .countdown(let t): return .countdown(r(t))
        case .breakRunning(let t): return .breakRunning(r(t))
        case .breakFinishing(let t): return .breakFinishing(r(t))
        }
    }
}
