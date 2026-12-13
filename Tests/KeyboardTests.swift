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
    func testMinutes() {
        XCTAssertEqual(MenuKeyboard.seconds(minutes: "25"), 1500)
        XCTAssertNil(MenuKeyboard.seconds(minutes: "0"))
        XCTAssertNil(MenuKeyboard.seconds(minutes: ""))
        XCTAssertNil(MenuKeyboard.seconds(minutes: String(MenuKeyboard.maxMinutes + 1)))
        XCTAssertEqual(MenuKeyboard.seconds(minutes: String(MenuKeyboard.maxMinutes)), TimeMapping.maxSeconds)
    }

    func testOnlyDigitsAreKept() {
        XCTAssertEqual(MenuKeyboard.digits("2a5"), "25")
        XCTAssertEqual(MenuKeyboard.digits("１２"), "")
        XCTAssertEqual(MenuKeyboard.digits("123456"), "123")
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
        keyboard.minutes = "7"
        XCTAssertNil(keyboard.highlighted)
        XCTAssertEqual(keyboard.secondsToStart, 420)
    }
}
