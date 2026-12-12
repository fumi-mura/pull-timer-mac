import AppKit
import Observation

struct RunningTimer: Identifiable, Equatable, Codable {
    var id = UUID()
    /// 「タイマー1」の 1。名前は表示する言語で作る
    var number: Int
    let duration: Int
    let endDate: Date

    var name: String { String(localized: "Timer \(number)") }
}

/// 動いているタイマーの一覧。残り時間は終了時刻から計算する。
/// アプリが落ちても戻せるよう、増えたり減ったりするたびに保存し、次に起動したときに読み込む。
@Observable
final class TimerStore {
    private(set) var timers: [RunningTimer] = []
    private(set) var now = Date()

    @ObservationIgnored private let defaults: UserDefaults
    private static let savedKey = "runningTimers"

    /// 表示の更新(メニューバー)に使う。
    var onChange: (() -> Void)?
    var onFinish: ((RunningTimer) -> Void)?

    private var ticker: Timer?
    private var sleepActivity: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        restore()
    }

    var soonest: RunningTimer? { timers.min { $0.endDate < $1.endDate } }

    func remaining(_ timer: RunningTimer) -> Int {
        max(0, Int(timer.endDate.timeIntervalSince(now).rounded(.up)))
    }

    func start(seconds: Int) {
        let timer = RunningTimer(
            number: nextNumber(),
            duration: seconds,
            endDate: Date().addingTimeInterval(TimeInterval(seconds))
        )
        timers.append(timer)
        save()
        NotificationScheduler.shared.schedule(timer)
        startTicking()
        updateSleepPrevention()
        tick()
        announce(String(localized: "\(timer.name) started, \(TimeFormat.spoken(seconds))"))
    }

    func cancel(_ id: UUID) {
        guard let timer = timers.first(where: { $0.id == id }) else { return }
        timers.removeAll { $0.id == id }
        save()
        NotificationScheduler.shared.cancel(id)
        updateSleepPrevention()
        tick()
        announce(String(localized: "\(timer.name) canceled"))
    }

    /// 「タイマー1」「タイマー2」… 空いている一番小さい番号を使う。
    private func nextNumber() -> Int {
        let used = Set(timers.map(\.number))
        var n = 1
        while used.contains(n) { n += 1 }
        return n
    }

    // MARK: - 保存と復元

    private func save() {
        if timers.isEmpty {
            defaults.removeObject(forKey: Self.savedKey)
        } else if let data = try? JSONEncoder().encode(timers) {
            defaults.set(data, forKey: Self.savedKey)
        }
    }

    /// 前回動いていたタイマーを戻す。止まっている間に終わったものは、OS が通知を出しているので捨てる。
    private func restore() {
        guard let data = defaults.data(forKey: Self.savedKey),
              let saved = try? JSONDecoder().decode([RunningTimer].self, from: data) else { return }
        let now = Date()
        timers = saved.filter { $0.endDate > now }
        Log.timer.debug("restored \(self.timers.count, privacy: .public) of \(saved.count, privacy: .public) timers")
        save()
        guard !timers.isEmpty else { return }
        // 予約した通知は落ちても残るが、念のため同じ ID で予約し直す(同じ ID なら置き換わる)
        timers.forEach { NotificationScheduler.shared.schedule($0) }
        startTicking()
        updateSleepPrevention()
        self.now = now
    }

    /// VoiceOver に知らせる
    private func announce(_ text: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    private func startTicking() {
        guard ticker == nil else { return }
        // 秒の切り替わりを取りこぼさないよう、1 秒より短い間隔で見る。
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func tick() {
        now = Date()
        let finished = timers.filter { $0.endDate <= now }
        if !finished.isEmpty {
            timers.removeAll { $0.endDate <= now }
            save()
            finished.forEach { onFinish?($0) }
            updateSleepPrevention()
        }
        if timers.isEmpty {
            ticker?.invalidate()
            ticker = nil
        }
        onChange?()
    }

    /// タイマーが動いている間は Mac 本体も画面もスリープさせない。
    private func updateSleepPrevention() {
        if timers.isEmpty {
            if let activity = sleepActivity {
                ProcessInfo.processInfo.endActivity(activity)
                sleepActivity = nil
            }
        } else if sleepActivity == nil {
            sleepActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleSystemSleepDisabled, .idleDisplaySleepDisabled],
                reason: "Timer running"
            )
        }
    }
}
