import AppKit
import Carbon.HIToolbox
import AgentBoardCore

/// The global shortcut that opens the quick switcher, through Carbon's `RegisterEventHotKey`: it works from any app
/// and needs no Accessibility permission. One shortcut at a time; `update` re-registers when Settings change it.
@MainActor
final class GlobalHotKey: ObservableObject {
    static let shared = GlobalHotKey()

    enum State: Equatable { case off, active(KeyShortcut), failed(KeyShortcut, OSStatus) }
    @Published private(set) var state: State = .off
    var action: (() -> Void)?

    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x4147_4244 // "AGBD"

    /// Registers `shortcut` (or nothing when `enabled` is false), replacing what was registered before.
    func update(enabled: Bool, shortcut: KeyShortcut) {
        unregister()
        guard enabled, shortcut.isValid else { state = .off; return }
        installHandler()
        var r: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetEventDispatcherTarget(), 0, &r)
        if status == noErr, let r { ref = r; state = .active(shortcut) } else { state = .failed(shortcut, status) }
    }

    /// While the Settings recorder listens, the current shortcut must reach it instead of opening the switcher.
    func suspend() { unregister() }

    private func unregister() {
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == GlobalHotKey.signature else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { MainActor.assumeIsolated { GlobalHotKey.shared.action?() } }
            return noErr
        }, 1, &spec, nil, &handler)
    }

    /// True when macOS itself uses `shortcut` (Spotlight, input sources, Mission Control…), from its enabled system
    /// shortcuts; macOS wins over a registered hot key. Other apps' shortcuts only show up as a failed registration.
    static func systemConflict(_ shortcut: KeyShortcut) -> Bool {
        var out: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&out) == noErr, let list = out?.takeRetainedValue() as? [[String: Any]] else { return false }
        for d in list {
            guard (d[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                  let code = (d[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value,
                  let mods = (d[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value else { continue }
            let relevant = UInt32(cmdKey | shiftKey | optionKey | controlKey)
            if code == shortcut.keyCode && (mods & relevant) == shortcut.modifiers { return true }
        }
        return false
    }

    /// Carbon modifiers from an AppKit key event.
    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= KeyShortcut.command }
        if flags.contains(.option) { m |= KeyShortcut.option }
        if flags.contains(.control) { m |= KeyShortcut.control }
        if flags.contains(.shift) { m |= KeyShortcut.shift }
        return m
    }

    /// The shortcut's label with the current keyboard layout's character for letter keys ("⌥Space", "⌃⌥K").
    static func label(_ k: KeyShortcut) -> String {
        let base = k.display
        guard let ch = layoutCharacter(UInt16(k.keyCode)), KeyShortcut.keyName(k.keyCode).count == 1 else { return base }
        return String(base.dropLast()) + ch.uppercased()
    }

    private static func layoutCharacter(_ code: UInt16) -> String? {
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var dead: UInt32 = 0
        var len = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
        }
        guard status == noErr, len > 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: len)
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s
    }
}
