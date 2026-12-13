import AppKit

protocol MouseCatcherDelegate: AnyObject {
    func catcherMouseDown(_ event: NSEvent)
    func catcherMouseDragged(_ event: NSEvent)
    func catcherMouseUp(_ event: NSEvent)
    func catcherRightMouseDown(_ event: NSEvent)
}

/// ステータスボタンの上に重ねる透明なビュー。マウスを直接受け取り、
/// ボタン標準のクリック処理(独自のイベントループ)に入らないようにする。
/// こうするとドラッグ中も通常のランループが回り、水玉のアニメーションが止まらない。
final class MouseCatcherView: NSView {
    weak var delegate: MouseCatcherDelegate?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // VoiceOver には下のボタンだけを見せる
    override func isAccessibilityElement() -> Bool { false }
    override func mouseDown(with event: NSEvent) { delegate?.catcherMouseDown(event) }
    override func mouseDragged(with event: NSEvent) { delegate?.catcherMouseDragged(event) }
    override func mouseUp(with event: NSEvent) { delegate?.catcherMouseUp(event) }
    override func rightMouseDown(with event: NSEvent) { delegate?.catcherRightMouseDown(event) }
}
