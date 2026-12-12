import AppKit
import AgentBoardCore

/// Keyboard navigation in the board window, as one local key monitor (it sees keys before the views and menus):
/// ↑/↓ and j/k move the selection, Enter opens the card (or toggles a group), R marks its workspace read,
/// Space opens the selected chat's reply field, E renames it, ←/→ collapse and expand a Projects group, ⌘F focuses search, Esc
/// clears the search and then the selection. ⌘+ / ⌘− / ⌘0 zoom. While the reply field has focus every other key goes to it.
/// While the search field has focus, letters type: only ↑/↓, Enter and Esc act there.
@MainActor
final class BoardKeys {
    static let shared = BoardKeys()
    private var monitor: Any?

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let used = MainActor.assumeIsolated { BoardKeys.shared.handle(e) }
            return used ? nil : e
        }
    }

    enum Key: UInt16 { case enter = 36, keypadEnter = 76, esc = 53, left = 123, right = 124, down = 125, up = 126 }

    /// True when the key was used.
    func handle(_ e: NSEvent) -> Bool {
        guard let win = e.window, win === WindowHub.shared.window, win.attachedSheet == nil else { return false }
        if let z = zoomAction(e) { Prefs.shared.zoom(z); return true }
        // The reply field takes every key itself: Enter sends, Shift+Enter adds a line, Esc cancels, letters type.
        if win.firstResponder is ReplyTextView { return false }
        // So does a card's title while it is being renamed: Enter saves, Esc cancels.
        if let tv = win.firstResponder as? NSTextView, tv.delegate is RenameTextField { return false }
        let store = BoardStore.shared
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let editing = win.firstResponder is NSText
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""

        if mods == .command && ch == "f" { store.focusSearch += 1; return true }
        let key = Key(rawValue: e.keyCode)
        if key == .esc && mods.isEmpty {
            if !store.search.isEmpty { store.search = ""; win.makeFirstResponder(nil); return true }
            if editing { win.makeFirstResponder(nil); return true }
            if store.selection != nil { store.selection = nil; return true }
            return false
        }
        guard mods.isEmpty || (mods == .shift && !editing && ch == "r") else { return false }
        switch key {
        case .down: store.moveSelection(by: 1); return true
        case .up: store.moveSelection(by: -1); return true
        case .enter, .keypadEnter:
            guard store.selection != nil else { return false }
            store.activateSelection(); return true
        default: break
        }
        if editing { return false }
        switch (key, ch) {
        case (_, "j"): store.moveSelection(by: 1)
        case (_, "k"): store.moveSelection(by: -1)
        case (_, "r"): store.markSelectionRead()
        case (_, "e"): return store.renameSelection()
        case (_, " "): return store.replyToSelection()
        case (.left, _): return store.collapseOrExpand(open: false)
        case (.right, _): return store.collapseOrExpand(open: true)
        default: return false
        }
        return true
    }
}

/// ⌘+ / ⌘= / ⌘⇧=, ⌘− and ⌘0 in the board window and the quick switcher (the View menu shows the same three).
func zoomAction(_ e: NSEvent) -> Zoom.Action? {
    let m = e.modifierFlags
    return Zoom.action(characters: e.charactersIgnoringModifiers ?? "", command: m.contains(.command), option: m.contains(.option), control: m.contains(.control))
}
