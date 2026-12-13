import AppKit
import Carbon.HIToolbox

/// ほかのアプリを使っている間も効くキーの組み合わせ(例: ⌃⌥Space)。設定画面で決め、`Preferences.startShortcut` に残す
struct KeyShortcut: Codable, Equatable {
    /// キーの場所の番号(キーボードの配列によらない)
    var keyCode: UInt16
    /// ⌘ ⌥ ⌃ ⇧ だけ(`NSEvent.ModifierFlags` の rawValue)
    var modifiers: UInt
    /// 記録したときにそのキーで打てた文字(名前のない普通のキーの表示に使う)
    var key: String

    static let usedModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(Self.usedModifiers).rawValue
        self.key = key
    }

    /// 押されたキーから作る。ほかのアプリの文字入力とぶつからないよう、⌘ ⌥ ⌃ のどれかか、ファンクションキーが要る
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(Self.usedModifiers)
        let shortcut = KeyShortcut(keyCode: event.keyCode, modifiers: flags,
                                   key: (event.charactersIgnoringModifiers ?? "").uppercased())
        guard shortcut.isAllowed else { return nil }
        self = shortcut
    }

    var modifierFlags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var isAllowed: Bool {
        !modifierFlags.isDisjoint(with: [.command, .option, .control]) || Self.functionKeys[keyCode] != nil
    }

    /// RegisterEventHotKey に渡す形
    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        if modifierFlags.contains(.command) { result |= UInt32(cmdKey) }
        if modifierFlags.contains(.option) { result |= UInt32(optionKey) }
        if modifierFlags.contains(.control) { result |= UInt32(controlKey) }
        if modifierFlags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    /// メニューと同じ順(⌃⌥⇧⌘)の記号とキーの名前
    var display: String {
        var text = ""
        if modifierFlags.contains(.control) { text += "⌃" }
        if modifierFlags.contains(.option) { text += "⌥" }
        if modifierFlags.contains(.shift) { text += "⇧" }
        if modifierFlags.contains(.command) { text += "⌘" }
        return text + keyName
    }

    var keyName: String {
        if keyCode == UInt16(kVK_Space) { return String(localized: "Space") }
        if let name = Self.namedKeys[keyCode] ?? Self.functionKeys[keyCode] { return name }
        return key.isEmpty ? "#\(keyCode)" : key
    }

    private static let namedKeys: [UInt16: String] = [
        UInt16(kVK_Return): "↩", UInt16(kVK_ANSI_KeypadEnter): "⌤", UInt16(kVK_Tab): "⇥",
        UInt16(kVK_Delete): "⌫", UInt16(kVK_ForwardDelete): "⌦", UInt16(kVK_Escape): "⎋",
        UInt16(kVK_LeftArrow): "←", UInt16(kVK_RightArrow): "→", UInt16(kVK_DownArrow): "↓", UInt16(kVK_UpArrow): "↑",
        UInt16(kVK_Home): "↖", UInt16(kVK_End): "↘", UInt16(kVK_PageUp): "⇞", UInt16(kVK_PageDown): "⇟",
    ]

    private static let functionKeys: [UInt16: String] = [
        UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3", UInt16(kVK_F4): "F4",
        UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6", UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8",
        UInt16(kVK_F9): "F9", UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12",
        UInt16(kVK_F13): "F13", UInt16(kVK_F14): "F14", UInt16(kVK_F15): "F15", UInt16(kVK_F16): "F16",
        UInt16(kVK_F17): "F17", UInt16(kVK_F18): "F18", UInt16(kVK_F19): "F19", UInt16(kVK_F20): "F20",
    ]
}

/// ほかのアプリが前にあっても効くキー。Carbon の RegisterEventHotKey を使うので、アクセシビリティの許可は要らない
/// (サンドボックスの中でも使える)。持っている間だけ登録し、手放すと外す
final class GlobalHotKey {
    /// このアプリのキーの印('PTMR')
    private static let signature: OSType = 0x5054_4D52

    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// 登録できなければ nil(ほかのアプリやシステムが同じ組み合わせを使っているときなど)
    init?(_ shortcut: KeyShortcut, action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == GlobalHotKey.signature else { return OSStatus(eventNotHandledErr) }
            Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue().action()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard installed == noErr else {
            Log.app.error("hot key: handler failed \(installed)")
            return nil
        }
        let registered = RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers,
                                             EventHotKeyID(signature: Self.signature, id: 1),
                                             GetApplicationEventTarget(), 0, &hotKey)
        guard registered == noErr else {
            Log.app.error("hot key: \(shortcut.display, privacy: .public) not registered (\(registered))")
            return nil
        }
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
