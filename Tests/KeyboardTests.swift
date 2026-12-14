import AppKit
import Carbon.HIToolbox
import XCTest
@testable import PullTimerMac

final class KeyShortcutTests: XCTestCase {
    func testDisplayUsesMenuOrder() {
        let shortcut = KeyShortcut(keyCode: UInt16(kVK_ANSI_T), modifiers: [.command, .shift, .option, .control], key: "T")
        XCTAssertEqual(shortcut.display, "⌃⌥⇧⌘T")
    }

    func testNamedKeys() {
        XCTAssertEqual(KeyShortcut(keyCode: UInt16(kVK_UpArrow), modifiers: .option, key: "").display, "⌥↑")
        XCTAssertEqual(KeyShortcut(keyCode: UInt16(kVK_F5), modifiers: [], key: "").display, "F5")
    }

    func testCarbonModifiers() {
        let shortcut = KeyShortcut(keyCode: UInt16(kVK_Space), modifiers: [.control, .option], key: " ")
        XCTAssertEqual(shortcut.carbonModifiers, UInt32(controlKey | optionKey))
        XCTAssertEqual(KeyShortcut(keyCode: 0, modifiers: [.command, .shift], key: "A").carbonModifiers,
                       UInt32(cmdKey | shiftKey))
    }

    func testNeedsModifierUnlessFunctionKey() {
        XCTAssertFalse(KeyShortcut(keyCode: UInt16(kVK_ANSI_A), modifiers: [], key: "A").isAllowed)
        XCTAssertFalse(KeyShortcut(keyCode: UInt16(kVK_ANSI_A), modifiers: .shift, key: "A").isAllowed)
        XCTAssertTrue(KeyShortcut(keyCode: UInt16(kVK_ANSI_A), modifiers: .control, key: "A").isAllowed)
        XCTAssertTrue(KeyShortcut(keyCode: UInt16(kVK_F13), modifiers: [], key: "").isAllowed)
    }

    func testOnlyKeepsUsedModifiers() {
        let shortcut = KeyShortcut(keyCode: 0, modifiers: [.command, .capsLock, .function], key: "A")
        XCTAssertEqual(shortcut.modifierFlags, .command)
    }

    func testSavedAndRestored() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "KeyShortcutTests"))
        defaults.removePersistentDomain(forName: "KeyShortcutTests")
        let shortcut = KeyShortcut(keyCode: UInt16(kVK_Space), modifiers: [.control, .option], key: " ")
        Preferences(defaults: defaults).startShortcut = shortcut
        XCTAssertEqual(Preferences(defaults: defaults).startShortcut, shortcut)
        Preferences(defaults: defaults).startShortcut = nil
        XCTAssertNil(Preferences(defaults: defaults).startShortcut)
    }
}

final class MenuKeyboardTests: XCTestCase {
    func testPlainNumberIsMinutes() {
        XCTAssertEqual(MenuKeyboard.seconds(entry: "25"), 1500)
        XCTAssertEqual(MenuKeyboard.seconds(entry: " 25 "), 1500)
        XCTAssertNil(MenuKeyboard.seconds(entry: "0"))
        XCTAssertNil(MenuKeyboard.seconds(entry: ""))
    }

    func testUnits() {
        XCTAssertEqual(MenuKeyboard.seconds(entry: "1h"), 3600)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "90s"), 90)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "25m"), 1500)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "1h30m"), 5400)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "1h 30m 15s"), 5415)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "1.5h"), 5400)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "1H"), 3600)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "10 min"), 600)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "45sec"), 45)
    }

    func testNumberAfterUnitIsTheNextUnit() {
        XCTAssertEqual(MenuKeyboard.seconds(entry: "1h30"), 5400)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "2m30"), 150)
        XCTAssertNil(MenuKeyboard.seconds(entry: "30s5"))
    }

    func testJapaneseAndFullWidth() {
        XCTAssertEqual(MenuKeyboard.seconds(entry: "１時間"), 3600)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "2時間15分"), 8100)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "９０秒"), 90)
        XCTAssertEqual(MenuKeyboard.seconds(entry: "２５"), 1500)
    }

    func testUnreadable() {
        XCTAssertNil(MenuKeyboard.seconds(entry: "abc"))
        XCTAssertNil(MenuKeyboard.seconds(entry: "h"))
        XCTAssertNil(MenuKeyboard.seconds(entry: "30m1h"))
        XCTAssertNil(MenuKeyboard.seconds(entry: "1h1h"))
        XCTAssertNil(MenuKeyboard.seconds(entry: "1..5h"))
        XCTAssertNil(MenuKeyboard.seconds(entry: "0.2s"))
    }

    func testLongestIsTwelveHours() {
        XCTAssertEqual(MenuKeyboard.seconds(entry: "12h"), TimeMapping.maxSeconds)
        XCTAssertNil(MenuKeyboard.seconds(entry: "12h1s"))
        XCTAssertNil(MenuKeyboard.seconds(entry: "721"))
    }

    func testArrowsMoveInTheGrid() {
        let left = UInt16(kVK_LeftArrow), right = UInt16(kVK_RightArrow)
        let down = UInt16(kVK_DownArrow), up = UInt16(kVK_UpArrow)
        XCTAssertEqual(MenuKeyboard.move(nil, keyCode: down, count: 9), 0)
        XCTAssertEqual(MenuKeyboard.move(0, keyCode: right, count: 9), 1)
        XCTAssertEqual(MenuKeyboard.move(2, keyCode: right, count: 9), 2)
        XCTAssertEqual(MenuKeyboard.move(3, keyCode: left, count: 9), 3)
        XCTAssertEqual(MenuKeyboard.move(4, keyCode: left, count: 9), 3)
        XCTAssertEqual(MenuKeyboard.move(1, keyCode: down, count: 9), 4)
        XCTAssertEqual(MenuKeyboard.move(7, keyCode: down, count: 9), 7)
        XCTAssertEqual(MenuKeyboard.move(7, keyCode: up, count: 9), 4)
        XCTAssertEqual(MenuKeyboard.move(1, keyCode: up, count: 9), 1)
    }

    func testReturnStartsTypedOrChosen() {
        let keyboard = MenuKeyboard()
        XCTAssertNil(keyboard.secondsToStart)
        keyboard.highlighted = 2
        XCTAssertEqual(keyboard.secondsToStart, MenuPanelView.durations[2])
        keyboard.entry = "7"
        XCTAssertNil(keyboard.highlighted)
        XCTAssertEqual(keyboard.secondsToStart, 420)
    }
}
