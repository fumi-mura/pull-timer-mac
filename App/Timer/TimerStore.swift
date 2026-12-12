import Foundation
import Observation

struct RunningTimer: Identifiable, Equatable {
    let id = UUID()
    var name: String
    let duration: Int
    let endDate: Date
}

/// 動いているタイマーの一覧。残り時間は終了時刻から計算する。
@Observable
final class TimerStore {
    private(set) var timers: [RunningTimer] = []
    private(set) var now = Date()

    /// 表示の更新(メニューバー)に使う。
    var onChange: (() -> Void)?
    var onFinish: ((RunningTimer) -> Void)?

    private var ticker: Timer?
    private var sleepActivity: NSObjectProtocol?

    var soonest: RunningTimer? { timers.min { $0.endDate < $1.endDate } }

    func remaining(_ timer: RunningTimer) -> Int {
        max(0, Int(timer.endDate.timeIntervalSince(now).rounded(.up)))
    }

    func start(seconds: Int) {
        let timer = RunningTimer(
            name: nextName(),
            duration: seconds,
            endDate: Date().addingTimeInterval(TimeInterval(seconds))
        )
        timers.append(timer)
        NotificationScheduler.shared.schedule(timer)
        startTicking()
        updateSleepPrevention()
        tick()
    }

    func cancel(_ id: UUID) {
        timers.removeAll { $0.id == id }
        NotificationScheduler.shared.cancel(id)
        updateSleepPrevention()
        tick()
    }

    /// 「タイマー1」「タイマー2」… 空いている一番小さい番号を使う。
    private func nextName() -> String {
        let used = Set(timers.compactMap { Int($0.name.replacingOccurrences(of: "タイマー", with: "")) })
        var n = 1
        while used.contains(n) { n += 1 }
        return "タイマー\(n)"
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
