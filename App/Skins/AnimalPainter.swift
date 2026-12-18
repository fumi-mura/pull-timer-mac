import AppKit

/// 動物スキンのメニューバー(描き方は `StatusIcon+Animal`)。
/// 待機中: 器の縁の中に座った動物。
/// 走っている間: 水はスキンなしと同じ(波ありの水面が上から下がる)。動物はカプセルの左端の場所で、水に重なって走る。
/// 残りが減るほど速く走る(`AnimalRunner.speed`)。
/// 終わったとき: 水のスキンと同じ流れ(座って縮み、ふくらんで弾け、次の表示がぷるんと出る)。
/// 休憩を待つ間は、座った動物のまわりに水が満ちていき、数字が数える
final class AnimalPainter: SkinPainter {
    let animal: Animal
    private let runner = AnimalRunner()
    /// 引っ張って戻ってきてから、丸の所からカプセルの走る所へ移る間(移り始めた時刻と、画像の絵のずれ)
    private var landing: (start: Date, offset: CGFloat)?

    init(animal: Animal) {
        self.animal = animal
    }

    var animatesWhileRunning: Bool { true }
    var hidesWhileCarried: Bool { true }

    func didFinish(text: String?) { runner.finish(animal, text: text) }
    func pause() {
        runner.pause()
        landing = nil
    }

    func land(offset: CGFloat, starting: Bool, at now: Date) {
        if starting {
            runner.resume(at: now)
        } else {
            runner.unroll(from: animal.sit, at: now)
        }
        landing = (now, offset)
    }
    func revealKeep(style: StatusIcon.Style) -> CGFloat? { StatusIcon.animalRevealKeep(animal, style: style) }

    func size(for running: StatusIcon.Running, style: StatusIcon.Style) -> NSSize {
        StatusIcon.animalSize(animal, for: running, style: style)
    }

    func image(for phase: IconPhase, frame: IconFrame) -> NSImage {
        let style = frame.style
        if case .running(let running) = phase {
            // 座っていたあとは、かがんでから走り直す(`AnimalRunner`)
            let speed = frame.front.map { AnimalRunner.speed(remaining: $0.remaining, duration: $0.duration) } ?? 0
            let pose = runner.pose(animal, at: frame.now, speed: speed, reduceMotion: frame.reduceMotion)
            return StatusIcon.animalRunning(animal, running, pose: pose, wave: frame.wave, seat: seat(frame), style: style)
        }
        pause()
        switch phase {
        case .countdown(let t, let next):
            // 水のスキンと同じく、弾け終わったところから小さくぷるんと出る
            let image = countdown(at: t, next: next, wave: frame.wave, animated: !frame.reduceMotion, style: style)
            return frame.reduceMotion ? image : StatusIcon.popIn(image, at: t)
        case .finishing(let t, let width, _, let next):
            if t < StatusIcon.finishBurstEnd {
                let nextWidth: CGFloat
                switch next {
                case .countdown(let running): nextWidth = countdownWidth(next: running, style: style)
                case .running(let running): nextWidth = size(for: running, style: style).width
                case .idle: nextWidth = style.diameter
                }
                return StatusIcon.animalFinishing(
                    animal, at: t, width: width, next: nextWidth,
                    stopPose: runner.stop?.pose ?? animal.sit, text: runner.stop?.text, style: style, pop: frame.pop
                )
            }
            // 弾けたあと、次の表示がぷるんと出る
            let image: NSImage
            switch next {
            case .countdown(let running): image = countdown(at: 0, next: running, wave: .still, animated: false, style: style)
            case .running(let running):
                image = StatusIcon.animalRunning(animal, running, pose: animal.sit, style: style)
            case .idle: image = StatusIcon.animalIdle(animal, style: style)
            }
            return StatusIcon.popIn(image, at: t - StatusIcon.finishBurstEnd)
        case .running, .idle:
            return StatusIcon.animalIdle(animal, style: style)
        }
    }

    /// 戻ってきてすぐは、丸の所(待機中の丸と同じ所と大きさ)から、カプセルが開く間にカプセルの走る所へ移る
    private func seat(_ frame: IconFrame) -> StatusIcon.AnimalSeat? {
        guard let landing, !frame.reduceMotion else { return nil }
        let t = frame.now.timeIntervalSince(landing.start) / StatusItemController.growDuration
        guard t < 1 else {
            self.landing = nil
            return nil
        }
        return StatusIcon.AnimalSeat(ringX: frame.style.diameter / 2 - landing.offset, progress: Easing.smooth(CGFloat(max(0, t))))
    }

    /// 休憩までのカウントダウン: 座った動物のまわりに水が満ちていき(水のスキンと同じく波を立てて)、数字が数える。
    /// 最後に数え終わったあとの文字へ入れ替える
    private func countdown(at t: TimeInterval, next: StatusIcon.Running, wave: StatusIcon.Wave, animated: Bool,
                           style: StatusIcon.Style) -> NSImage {
        let total = FinishPromptController.breakCountdown
        let text = t > Double(total) - 0.35 ? next.text : "\(max(1, total - Int(t)))"
        var wave = wave
        wave.pour = Easing.smooth(CGFloat(t / max(0.1, Double(total) - 0.35)))
        if animated { wave.amplitude = max(wave.amplitude, 0.8) }
        return StatusIcon.animalRunning(
            animal,
            StatusIcon.Running(text: text, level: 1, layers: 1),
            pose: animal.sit, wave: wave,
            width: countdownWidth(next: next, style: style), style: style
        )
    }

    /// 休憩までのカウントダウンの器の幅。数える数字(10 から)でも、数え終わったあとの表示でも変わらない幅
    func countdownWidth(next: StatusIcon.Running, style: StatusIcon.Style) -> CGFloat {
        let count = StatusIcon.Running(text: "\(FinishPromptController.breakCountdown)", level: 1, layers: 1)
        return max(size(for: next, style: style).width, size(for: count, style: style).width)
    }
}
