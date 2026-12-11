import SwiftUI
import AppKit
import Combine
import AgentBoardCore

/// Applies the Settings to the NSWindow: width limits (enforced by the window itself) and the floating level.
struct WindowConfigurator: NSViewRepresentable {
    @EnvironmentObject var prefs: Prefs
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { WindowHub.shared.adopt(w) ; WindowHub.shared.apply(prefs) } }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        let p = prefs
        DispatchQueue.main.async { if let w = v.window { WindowHub.shared.adopt(w); WindowHub.shared.apply(p) } }
    }
}

/// Keeps the user's own drags of the window edge inside the width limits, without a hard `contentMaxSize`
/// (a max size makes the window "not full-screenable", which tiling managers such as AeroSpace answer by floating it).
/// Programmatic resizes (a tiling manager, full screen) are not clamped: `windowWillResize` only runs for the
/// user's drag, and the mouse-button check keeps full screen transitions out of it. Everything else goes to
/// the delegate SwiftUI installed.
final class ResizeClamp: NSObject, NSWindowDelegate {
    weak var original: NSWindowDelegate?
    var minWidth: CGFloat = 0
    var maxWidth: CGFloat = .greatestFiniteMagnitude

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        var size = original?.windowWillResize?(sender, to: frameSize) ?? frameSize
        if NSEvent.pressedMouseButtons & 1 != 0, !sender.styleMask.contains(.fullScreen) {
            size.width = min(max(size.width, minWidth), maxWidth)
        }
        return size
    }
    override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
    }
    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        (original?.responds(to: aSelector) ?? false) ? original : super.forwardingTarget(for: aSelector)
    }
}

@MainActor
final class WindowHub {
    static let shared = WindowHub()
    nonisolated static let bundleID = "dev.hfps.agent-board"
    weak var window: NSWindow?
    private let clamp = ResizeClamp()
    private var lastAero: String?
    private var occlusion: NSObjectProtocol?

    func adopt(_ w: NSWindow) {
        guard window !== w else { return }
        window = w
        w.identifier = NSUserInterfaceItemIdentifier("agent-board-main")
        w.backgroundColor = Theme.Palette.background
        w.titlebarAppearsTransparent = false
        // A standard window: titled, closable, miniaturizable, resizable, able to go full screen.
        w.styleMask.formUnion([.titled, .closable, .miniaturizable, .resizable])
        w.collectionBehavior.remove(.fullScreenAuxiliary)
        w.collectionBehavior.remove(.fullScreenNone)
        w.collectionBehavior.insert(.fullScreenPrimary)
        w.standardWindowButton(.zoomButton)?.isEnabled = true
        if w.delegate !== clamp { clamp.original = w.delegate; w.delegate = clamp }
        // Suggested replies are read only while someone can see the board.
        occlusion = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main) { [weak w] _ in
            MainActor.assumeIsolated { BoardStore.shared.boardVisible = w.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false }
        }
        BoardStore.shared.boardVisible = w.isVisible && w.occlusionState.contains(.visible)
        // AppKit puts the focus in the first text field (search) when the window opens, which would turn the board's
        // keys (j, k, r) into typing. The board starts unfocused; ⌘F or a click focuses search.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if w.firstResponder is NSText { w.makeFirstResponder(nil) } }
    }

    func apply(_ prefs: Prefs) {
        guard let w = window else { return }
        w.contentMinSize = NSSize(width: prefs.minWidth, height: 360)
        w.contentMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        clamp.minWidth = prefs.minWidth; clamp.maxWidth = prefs.maxWidth
        var size = w.contentRect(forFrameRect: w.frame).size
        let c = AeroSpace.clampWidth(size.width, min: prefs.minWidth, max: prefs.maxWidth)
        if c != size.width, !w.styleMask.contains(.fullScreen), !isManagedByAeroSpace(prefs) { size.width = c; w.setContentSize(size) }
        NSApp.appearance = prefs.appearance.nsAppearance
        w.level = prefs.alwaysOnTop ? .floating : .normal
        applyAeroSpaceWidth(prefs, window: w)
    }

    private func aeroPath(_ prefs: Prefs) -> String? { prefs.aeroWidth ? AeroSpace.resolve(override: prefs.aeroPath) : nil }
    private func isManagedByAeroSpace(_ prefs: Prefs) -> Bool { aeroPath(prefs) != nil }

    /// Asks AeroSpace for the preferred width once per change of the settings (and a few times after launch,
    /// while it is still noticing the new window). Silent when AeroSpace is absent.
    private func applyAeroSpaceWidth(_ prefs: Prefs, window w: NSWindow) {
        guard let path = aeroPath(prefs) else { lastAero = nil; return }
        let key = "\(path)|\(prefs.minWidth)|\(prefs.maxWidth)|\(prefs.alwaysOnTop)"
        guard key != lastAero else { return }
        lastAero = key
        let lo = prefs.minWidth, hi = prefs.maxWidth
        let current = w.contentRect(forFrameRect: w.frame).width
        Task.detached {
            for delay in [0.3, 1.0, 2.5] {
                try? await Task.sleep(for: .seconds(delay))
                // Current width as AeroSpace sees it is unknown from the CLI; clamp what the window has now.
                let target = AeroSpace.targetWidth(current: current, min: lo, max: hi)
                if AeroSpace.setWidth(target, bundleID: WindowHub.bundleID, path: path) > 0 { break }
            }
        }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        if let w = window {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else {
            for w in NSApp.windows where w.canBecomeMain { w.makeKeyAndOrderFront(nil); break }
        }
    }
}

/// The menu bar item: a click shows and focuses the window; right-click (or control-click) opens the menu.
@MainActor
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var bag = Set<AnyCancellable>()
    private let store: BoardStore
    private let prefs: Prefs
    private var count = 0

    init(store: BoardStore, prefs: Prefs) {
        self.store = store; self.prefs = prefs
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        render()
        store.$snapshot.receive(on: RunLoop.main).sink { [weak self] _ in self?.render() }.store(in: &bag)
    }

    /// The button's frame in global screen coordinates with a top-left origin.
    var buttonFrame: CGRect? {
        guard let w = item.button?.window, let screen = NSScreen.screens.first else { return nil }
        let f = w.frame
        return CGRect(x: f.minX, y: screen.frame.maxY - f.maxY, width: f.width, height: f.height)
    }

    private func render() {
        count = store.needsMe
        guard let b = item.button else { return }
        b.image = PhosphorIcon.kanban.nsImage(18)
        b.imagePosition = count > 0 ? .imageLeading : .imageOnly
        b.title = count > 0 ? " \(count)" : ""
        let note = staleCountNote(store.snapshot).map { "\n" + $0 } ?? ""
        b.toolTip = (count > 0 ? "Agent Board: " + L(count == 1 ? "%d needs you" : "%d need you", count) : "Agent Board") + note
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { showMenu() } else { WindowHub.shared.show() }
    }

    private func showMenu() {
        let m = NSMenu()
        let head = NSMenuItem(title: count > 0 ? L(count == 1 ? "%d needs you" : "%d need you", count) : L("Nothing needs you"), action: nil, keyEquivalent: "")
        head.isEnabled = false
        m.addItem(head)
        m.addItem(.separator())
        m.addItem(item(L("Show Agent Board"), #selector(show)))
        let top = item(L("Always on Top"), #selector(toggleTop))
        top.state = prefs.alwaysOnTop ? .on : .off
        m.addItem(top)
        m.addItem(item(L("Settings…"), #selector(settings), ","))
        m.addItem(.separator())
        m.addItem(item(L("Quit Agent Board"), #selector(quit), "q"))
        self.item.menu = m
        self.item.button?.performClick(nil)
        self.item.menu = nil
    }
    private func item(_ t: String, _ a: Selector, _ k: String = "") -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.target = self; return i }
    @objc private func show() { WindowHub.shared.show() }
    @objc private func toggleTop() { prefs.alwaysOnTop.toggle() }
    @objc private func settings() { NSApp.activate(ignoringOtherApps: true); NotificationCenter.default.post(name: .openAgentBoardSettings, object: nil) }
    @objc private func quit() { NSApp.terminate(nil) }
}
