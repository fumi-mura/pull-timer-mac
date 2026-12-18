import AppKit

/// メニューバーの絵の描き方。スキンごとに 1 つ。
/// 何を出すか(`IconPhase`)はどのスキンでも同じで、それをどう描くかだけがスキンごとに違う。
/// スキンを足すときは、これに合わせた描き方を作り、`Skin.makePainter()` で返す。
protocol SkinPainter: AnyObject {
    /// 今の状態の絵
    func image(for phase: IconPhase, frame: IconFrame) -> NSImage
    /// 動いているタイマーの絵の大きさ。始めるときに、離した時点でこの幅を取っておく
    func size(for running: StatusIcon.Running, style: StatusIcon.Style) -> NSSize
    /// 動いている間、いつも描き直し続けるか(走る動物など)
    var animatesWhileRunning: Bool { get }
    /// 動いている間に引っ張ったとき、メニューバーの絵を隠すか(動物はつまんで運ぶので隠す)
    var hidesWhileCarried: Bool { get }
    /// タイマーが終わった。text はそのとき出ていた文字
    func didFinish(text: String?)
    /// 引っ張られて止まった。戻ったら動き始めからやり直す
    func pause()
    /// 引っ張って離し、タイマーが始まって戻ってきた(動物)。器の中で待つ形(starting ならかがんだ形)から、
    /// カプセルの走る所へ移って走り出す。offset はメニューバーの画像の絵のずれ(`DragModel.letGo` の landing)
    func land(offset: CGFloat, starting: Bool, at now: Date)
    /// 待機中の丸から開くときの `StatusIcon.revealed` の keep(nil なら真ん中から開く)
    func revealKeep(style: StatusIcon.Style) -> CGFloat?
}

extension SkinPainter {
    var animatesWhileRunning: Bool { false }
    var hidesWhileCarried: Bool { false }
    func didFinish(text: String?) {}
    func pause() {}
    func land(offset: CGFloat, starting: Bool, at now: Date) {}
    func revealKeep(style: StatusIcon.Style) -> CGFloat? { nil }
}

/// 描くたびに渡す、その時の様子
struct IconFrame {
    var now: Date
    var style: StatusIcon.Style
    /// 水面の動き(視差効果を減らすなら止まった水面)
    var wave: StatusIcon.Wave
    var reduceMotion: Bool
    /// 弾ける大きさ(1 が標準)
    var pop: CGFloat
    /// 一番早く終わるタイマーの残りと長さ(秒)
    var front: (remaining: TimeInterval, duration: Int)?
}

extension Skin {
    func makePainter() -> SkinPainter {
        animal.map(AnimalPainter.init) ?? WaterPainter()
    }
}

/// スキンなし: 水の丸とカプセル
final class WaterPainter: SkinPainter {
    func image(for phase: IconPhase, frame: IconFrame) -> NSImage {
        switch phase {
        case .countdown(let t, let next):
            return StatusIcon.countdown(
                elapsed: t,
                total: FinishPromptController.breakCountdown,
                next: next,
                wave: frame.wave,
                style: frame.style,
                animated: !frame.reduceMotion
            )
        case .finishing(let t, let width, let level, let next):
            return StatusIcon.finishing(
                at: t, width: width, startLevel: level, remaining: next.capsule,
                wave: frame.wave, style: frame.style, pop: frame.pop
            )
        case .running(let running):
            return StatusIcon.running(running, wave: frame.wave, style: frame.style)
        case .idle:
            return StatusIcon.idle(frame.style)
        }
    }

    func size(for running: StatusIcon.Running, style: StatusIcon.Style) -> NSSize {
        StatusIcon.size(for: running, style: style)
    }
}
