import AppKit

/// 動物スキンのメニューバー(描き方は `StatusIcon+Animal`)。
/// 待機中: 器の縁の中に座った動物。
/// 走っている間: カプセルの左端の場所でその場で走り、右に残った水が残り時間(動物の側から減る)。
/// 残りが減るほど速く走る(`AnimalRunner.speed`)。
/// 終わったとき: 水のスキンと同じ流れ(座って縮み、ふくらんで弾け、次の表示がぷるんと出る)。
/// 休憩を待つ間は、座った動物の右に水が満ちていき、数字が数える
final class AnimalPainter: SkinPainter {
    let animal: Animal
    private let runner = AnimalRunner()

    init(animal: Animal) {
        self.animal = animal
    }

    var animatesWhileRunning: Bool { true }
    var hidesWhileCarried: Bool { true }

    func didFinish(text: String?) { runner.finish(animal, text: text) }
    func pause() { runner.pause() }

    func size(for running: StatusIcon.Running, style: StatusIcon.Style) -> NSSize {
        StatusIcon.animalSize(animal, for: running, style: style)
    }

    func image(for phase: IconPhase, frame: IconFrame) -> NSImage {
        let style = frame.style
        if case .running(let running) = phase {
            // 座っていたあとは、かがんでから走り直す(`AnimalRunner`)
            let speed = frame.front.map { AnimalRunner.speed(remaining: $0.remaining, duration: $0.duration) } ?? 0
            let pose = runner.pose(animal, at: frame.now, speed: speed, reduceMotion: frame.reduceMotion)
            return StatusIcon.animalRunning(animal, running, progress: 1 - running.level, pose: pose,
                                            pour: frame.wave.pour, style: style)
        }
        runner.pause()
        switch phase {
        case .countdown(let t, let next):
            // 水のスキンと同じく、弾け終わったところから小さくぷるんと出る
            let image = countdown(at: t, next: next, style: style)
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
            case .countdown(let running): image = countdown(at: 0, next: running, style: style)
            case .running(let running):
                image = StatusIcon.animalRunning(animal, running, progress: 1 - running.level, pose: animal.sit, style: style)
            case .idle: image = StatusIcon.animalIdle(animal, style: style)
            }
            return StatusIcon.popIn(image, at: t - StatusIcon.finishBurstEnd)
        case .running, .idle:
            return StatusIcon.animalIdle(animal, style: style)
        }
    }

    /// 休憩までのカウントダウン: 座った動物の右に水が満ちていき、数字が数える。最後に数え終わったあとの文字へ入れ替える
    private func countdown(at t: TimeInterval, next: StatusIcon.Running, style: StatusIcon.Style) -> NSImage {
        let total = FinishPromptController.breakCountdown
        let text = t > Double(total) - 0.35 ? next.text : "\(max(1, total - Int(t)))"
        return StatusIcon.animalRunning(
            animal,
            StatusIcon.Running(text: text, level: 1, layers: 1),
            progress: 0, pose: animal.sit, pour: Easing.smooth(CGFloat(t / max(0.1, Double(total) - 0.35))),
            width: countdownWidth(next: next, style: style), style: style
        )
    }

    /// 休憩までのカウントダウンの器の幅。数える数字(10 から)でも、数え終わったあとの表示でも変わらない幅
    func countdownWidth(next: StatusIcon.Running, style: StatusIcon.Style) -> CGFloat {
        let count = StatusIcon.Running(text: "\(FinishPromptController.breakCountdown)", level: 1, layers: 1)
        return max(size(for: next, style: style).width, size(for: count, style: style).width)
    }
}
