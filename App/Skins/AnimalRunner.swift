import CoreGraphics
import Foundation

/// 動物スキンの、メニューバーで走る動きの進み具合。
/// 描くたびに、経った時間と速さの分だけ走る形を進める。座っていたあと(待機中・終わったとき・休憩までのカウントダウン・
/// 引っ張られている間)に走り出すときは、座った形からかがんで、少しずつ速くなる。
/// 引っ張って離し、かがんで器に入ったあとは、そのかがんだ形から走り出す。
final class AnimalRunner {
    /// 座った形からかがむまでの時間と、そこから決まった速さになるまでの時間(秒)
    static let crouch: TimeInterval = 0.22
    static let ramp: TimeInterval = 0.5

    /// 1 秒に進む形の数。残りが減るほど速い:
    /// 半分までは 8、そこから「残り 1 割か 1 分の短いほう」で 14 まで速くなり、最後の 10 秒は 1.5 秒かけて全力(22)へ上げる。
    /// 長いタイマーでも急ぐのは最後の 1 分だけにし(1 割だと 100 分のタイマーで 10 分も急ぐ)、全力へは跳ばずに上げる
    static func speed(remaining: TimeInterval, duration: Int) -> CGFloat {
        let total = TimeInterval(max(duration, 0))
        func cruise(_ r: TimeInterval) -> CGFloat {
            let half = total / 2, fast = min(total * 0.1, 60)
            if r >= half { return 8 }
            if r <= fast { return 14 }
            return 8 + CGFloat((half - r) / (half - fast)) * 6
        }
        guard remaining < sprint else { return cruise(remaining) }
        let from = cruise(sprint)
        return from + (22 - from) * Easing.smooth(CGFloat(min(1, (sprint - remaining) / sprintRamp)))
    }

    /// 全力で走り出す残りの秒と、全力になるまでの秒
    static let sprint: TimeInterval = 10
    static let sprintRamp: TimeInterval = 1.5

    /// 走りの進み具合(形の番号。1 つ進むと次の形)と、最後に進めた時刻
    private var phase: CGFloat = 0
    private var tick: Date?
    /// 走り始めた時刻(かがむ所から)
    private var start: Date = .distantPast
    /// かがむ前の形(nil なら座った形)
    private var from: Animal.Pose?
    /// 次に描くとき、走りの形をかがんだ形の番号から数え始める(`unroll` のあと)
    private var startsCrouched = false
    /// 前に描いたとき走っていたか
    private var running = false
    /// 終わったとき止まった形と、そのとき出ていた文字。ここから座り、文字は消えていく
    private(set) var stop: (pose: Animal.Pose, text: String?)?

    /// 走っていないもの(座った形や、引っ張られている動物)を描いた。次に走るときは、かがむ所から始める
    func pause() {
        running = false
        from = nil
    }

    /// 引っ張った動物が器に入り、メニューバーに戻ってきた: 今から、その形(タイマーが始まるならかがんだ形)から走り出す
    func unroll(from pose: Animal.Pose, at now: Date = Date()) {
        running = true
        start = now
        tick = nil
        from = pose
        startsCrouched = true
    }

    /// 引っ張った動物がかがんで器に入り、メニューバーに戻ってきた: 道を駆け上がってきた勢いのまま、かがんだ形から
    /// すぐに決まった速さで走る(かがむ間も、速さを上げる間も置かない。止まって見えるため)
    func resume(at now: Date = Date()) {
        running = true
        start = now.addingTimeInterval(-(Self.crouch + Self.ramp))
        tick = nil
        from = nil
        startsCrouched = true
    }

    /// 終わったとき: 止まった形と出ていた文字を覚える
    func finish(_ animal: Animal, text: String?) {
        stop = (animal.runPose(phase: phase), text)
        running = false
    }

    /// 今の走りの形。speed は 1 秒に進む形の数
    func pose(_ animal: Animal, at now: Date, speed: CGFloat, reduceMotion: Bool) -> Animal.Pose {
        if !running {
            running = true
            start = now
            phase = animal.crouchIndex
            tick = nil
        }
        if startsCrouched {
            startsCrouched = false
            phase = animal.crouchIndex
        }
        // 視差効果を減らすなら、走る形のまま止めておく
        guard !reduceMotion else { return animal.runPose(phase: animal.crouchIndex + 1) }
        let sinceStart = now.timeIntervalSince(start)
        if sinceStart < Self.crouch {
            let u = Easing.smooth(CGFloat(sinceStart / Self.crouch))
            return Animal.Pose.mix(from ?? animal.sit, animal.runPose(phase: animal.crouchIndex), u)
        }
        let dt = min(0.1, max(0, now.timeIntervalSince(tick ?? now)))
        tick = now
        let ramp = CGFloat(min(1, (sinceStart - Self.crouch) / Self.ramp))
        phase += speed * ramp * CGFloat(dt)
        return animal.runPose(phase: phase)
    }
}
