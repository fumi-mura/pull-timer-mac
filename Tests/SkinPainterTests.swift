import XCTest
@testable import PullTimerMac

final class SkinPainterTests: XCTestCase {
    private let style = StatusIcon.Style(diameter: 18, fontSize: 12, dark: true, whiteRim: true)
    private let running = StatusIcon.Running(text: "4:59", level: 0.8, layers: 1)

    private func frame(_ now: Date = Date(timeIntervalSinceReferenceDate: 0)) -> IconFrame {
        IconFrame(now: now, style: style, wave: .still, reduceMotion: false, pop: 1, front: (299, 300))
    }

    func testEachSkinHasItsPainter() {
        XCTAssertTrue(Skin.none.makePainter() is WaterPainter)
        XCTAssertTrue(Skin.cat.makePainter() is AnimalPainter)
    }

    /// 動いている間の絵は、始めるときに取っておく幅と同じ幅
    func testRunningImageMatchesReservedSize() {
        for skin in Skin.allCases {
            let painter = skin.makePainter()
            let image = painter.image(for: .running(running), frame: frame())
            XCTAssertEqual(image.size.width, painter.size(for: running, style: style).width, accuracy: 0.5, "\(skin)")
        }
    }

    /// 弾けている間は、今の幅と次の幅の広い方のまま(メニューバーの項目を伸び縮みさせない)
    func testAnimalFinishKeepsTheWiderWidth() {
        let painter = AnimalPainter(animal: .cat)
        let width = painter.size(for: running, style: style).width
        painter.didFinish(text: running.text)
        for t in stride(from: 0.0, to: StatusIcon.finishBurstEnd, by: 0.1) {
            let image = painter.image(for: .finishing(t: t, width: width, level: 0, next: .idle), frame: frame())
            XCTAssertEqual(image.size.width, width, accuracy: 0.5, "t = \(t)")
        }
    }

    /// カウントダウンの器は、数える間も数え終わったあとも同じ幅
    func testAnimalCountdownWidthIsSteady() {
        let painter = AnimalPainter(animal: .cat)
        let widths = stride(from: 0.0, to: Double(FinishPromptController.breakCountdown), by: 0.5).map {
            painter.image(for: .countdown(t: $0, next: running), frame: IconFrame(
                now: Date(), style: style, wave: .still, reduceMotion: true, pop: 1, front: nil
            )).size.width
        }
        XCTAssertEqual(Set(widths.map { ($0 * 2).rounded() }).count, 1)
    }
}
