import AppKit
import Carbon.HIToolbox
import SwiftUI

/// アイコンを押すと出るメニュー。
///
/// 標準のメニュー(NSMenu)の中の入力欄はキー入力を受け取れないので、タイマーの名前をその場で変えられるよう、
/// メニューと同じ見た目の小さなパネルで作る。アイコンの真下に、アイコンが中央に来るように出し、
/// 外を押すか Esc で閉じる。アプリを前面に出さずに(ほかのアプリの作業を邪魔せずに)入力を受け取る。
final class MenuPanelController {
    struct Actions {
        var cancel: (UUID) -> Void
        var restart: (UUID) -> Void
        var remove: (UUID) -> Void
        var rename: (UUID, String) -> Void
        var start: (Int) -> Void
        var openSettings: () -> Void
        var openNotificationSettings: () -> Void
        var quit: () -> Void
        /// 閉じるだけ(パネルの側で入れる)
        var close: () -> Void = {}
    }

    private var panel: KeyPanel?
    private var hosting: NSHostingView<MenuPanelView>?
    private let monitors = EventMonitors()
    /// 分の入力欄と、矢印キーで選んでいる長さ
    private var keyboard = MenuKeyboard()
    private var actions: Actions?
    /// パネルの上端の中央(画面座標)。大きさが変わっても、ここを基準に置き直す
    private var anchorTop = NSPoint.zero
    private var screen: NSScreen?

    var isShown: Bool { panel?.isVisible == true }
    /// 最後に閉じた時刻。アイコンを押して閉じたとき、その同じクリックで開き直さないために使う
    private(set) var closedAt = Date.distantPast

    func show(store: TimerStore, notificationsAllowed: Bool, actions: Actions, below rect: NSRect, on screen: NSScreen) {
        close()
        // 長さの欄で英字に切り替えるので、閉じたら戻せるよう、開く前の入力(日本語など)を覚えておく
        inputSourceBeforeOpen = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        // 押したらパネルを閉じてから実行する(名前の変更とキャンセルは開いたまま)
        var wrapped = actions
        wrapped.restart = { [weak self] id in self?.close(); actions.restart(id) }
        wrapped.start = { [weak self] seconds in self?.close(); actions.start(seconds) }
        wrapped.openSettings = { [weak self] in self?.close(); actions.openSettings() }
        wrapped.openNotificationSettings = { [weak self] in self?.close(); actions.openNotificationSettings() }
        wrapped.quit = { [weak self] in self?.close(); actions.quit() }
        wrapped.close = { [weak self] in self?.close() }
        keyboard = MenuKeyboard()
        keyboard.onMinutesFocus = { [weak self] focused in self?.limitToRomanInput(focused) }
        self.actions = wrapped
        let view = MenuPanelView(store: store, notificationsAllowed: notificationsAllowed, actions: wrapped, keyboard: keyboard)

        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        let panel = MenuChrome.makePanel(content: hosting)

        self.panel = panel
        self.hosting = hosting
        self.screen = screen
        anchorTop = NSPoint(x: rect.midX, y: rect.minY - 4)
        fit()
        panel.makeKeyAndOrderFront(nil)
        installMonitors()
    }

    /// 通知の許可が変わっていたら(設定アプリで変えたあとなど)、「通知を許可」の行を出し入れする
    func update(notificationsAllowed: Bool) {
        guard let hosting, hosting.rootView.notificationsAllowed != notificationsAllowed else { return }
        hosting.rootView.notificationsAllowed = notificationsAllowed
        fit()
    }

    /// 中身の行が増えたり減ったりしたら、上端の位置を保ったまま大きさを合わせる
    func fit() {
        guard let panel, let hosting else { return }
        // sizingOptions を空にしているので fittingSize は 0 になる。SwiftUI に必要な大きさを直接たずねる
        MenuChrome.fit(panel, rootView: hosting.rootView, width: MenuPanelView.width, anchorTop: anchorTop, screen: screen)
    }

    func close() {
        monitors.removeAll()
        if let panel {
            closedAt = Date()
            // 入力欄から外してから閉じる(入力中のまま閉じると、英字に切り替えた入力が戻らない)
            panel.makeFirstResponder(nil)
        }
        restoreInputSource()
        panel?.orderOut(nil)
        panel = nil
        hosting = nil
        actions = nil
    }

    /// 開く前の入力。どう閉じても(始める・Esc・外を押す・アイコンを押す)、閉じたらこれに戻す
    private var inputSourceBeforeOpen: TISInputSource?

    private func restoreInputSource() {
        guard let saved = inputSourceBeforeOpen else { return }
        inputSourceBeforeOpen = nil
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              Self.sourceID(current) != Self.sourceID(saved) else { return }
        TISSelectInputSource(saved)
    }

    private static func sourceID(_ source: TISInputSource) -> String? {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }

    /// 長さの欄では英字で打てるよう、日本語入力などを英字に切り替える(欄から外れると元の入力に戻る)。
    /// 欄の入力は同じパネルの名前の欄と共有なので、外れたら制限を外す(名前は日本語でも打てる)
    private func limitToRomanInput(_ limit: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let editor = self?.panel?.firstResponder as? NSTextView, let context = editor.inputContext else { return }
            context.allowedInputSourceLocales = limit ? [NSAllRomanInputSourcesLocaleIdentifier] : nil
            // 決まりは入力が有効になるときに効くので、入れ直して今すぐ切り替える
            context.deactivate()
            context.activate()
        }
    }

    private func installMonitors() {
        // ほかのアプリを押したら閉じる
        monitors.onClickElsewhere { [weak self] in self?.close() }
        // このアプリのほかのウインドウを押したとき、Esc を押したとき(名前の入力中でなければ)閉じる。
        // 名前の入力中でなければ、分を打って Return で始め、分が空なら矢印キーで長さを選んで Return で始める
        monitors.onLocal([.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self, let panel = self.panel else { return event }
            switch event.type {
            case .keyDown:
                guard event.window === panel else { return event }
                let renaming = panel.firstResponder is NSTextView && !self.keyboard.minutesFocused
                if renaming { return event }
                let plain = event.modifierFlags.isDisjoint(with: [.command, .option, .control])
                switch event.keyCode {
                case 53:
                    self.close()
                    return nil
                case 36, 76:
                    guard plain else { return event }
                    if let seconds = self.keyboard.secondsToStart {
                        self.actions?.start(seconds)
                    } else {
                        NSSound.beep()
                    }
                    return nil
                case 123...126 where plain && self.keyboard.entry.isEmpty:
                    self.keyboard.highlighted = MenuKeyboard.move(self.keyboard.highlighted, keyCode: event.keyCode,
                                                                  count: MenuPanelView.durations.count)
                    return nil
                default:
                    return event
                }
            default:
                if event.window !== panel { self.close() }
            }
            return event
        }
    }
}

/// 前面に出なくてもキー入力を受け取れるパネル
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// メニューと同じ見た目のパネル(すりガラスの角丸)。メニューと、終わったときの小さなパネルで使う
enum MenuChrome {
    static let cornerRadius: CGFloat = 10

    /// 角丸の形。大きさに合わせて真ん中だけが伸びる
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    static func makePanel(content: NSView) -> KeyPanel {
        let effect = NSVisualEffectView()
        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = cornerRadius
        effect.layer?.masksToBounds = true
        // 後ろをぼかす素材は窓の外側に描かれるので、layer の角丸では切れず、四角い角が残る。
        // 角丸の形の maskImage で、ぼかしごと 4 つの角を丸く切る(影もこの形になる)
        effect.maskImage = roundedMask(radius: cornerRadius)
        content.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            content.topAnchor.constraint(equalTo: effect.topAnchor),
            content.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        let panel = KeyPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = effect
        return panel
    }

    /// 中身に合わせた大きさで、上端の中央を anchorTop にそろえて置く(画面からはみ出さない)。
    /// NSHostingView の sizingOptions を空にしているので fittingSize は 0 になる。SwiftUI に大きさを直接たずねる
    static func fit<V: View>(_ panel: NSPanel, rootView: V, width: CGFloat, anchorTop: NSPoint, screen: NSScreen?) {
        let measured = NSHostingController(rootView: rootView)
            .sizeThatFits(in: NSSize(width: width, height: 2000))
        let size = NSSize(width: ceil(measured.width), height: ceil(measured.height))
        guard size.width > 0, size.height > 0 else {
            Log.app.error("panel: empty size \(size.debugDescription, privacy: .public)")
            return
        }
        place(panel, size: size, anchorTop: anchorTop, screen: screen)
    }

    /// 決まった大きさで、上端の中央を anchorTop にそろえて置く(画面の左右からはみ出さない)
    static func place(_ panel: NSPanel, size: NSSize, anchorTop: NSPoint, screen: NSScreen?) {
        var frame = NSRect(x: anchorTop.x - size.width / 2, y: anchorTop.y - size.height, width: size.width, height: size.height)
        if let visible = screen?.visibleFrame {
            frame.origin.x = min(max(frame.origin.x, visible.minX + 4), visible.maxX - frame.width - 4)
        }
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        // 透明な角丸のパネルは、大きさを変えたら影を描き直さないと前の大きさの影が残る
        panel.invalidateShadow()
    }
}

/// アイコンから垂らすパネル(初回の案内・ペイウォール)を出す場所: パネルの上端の中央と画面、メニューバーが暗いか。
/// アイコンが見えていない(ノッチの後ろなど)ときは、画面の上の真ん中(`StatusItemController.panelPlacement`)
struct PanelPlacement {
    var point: NSPoint
    var screen: NSScreen
    var darkMenuBar: Bool
}

/// メニューをキーボードで使うときの状態。分の入力欄に打った数字と、矢印キーで選んでいる長さ(`MenuPanelView.durations` の番号)
@Observable
final class MenuKeyboard {
    /// 入力欄に打った長さ(`25`・`1h`・`90s` など)
    var entry = "" {
        didSet { if !entry.isEmpty { highlighted = nil } }
    }
    var highlighted: Int?
    /// 分の入力欄にキー入力が向いているか(名前の入力と見分ける)
    var minutesFocused = false {
        didSet { if minutesFocused != oldValue { onMinutesFocus?(minutesFocused) } }
    }
    /// 入力欄にキー入力が向いた・外れたとき(英字入力に切り替える・戻すのに使う)
    @ObservationIgnored var onMinutesFocus: ((Bool) -> Void)?

    /// 入力欄に入る文字の数
    static let maxLength = 16

    /// 打った長さ(秒)。何も打っていないか読めなければ nil
    var typedSeconds: Int? { entry.isEmpty ? nil : Self.seconds(entry: entry) }

    /// Return で始める長さ(秒)。打ってあればその長さ、なければ矢印キーで選んだ長さ
    var secondsToStart: Int? {
        if !entry.isEmpty { return typedSeconds }
        return highlighted.map { MenuPanelView.durations[$0] }
    }

    /// 打った長さを秒に。数字だけなら分(`25` は 25 分)。単位は h・m・s(`1h`・`90s`・`1h30m`・`1.5h`)。
    /// 単位の後ろの単位のない数字は、ひとつ下の単位(`1h30` は 1 時間 30 分、`2m30` は 2 分 30 秒)。
    /// 全角の数字や「時間・分・秒」、`min`・`sec` なども受け付ける。読めない・0 秒・一番長い長さを超えるなら nil
    static func seconds(entry text: String) -> Int? {
        var text = (text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text)
            .lowercased()
            .filter { !$0.isWhitespace }
        for (words, unit) in unitWords {
            for word in words { text = text.replacingOccurrences(of: word, with: unit) }
        }
        guard !text.isEmpty else { return nil }
        let factors: [Character: Double] = ["h": 3600, "m": 60, "s": 1]
        let order: [Character] = ["h", "m", "s"]
        var total = 0.0
        var number = ""
        var lastUnit: Character?
        for character in text {
            if character.isASCII, character.isNumber || character == "." {
                number.append(character)
                continue
            }
            // 単位は大きい順に一度ずつ(`30m1h` や `1h1h` は読まない)
            guard let factor = factors[character], let value = Double(number),
                  let index = order.firstIndex(of: character),
                  lastUnit.map({ order.firstIndex(of: $0)! < index }) ?? true
            else { return nil }
            total += value * factor
            lastUnit = character
            number = ""
        }
        if !number.isEmpty {
            guard let value = Double(number) else { return nil }
            switch lastUnit {
            case nil, "h": total += value * 60  // 単位なし・時間の後ろは分
            case "m": total += value       // 分の後ろは秒
            default: return nil
            }
        }
        let seconds = Int(total.rounded())
        guard seconds >= 1, seconds <= TimeMapping.maxSeconds else { return nil }
        return seconds
    }

    /// 単位の言い方。長いものから置き換える
    private static let unitWords: [([String], String)] = [
        (["時間", "時", "hours", "hour", "hrs", "hr"], "h"),
        (["分", "minutes", "minute", "mins", "min"], "m"),
        (["秒", "seconds", "second", "secs", "sec"], "s"),
    ]

    /// 3 列に並んだ長さのボタンを、矢印キーで動く。何も選んでいなければ最初を選ぶ
    static func move(_ index: Int?, keyCode: UInt16, count: Int, columns: Int = 3) -> Int? {
        guard count > 0 else { return nil }
        guard let index else { return 0 }
        switch keyCode {
        case 123: return index % columns == 0 ? index : index - 1
        case 124: return index % columns == columns - 1 || index + 1 >= count ? index : index + 1
        case 125: return index + columns < count ? index + columns : index
        case 126: return index - columns >= 0 ? index - columns : index
        default: return index
        }
    }
}

/// パネルの中身。標準のメニューと同じく、タイマーの一覧・タイマーを始める・設定と終了の間に薄い線を引く。
struct MenuPanelView: View {
    var store: TimerStore
    var notificationsAllowed: Bool
    var actions: MenuPanelController.Actions
    var keyboard: MenuKeyboard

    @State private var editingID: UUID?
    @State private var hoveredNameID: UUID?
    /// カーソルが乗っている履歴の行。その行だけ右端に［×］を出す
    @State private var hoveredRowID: UUID?
    @State private var draft = ""
    @FocusState private var nameFocused: Bool
    @FocusState private var minutesFocused: Bool

    static let width: CGFloat = 290

    /// メニューから始められる長さ(秒)
    static let durations = [60, 180, 300, 600, 900, 1500, 1800, 2700, 3600]

    private var running: [RunningTimer] { store.timers.sorted { $0.endDate < $1.endDate } }
    private var finished: [RunningTimer] { store.finished.sorted { $0.endDate > $1.endDate } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 開いたらすぐ長さを打てる(数字だけなら分)。Return で始める(キーは MenuPanelController が受け取る)
            TextField(text: Binding(get: { keyboard.entry }, set: { keyboard.entry = String($0.prefix(MenuKeyboard.maxLength)) }),
                      prompt: Text(verbatim: "25 · 1h · 90s")) {
                Text("Duration")
            }
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 13, design: .rounded).monospacedDigit())
            .focused($minutesFocused)
            // 打った長さをどう読んだかを、欄の右端に薄く出す(`10` → 10分、`90s` → 1分30秒)
            .overlay(alignment: .trailing) {
                if let seconds = keyboard.typedSeconds {
                    Text(verbatim: TimeFormat.spoken(seconds))
                        .font(.system(size: 12, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.trailing, 7)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityValue(keyboard.typedSeconds.map { Text(verbatim: TimeFormat.spoken($0)) } ?? Text(verbatim: keyboard.entry))
            .padding(.horizontal, 5)
            .padding(.top, 3)
            .padding(.bottom, 2)
            MenuSeparator()
            if !running.isEmpty || !finished.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(running) { timerRow($0, finished: false) }
                    ForEach(finished) { timerRow($0, finished: true) }
                }
                .padding(.bottom, 4)
                MenuSeparator()
            }
            Text("Start Timer")
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.bottom, 2)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 3), spacing: 0) {
                ForEach(Array(Self.durations.enumerated()), id: \.element) { index, seconds in
                    HoverButton(highlighted: keyboard.highlighted == index, action: { actions.start(seconds) }) {
                        Text(verbatim: TimeFormat.spoken(seconds))
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.bottom, 4)
            MenuSeparator()
            if !notificationsAllowed {
                HoverButton(action: actions.openNotificationSettings) { Text("Allow Notifications") }
            }
            HoverButton(action: actions.openSettings) { Text("Settings") }
                .keyboardShortcut(",", modifiers: .command)
            HoverButton(action: actions.quit) { Text("Quit Pull Timer") }
                .keyboardShortcut("q", modifiers: .command)
        }
        .font(.system(size: 13))
        .padding(5)
        .frame(width: Self.width)
        .onChange(of: nameFocused) { _, focused in
            // ほかの所を押して入力欄から外れたら、そこまでの名前で決める
            if !focused, editingID != nil { commitRename() }
        }
        .onChange(of: minutesFocused) { _, focused in keyboard.minutesFocused = focused }
        .onAppear {
            // パネルが前に出てからでないと、入力欄にキー入力を向けられない
            DispatchQueue.main.async { minutesFocused = true }
        }
    }

    /// 動いているタイマー: 名前・残り時間・キャンセル / 終わったタイマー: 名前・終わった時刻・もう一度。
    /// 名前を押すと、その場で名前を入力できる
    private func timerRow(_ timer: RunningTimer, finished: Bool) -> some View {
        HStack(spacing: 10) {
            if editingID == timer.id {
                TextField(text: $draft, prompt: Text(verbatim: timer.defaultName)) {
                    Text("Rename Timer")
                }
                .textFieldStyle(.plain)
                .focused($nameFocused)
                .onSubmit(commitRename)
                .onExitCommand { editingID = nil }
            } else {
                Button {
                    beginRename(timer)
                } label: {
                    // 名前を変えられることが分かるよう、カーソルが乗ると鉛筆を出し、カーソルを文字入力の形にする
                    HStack(spacing: 4) {
                        Text(verbatim: timer.name)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(finished ? .secondary : .primary)
                        Image(systemName: "pencil")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .opacity(hoveredNameID == timer.id ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 「タイマーを始める」の項目と同じく、カーソルが乗ると背景がうっすら付く
                    .padding(.horizontal, 6)
                    .frame(height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Theme.accent.opacity(hoveredNameID == timer.id ? 0.22 : 0))
                    )
                    .padding(.horizontal, -6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    hoveredNameID = inside ? timer.id : (hoveredNameID == timer.id ? nil : hoveredNameID)
                    if inside { NSCursor.iBeam.push() } else { NSCursor.pop() }
                }
                .help(Text("Rename Timer"))
                .accessibilityLabel(Text(verbatim: timer.name))
                .accessibilityHint(Text("Rename Timer"))
            }
            if finished {
                // 履歴は合計の時間(［再開］で同じ長さをもう一度始める)。終わった時刻はカーソルを乗せると出る
                Text(verbatim: TimeFormat.duration(timer.duration))
                    .font(.system(size: 13, design: .rounded).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help(Text("Ended \(TimeFormat.clock(timer.endDate))"))
                    .accessibilityLabel(Text(verbatim: TimeFormat.spoken(timer.duration)))
            } else {
                Text(verbatim: TimeFormat.duration(store.remaining(timer)))
                    .font(.system(size: 13, design: .rounded).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text(verbatim: TimeFormat.spokenRemaining(store.remaining(timer))))
            }
            Button {
                if finished { actions.restart(timer.id) } else { actions.cancel(timer.id) }
            } label: {
                (finished ? Text("Restart") : Text("Cancel"))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(finished ? Text("Restart \(timer.name)") : Text("Cancel \(timer.name)"))
            // 履歴の行だけ、色の見本と同じくカーソルが乗ったときに出る。
            // 場所はどの行も取っておき、［キャンセル］［再開］の位置をそろえる
            Button {
                actions.remove(timer.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(finished && hoveredRowID == timer.id ? 1 : 0)
            .disabled(!finished)
            .help(Text("Delete"))
            .accessibilityLabel(Text("Delete \(timer.name)"))
            .accessibilityHidden(!finished)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .contentShape(Rectangle())
        .onHover { inside in
            guard finished else { return }
            hoveredRowID = inside ? timer.id : (hoveredRowID == timer.id ? nil : hoveredRowID)
        }
    }

    private func beginRename(_ timer: RunningTimer) {
        draft = timer.customName ?? ""
        editingID = timer.id
        DispatchQueue.main.async { nameFocused = true }
    }

    private func commitRename() {
        guard let id = editingID else { return }
        editingID = nil
        actions.rename(id, draft)
    }
}

/// 標準のメニューと同じ、まとまりの間の薄い線
private struct MenuSeparator: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.1))
            .frame(height: 1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .accessibilityHidden(true)
    }
}

/// メニューの項目のように、カーソルが乗ると背景がうっすら付くボタン
struct HoverButton<Label: View>: View {
    /// キーボードで選んでいる(カーソルが乗っているのと同じに見せる)
    var highlighted = false
    var action: () -> Void
    @ViewBuilder var label: () -> Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Theme.accent.opacity(hovering || highlighted ? 0.22 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
