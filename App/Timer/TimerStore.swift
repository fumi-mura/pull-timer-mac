import AppKit
import Observation

struct RunningTimer: Identifiable, Equatable, Codable {
    var id = UUID()
    /// 「タイマー1」の 1。名前は表示する言語で作る。休憩は 0
    var number: Int
    let duration: Int
    let endDate: Date
    /// タイマーが終わったあとに自動で始まった休憩か。休憩のあとには続けない
    var isBreak = false
    /// あとから付けた名前。なければ「タイマー1」など
    var customName: String?
    /// 休憩なら、その前に終わったタイマー。そのタイマーを延長したら休憩は取り消す
    var followsID: UUID?

    var defaultName: String {
        isBreak ? String(localized: "Break") : String(localized: "Timer \(number)")
    }

    var name: String { customName ?? defaultName }

    init(number: Int, duration: Int, endDate: Date, isBreak: Bool = false, customName: String? = nil, followsID: UUID? = nil) {
        self.number = number
        self.duration = duration
        self.endDate = endDate
        self.isBreak = isBreak
        self.customName = customName
        self.followsID = followsID
    }

    // isBreak を持たない古い保存データも読めるようにする
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        number = try c.decode(Int.self, forKey: .number)
        duration = try c.decode(Int.self, forKey: .duration)
        endDate = try c.decode(Date.self, forKey: .endDate)
        isBreak = try c.decodeIfPresent(Bool.self, forKey: .isBreak) ?? false
        customName = try c.decodeIfPresent(String.self, forKey: .customName)
        followsID = try c.decodeIfPresent(UUID.self, forKey: .followsID)
    }
}

/// 通知の予約と取り消し。テストでは記録するだけのものに差し替える
protocol TimerNotifications: AnyObject {
    func schedule(_ timer: RunningTimer)
    func cancel(_ id: UUID)
}

extension NotificationScheduler: TimerNotifications {}

/// 動いているタイマーの一覧。残り時間は終了時刻から計算する。
/// アプリが落ちても戻せるよう、増えたり減ったりするたびに保存し、次に起動したときに読み込む。
/// 終わったタイマーは、メニューからもう一度始められるよう午前 3 時まで残す(休憩は残さない)。
@Observable
final class TimerStore {
    private(set) var timers: [RunningTimer] = []
    /// 終わったタイマー。endDate が終わった時刻
    private(set) var finished: [RunningTimer] = []
    /// 最近終わったタイマー(休憩も含む)。通知の［＋5分］で延長するときに探す
    @ObservationIgnored private var recentlyEnded: [RunningTimer] = []
    private(set) var now = Date()

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let notifications: TimerNotifications
    /// 今の時刻。テストでは進め方を決められるものに差し替える
    @ObservationIgnored private let clock: () -> Date
    private static let savedKey = "runningTimers"

    /// 表示の更新(メニューバー)に使う。
    var onChange: (() -> Void)?
    var onFinish: ((RunningTimer) -> Void)?

    private var ticker: Timer?
    private var sleepActivity: NSObjectProtocol?

    init(
        defaults: UserDefaults = .standard,
        preferences: Preferences = .shared,
        notifications: TimerNotifications = NotificationScheduler.shared,
        clock: @escaping () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.preferences = preferences
        self.notifications = notifications
        self.clock = clock
        now = clock()
        restore()
    }

    var soonest: RunningTimer? { timers.min { $0.endDate < $1.endDate } }

    /// 残りの秒(切り上げ)。数え始める前(start の delay の間)も、設定した長さより多くは見せない
    func remaining(_ timer: RunningTimer) -> Int {
        min(timer.duration, max(0, Int(timer.endDate.timeIntervalSince(now).rounded(.up))))
    }

    /// 残りの秒(切り上げない)。動物の走る速さをなめらかに変えるため
    func remainingTime(_ timer: RunningTimer) -> TimeInterval {
        min(TimeInterval(timer.duration), max(0, timer.endDate.timeIntervalSince(now)))
    }

    /// - Parameter delay: 数え始めるまでの秒。引っ張って離したときは、水が根元に戻って
    ///   メニューバーに出るまで待ち、設定した長さ(10 秒なら 0:10)から見えるようにする
    func start(seconds: Int, name: String? = nil, after delay: TimeInterval = 0) {
        let timer = RunningTimer(
            number: nextNumber(),
            duration: seconds,
            endDate: clock().addingTimeInterval(delay + TimeInterval(seconds)),
            customName: name
        )
        add(timer)
    }

    /// 名前を変える。空なら「タイマー1」などに戻す。動いているタイマーは通知の題名も変える
    func rename(_ id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = trimmed.isEmpty ? nil : trimmed
        if let index = timers.firstIndex(where: { $0.id == id }) {
            timers[index].customName = value
            notifications.schedule(timers[index])
        } else if let index = finished.firstIndex(where: { $0.id == id }) {
            finished[index].customName = value
        } else {
            return
        }
        save()
        onChange?()
    }

    /// 終わったタイマーを延長する(休憩も延長できる)。続いて始まった休憩があれば取り消す
    func extend(_ timer: RunningTimer, by seconds: Int = 300) {
        finished.removeAll { $0.id == timer.id }
        for running in timers where running.followsID == timer.id {
            timers.removeAll { $0.id == running.id }
            notifications.cancel(running.id)
        }
        let used = Set(timers.filter { !$0.isBreak }.map(\.number))
        let extended = RunningTimer(
            number: timer.isBreak ? 0 : (used.contains(timer.number) ? nextNumber() : timer.number),
            duration: seconds,
            endDate: clock().addingTimeInterval(TimeInterval(seconds)),
            isBreak: timer.isBreak,
            customName: timer.customName,
            followsID: timer.followsID
        )
        add(extended)
    }

    /// 通知の［＋5分］から。終わったタイマーを ID で探して延長する
    func extend(id: UUID, by seconds: Int = 300) {
        guard let timer = finished.first(where: { $0.id == id }) ?? recentlyEnded.first(where: { $0.id == id }) else { return }
        extend(timer, by: seconds)
    }

    /// 終わったタイマーに続けて休憩を始める(休憩前のカウントダウンが終わったとき)。今から休憩の長さを数える
    func startBreak(after timer: RunningTimer) {
        guard let next = breakTimer(after: timer, from: clock()) else { return }
        add(next)
    }

    /// 終わったタイマーを、同じ長さと名前でもう一度始める
    func restart(_ id: UUID) {
        guard let timer = finished.first(where: { $0.id == id }) else { return }
        finished.removeAll { $0.id == id }
        // 同じタイマーをもう一度なので、番号もそのまま(同じ番号が動いていれば新しい番号)
        let used = Set(timers.filter { !$0.isBreak }.map(\.number))
        add(RunningTimer(
            number: used.contains(timer.number) ? nextNumber() : timer.number,
            duration: timer.duration,
            endDate: clock().addingTimeInterval(TimeInterval(timer.duration)),
            customName: timer.customName
        ))
    }

    /// 午前 3 時を過ぎたら、終わったタイマーを消す
    /// 終わったタイマーを履歴から消す(メニューの行の［×］)
    func removeFinished(_ id: UUID) {
        guard finished.contains(where: { $0.id == id }) else { return }
        finished.removeAll { $0.id == id }
        save()
        onChange?()
    }

    func removeOldFinished() {
        let now = clock()
        let hour = preferences.historyClearHour
        let kept = finished.filter { FinishedCleanup.shouldKeep(finishedAt: $0.endDate, now: now, hour: hour) }
        if kept.count != finished.count {
            finished = kept
            save()
        }
    }

    private func add(_ timer: RunningTimer) {
        let seconds = timer.duration
        timers.append(timer)
        save()
        notifications.schedule(timer)
        startTicking()
        updateSleepPrevention()
        tick()
        VoiceOver.announce(String(localized: "\(timer.name) started, \(TimeFormat.spoken(seconds))"))
    }

    func cancel(_ id: UUID) {
        guard let timer = timers.first(where: { $0.id == id }) else { return }
        timers.removeAll { $0.id == id }
        save()
        notifications.cancel(id)
        updateSleepPrevention()
        tick()
        VoiceOver.announce(String(localized: "\(timer.name) canceled"))
    }

    /// 「タイマー1」「タイマー2」… 空いている一番小さい番号を使う。
    /// 次のタイマーの番号。動いているタイマーと終わったタイマー(メニューの履歴)の一番大きい番号の次。
    /// 続けて使っても「タイマー1」ばかりにならず、1・2・3 と進む。履歴が消える(午前 3 時など)と 1 に戻る
    private func nextNumber() -> Int {
        ((timers + finished).filter { !$0.isBreak }.map(\.number).max() ?? 0) + 1
    }

    // MARK: - 保存と復元

    private struct Saved: Codable {
        var timers: [RunningTimer]
        var finished: [RunningTimer]
    }

    private func save() {
        if timers.isEmpty && finished.isEmpty {
            defaults.removeObject(forKey: Self.savedKey)
        } else if let data = try? JSONEncoder().encode(Saved(timers: timers, finished: finished)) {
            defaults.set(data, forKey: Self.savedKey)
        }
    }

    private func load() -> Saved? {
        guard let data = defaults.data(forKey: Self.savedKey) else { return nil }
        if let saved = try? JSONDecoder().decode(Saved.self, from: data) { return saved }
        // 終わったタイマーを残す前の形(動いているタイマーだけの配列)
        if let timers = try? JSONDecoder().decode([RunningTimer].self, from: data) {
            return Saved(timers: timers, finished: [])
        }
        return nil
    }

    /// 前回動いていたタイマーを戻す。止まっている間に終わったものは、OS が通知を出しているので捨てる。
    private func restore() {
        guard let stored = load() else { return }
        let saved = stored.timers
        let now = clock()
        timers = saved.filter { $0.endDate > now }
        let missed = saved.filter { $0.endDate <= now }
        finished = stored.finished + missed.filter { !$0.isBreak }
        // 止まっている間に終わったタイマーの休憩が、まだ続いているはずなら始める
        let missedBreaks = missed.compactMap { breakTimer(after: $0) }.filter { $0.endDate > now }
        Log.timer.debug("restored \(self.timers.count, privacy: .public) of \(saved.count, privacy: .public) timers")
        save()
        removeOldFinished()
        defer { missedBreaks.forEach(add) }
        guard !timers.isEmpty else { return }
        // 予約した通知は落ちても残るが、念のため同じ ID で予約し直す(同じ ID なら置き換わる)
        timers.forEach { notifications.schedule($0) }
        startTicking()
        updateSleepPrevention()
        self.now = now
    }

    private func startTicking() {
        guard ticker == nil else { return }
        // 秒の切り替わりを取りこぼさないよう、1 秒より短い間隔で見る。
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    /// 時刻を読み直して、終わったタイマーを片付ける(テストからも呼ぶ)
    func tick() {
        now = clock()
        let ended = timers.filter { $0.endDate <= now }
        if !ended.isEmpty {
            timers.removeAll { $0.endDate <= now }
            finished.append(contentsOf: ended.filter { !$0.isBreak })
            recentlyEnded = Array((recentlyEnded + ended).suffix(20))
            save()
            // 休憩は、終わったあとのカウントダウン(FinishPrompt)が済んでから startBreak で始める
            ended.forEach { onFinish?($0) }
            updateSleepPrevention()
        }
        if timers.isEmpty {
            ticker?.invalidate()
            ticker = nil
        }
        onChange?()
    }

    /// 終わったタイマーに続ける休憩。start(省けば終わった時刻)から数える。設定がオフか、休憩のあとなら nil
    private func breakTimer(after timer: RunningTimer, from start: Date? = nil) -> RunningTimer? {
        let prefs = preferences
        guard prefs.activeBreakEnabled, !timer.isBreak else { return nil }
        let seconds = prefs.breakSeconds
        return RunningTimer(
            number: 0,
            duration: seconds,
            endDate: (start ?? timer.endDate).addingTimeInterval(TimeInterval(seconds)),
            isBreak: true,
            followsID: timer.id
        )
    }

    /// 画面をオフにしない設定が変わったら、スリープの止め方を変える
    func refreshSleepPrevention() {
        if let activity = sleepActivity {
            ProcessInfo.processInfo.endActivity(activity)
            sleepActivity = nil
        }
        updateSleepPrevention()
    }

    /// タイマーが動いている間は Mac 本体をスリープさせない。画面は設定に従う。
    private func updateSleepPrevention() {
        if timers.isEmpty {
            if let activity = sleepActivity {
                ProcessInfo.processInfo.endActivity(activity)
                sleepActivity = nil
            }
        } else if sleepActivity == nil {
            sleepActivity = ProcessInfo.processInfo.beginActivity(
                options: preferences.keepDisplayOn
                    ? [.idleSystemSleepDisabled, .idleDisplaySleepDisabled]
                    : [.idleSystemSleepDisabled],
                reason: "Timer running"
            )
        }
    }
}
