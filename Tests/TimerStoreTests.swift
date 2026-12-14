import XCTest
@testable import PullTimerMac

/// 通知を出さずに、予約と取り消しを記録するだけ
private final class RecordingNotifications: TimerNotifications {
    var scheduled: [UUID] = []
    var canceled: [UUID] = []
    func schedule(_ timer: RunningTimer) { scheduled.append(timer.id) }
    func cancel(_ id: UUID) { canceled.append(id) }
}

/// 進め方を決められる時計
private final class TestClock {
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    func advance(_ seconds: TimeInterval) { now += seconds }
}

final class TimerStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var preferences: Preferences!
    private var notifications: RecordingNotifications!
    private var clock: TestClock!

    override func setUp() {
        suiteName = "TimerStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        preferences = Preferences(defaults: defaults, pro: Pro(defaults: defaults, purchased: true))
        notifications = RecordingNotifications()
        clock = TestClock()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makeStore() -> TimerStore {
        TimerStore(defaults: defaults, preferences: preferences, notifications: notifications) { [clock] in clock!.now }
    }

    func testNumbersCountUpFromTheLargest() {
        let store = makeStore()
        store.start(seconds: 60)
        store.start(seconds: 60)
        XCTAssertEqual(store.timers.map(\.number), [1, 2])
        store.cancel(store.timers[0].id)
        store.start(seconds: 60)
        XCTAssertEqual(store.timers.map(\.number).sorted(), [2, 3])
        XCTAssertEqual(notifications.scheduled.count, 3)
        XCTAssertEqual(notifications.canceled.count, 1)
    }

    func testRemainingNeverShowsMoreThanTheDuration() {
        let store = makeStore()
        // 水が戻るのを待つ間も、設定した長さから見せる
        store.start(seconds: 10, after: 0.6)
        XCTAssertEqual(store.remaining(store.timers[0]), 10)
        clock.advance(3.6)
        store.tick()
        XCTAssertEqual(store.remaining(store.timers[0]), 7)
    }

    func testFinishedTimerMovesToHistory() {
        let store = makeStore()
        var finishedNames: [Int] = []
        store.onFinish = { finishedNames.append($0.number) }
        store.start(seconds: 60)
        clock.advance(60)
        store.tick()
        XCTAssertTrue(store.timers.isEmpty)
        XCTAssertEqual(store.finished.map(\.number), [1])
        XCTAssertEqual(finishedNames, [1])
    }

    func testBreakStartsOnlyWhenEnabled() {
        let store = makeStore()
        store.start(seconds: 60)
        let timer = store.timers[0]
        clock.advance(60)
        store.tick()
        store.startBreak(after: timer)
        XCTAssertTrue(store.timers.isEmpty)

        preferences.breakEnabled = true
        preferences.breakMinutes = 5
        clock.advance(10)
        store.startBreak(after: timer)
        let breakTimer = try! XCTUnwrap(store.timers.first)
        XCTAssertTrue(breakTimer.isBreak)
        XCTAssertEqual(breakTimer.number, 0)
        XCTAssertEqual(breakTimer.followsID, timer.id)
        // 休憩は、カウントダウンが済んだ今から数える
        XCTAssertEqual(breakTimer.endDate, clock.now + 300)
    }

    func testFinishedBreakIsNotKeptInHistory() {
        preferences.breakEnabled = true
        let store = makeStore()
        store.start(seconds: 60)
        let timer = store.timers[0]
        clock.advance(60)
        store.tick()
        store.startBreak(after: timer)
        clock.advance(300)
        store.tick()
        XCTAssertEqual(store.finished.map(\.id), [timer.id])
    }

    func testExtendingCancelsTheFollowingBreak() {
        preferences.breakEnabled = true
        let store = makeStore()
        store.start(seconds: 60)
        let timer = store.timers[0]
        clock.advance(60)
        store.tick()
        store.startBreak(after: timer)
        let breakID = store.timers[0].id

        store.extend(timer)
        XCTAssertEqual(store.timers.count, 1)
        XCTAssertFalse(store.timers[0].isBreak)
        XCTAssertEqual(store.timers[0].number, 1)
        XCTAssertEqual(store.timers[0].duration, 300)
        XCTAssertTrue(store.finished.isEmpty)
        XCTAssertTrue(notifications.canceled.contains(breakID))
    }

    func testExtendTakesANewNumberWhenTheOldOneIsUsed() {
        let store = makeStore()
        store.start(seconds: 60)
        let timer = store.timers[0]
        clock.advance(60)
        store.tick()
        store.start(seconds: 600)
        store.extend(timer)
        XCTAssertEqual(store.timers.map(\.number).sorted(), [1, 2])
    }

    func testExtendFromNotificationFindsTheTimerById() {
        let store = makeStore()
        store.start(seconds: 60)
        let id = store.timers[0].id
        clock.advance(60)
        store.tick()
        store.extend(id: id, by: 120)
        XCTAssertEqual(store.timers.map(\.duration), [120])
    }

    func testRenameAndResetToDefault() {
        let store = makeStore()
        store.start(seconds: 60)
        let id = store.timers[0].id
        store.rename(id, to: "  Tea  ")
        XCTAssertEqual(store.timers[0].customName, "Tea")
        store.rename(id, to: "   ")
        XCTAssertNil(store.timers[0].customName)
    }

    func testNumbersKeepCountingAfterOneFinishes() {
        let store = makeStore()
        store.start(seconds: 60)
        clock.advance(60)
        store.tick()
        store.start(seconds: 60)
        XCTAssertEqual(store.timers.map(\.number), [2])
        clock.advance(60)
        store.tick()
        for timer in store.finished { store.removeFinished(timer.id) }
        store.start(seconds: 60)
        XCTAssertEqual(store.timers.map(\.number), [1])
    }

    func testRestartKeepsTheNumber() {
        let store = makeStore()
        store.start(seconds: 60)
        let first = store.timers[0].id
        store.start(seconds: 600)
        clock.advance(60)
        store.tick()
        store.restart(first)
        XCTAssertEqual(store.timers.map(\.number).sorted(), [1, 2])
        store.start(seconds: 60)
        XCTAssertEqual(store.timers.map(\.number).sorted(), [1, 2, 3])
    }

    func testRestartUsesTheSameLengthAndName() {
        let store = makeStore()
        store.start(seconds: 90, name: "Tea")
        let id = store.timers[0].id
        clock.advance(90)
        store.tick()
        store.restart(id)
        XCTAssertTrue(store.finished.isEmpty)
        XCTAssertEqual(store.timers.map(\.duration), [90])
        XCTAssertEqual(store.timers.map(\.customName), ["Tea"])
    }

    func testRestoreKeepsRunningAndMovesMissedToHistory() {
        let first = makeStore()
        first.start(seconds: 60)
        first.start(seconds: 600)
        let short = first.timers[0].id
        let long = first.timers[1].id

        // アプリが止まっている間に短い方が終わる
        clock.advance(120)
        let second = makeStore()
        XCTAssertEqual(second.timers.map(\.id), [long])
        XCTAssertEqual(second.finished.map(\.id), [short])
        XCTAssertEqual(second.remaining(second.timers[0]), 480)
    }

    func testRestoreStartsABreakThatShouldStillBeRunning() {
        preferences.breakEnabled = true
        preferences.breakMinutes = 5
        let first = makeStore()
        first.start(seconds: 60)
        let id = first.timers[0].id

        clock.advance(120)
        let second = makeStore()
        let breakTimer = try! XCTUnwrap(second.timers.first)
        XCTAssertTrue(breakTimer.isBreak)
        XCTAssertEqual(breakTimer.followsID, id)
        // 休憩は、止まっている間に終わった時刻から数える
        XCTAssertEqual(second.remaining(breakTimer), 240)
    }

    func testRestoreReadsTheOldFormat() throws {
        let old = RunningTimer(number: 3, duration: 60, endDate: clock.now + 30)
        defaults.set(try JSONEncoder().encode([old]), forKey: "runningTimers")
        let store = makeStore()
        XCTAssertEqual(store.timers.map(\.number), [3])
    }
}
