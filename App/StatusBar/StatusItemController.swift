import AppKit
import SwiftUI
import os

/// メニューバーの水玉アイコン。
/// 押したまま引っ張るとタイマーを設定、クリックで調整パネル、右クリックでメニュー。
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: TimerStore
    private let drag: DragController
    private var tuningWindow: NSWindow?

    private var mouseDownLocation: NSPoint = .zero
    private var isDragging = false
    private var trackingTimer: Timer?
    private var loggedFirstTick = false

    init(store: TimerStore) {
        self.store = store
        self.drag = DragController(store: store)
        super.init()
        if let button = statusItem.button {
            button.image = StatusIcon.image
            button.imagePosition = .imageLeading
            let catcher = MouseCatcherView(frame: button.bounds)
            catcher.autoresizingMask = [.width, .height]
            catcher.delegate = self
            button.addSubview(catcher)
        }
        store.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    private func refresh() {
        guard let button = statusItem.button else { return }
        guard let timer = store.soonest else {
            button.attributedTitle = NSAttributedString(string: "")
            button.alphaValue = 1
            return
        }
        let remaining = store.remaining(timer)
        var text = " " + TimeFormat.duration(remaining)
        if store.timers.count > 1 { text += " +\(store.timers.count - 1)" }
        button.attributedTitle = NSAttributedString(string: text, attributes: [.font: Fonts.menuBar])
        // 残りが減るほど薄くする(100% → 45%)
        let ratio = timer.duration > 0 ? Double(remaining) / Double(timer.duration) : 0
        button.alphaValue = 0.45 + 0.55 * ratio
    }

    /// アイコンの画面上の位置と、それがある画面。
    /// メニューバーのウインドウが screen を返さないことがあるので、そのときは位置から探す。
    private var anchor: (rect: NSRect, screen: NSScreen)? {
        guard let button = statusItem.button, let window = button.window else {
            Log.drag.error("anchor: no button window")
            return nil
        }
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let screen = window.screen
            ?? NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(center) }
            ?? NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(mouseDownLocation) }
            ?? NSScreen.main
        guard let screen else {
            Log.drag.error("anchor: no screen for \(rect.debugDescription, privacy: .public)")
            return nil
        }
        if window.screen == nil {
            Log.drag.debug("anchor: window.screen is nil, using \(screen.frame.debugDescription, privacy: .public)")
        }
        return (rect, screen)
    }

    private func toggleTuningPanel() {
        if let window = tuningWindow, window.isVisible {
            window.orderOut(nil)
        } else {
            showTuningPanel()
        }
    }

    @objc private func showTuningPanel() {
        let window = tuningWindow ?? {
            let w = NSWindow(contentViewController: NSHostingController(rootView: TuningPanelView(tuning: .shared)))
            w.title = "調整"
            w.styleMask = [.titled, .closable]
            w.level = .floating
            w.isReleasedWhenClosed = false
            w.center()
            return w
        }()
        tuningWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func showMenu() {
        guard let button = statusItem.button else { return }
        let menu = NSMenu()
        for timer in store.timers.sorted(by: { $0.endDate < $1.endDate }) {
            let title = "\(timer.name)  \(TimeFormat.duration(store.remaining(timer)))  をキャンセル"
            let item = NSMenuItem(title: title, action: #selector(cancelTimer(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = timer.id
            menu.addItem(item)
        }
        if !store.timers.isEmpty { menu.addItem(.separator()) }
        let tuning = NSMenuItem(title: "調整パネル", action: #selector(showTuningPanel), keyEquivalent: "")
        tuning.target = self
        menu.addItem(tuning)
        let quit = NSMenuItem(title: "終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        _ = menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func cancelTimer(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { store.cancel(id) }
    }
}

extension StatusItemController: MouseCatcherDelegate {
    func catcherMouseDown(_ event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showMenu()
            return
        }
        Log.drag.debug("mouseDown")
        mouseDownLocation = NSEvent.mouseLocation
        isDragging = false
        statusItem.button?.highlight(true)
        startTracking()
    }

    func catcherMouseDragged(_ event: NSEvent) {
        trackMouse()
    }

    /// macOS 27 ではボタンを押したままでも mouseDown の直後に mouseUp が届くので、
    /// これでは終わらせず、ボタンの実際の状態(startTracking の監視)で判断する。
    func catcherMouseUp(_ event: NSEvent) {
        Log.drag.debug("mouseUp event (pressed buttons: \(NSEvent.pressedMouseButtons, privacy: .public))")
    }

    func catcherRightMouseDown(_ event: NSEvent) {
        showMenu()
    }

    /// ドラッグのイベントがメニューバーのウインドウに届かない環境があるため、
    /// 押している間はマウスの位置とボタンの状態を毎フレーム読みに行く。
    private func startTracking() {
        trackingTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            if NSEvent.pressedMouseButtons & 1 == 0 {
                self.finishTracking()
            } else {
                self.trackMouse()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        trackingTimer = timer
        loggedFirstTick = false
    }

    private func trackMouse() {
        guard trackingTimer != nil else { return }
        let location = NSEvent.mouseLocation
        if !loggedFirstTick {
            loggedFirstTick = true
            Log.drag.debug("tracking: first tick at \(location.debugDescription, privacy: .public), down at \(self.mouseDownLocation.debugDescription, privacy: .public), pressed buttons: \(NSEvent.pressedMouseButtons, privacy: .public)")
        }
        if !isDragging,
           hypot(location.x - mouseDownLocation.x, location.y - mouseDownLocation.y) > 4,
           let anchor {
            isDragging = true
            Log.drag.debug("begin drag at \(anchor.rect.debugDescription, privacy: .public) on \(anchor.screen.frame.debugDescription, privacy: .public)")
            drag.begin(anchor: anchor.rect, screen: anchor.screen)
        }
        if isDragging { drag.update(mouse: location) }
    }

    /// ボタンが離されたのを監視で見つけたときに一度だけ呼ばれる。
    private func finishTracking() {
        guard trackingTimer != nil else { return }
        trackMouse()
        trackingTimer?.invalidate()
        trackingTimer = nil
        statusItem.button?.highlight(false)
        if isDragging {
            isDragging = false
            Log.drag.debug("end drag")
            drag.end()
        } else {
            Log.drag.debug("click (moved less than 4pt)")
            toggleTuningPanel()
        }
    }
}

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
    override func mouseDown(with event: NSEvent) { delegate?.catcherMouseDown(event) }
    override func mouseDragged(with event: NSEvent) { delegate?.catcherMouseDragged(event) }
    override func mouseUp(with event: NSEvent) { delegate?.catcherMouseUp(event) }
    override func rightMouseDown(with event: NSEvent) { delegate?.catcherRightMouseDown(event) }
}

/// メニューバーの水玉。システムがライト・ダークに合わせて色を付けるテンプレート画像。
enum StatusIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 2.5, dy: 2.5)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
