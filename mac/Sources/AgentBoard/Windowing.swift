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

@MainActor
final class WindowHub {
    static let shared = WindowHub()
    weak var window: NSWindow?

    func adopt(_ w: NSWindow) {
        if window !== w { window = w; w.identifier = NSUserInterfaceItemIdentifier("agent-board-main"); w.backgroundColor = NSColor(Theme.bg); w.titlebarAppearsTransparent = false }
    }

    func apply(_ prefs: Prefs) {
        guard let w = window else { return }
        w.contentMinSize = NSSize(width: prefs.minWidth, height: 360)
        w.contentMaxSize = NSSize(width: prefs.maxWidth, height: CGFloat.greatestFiniteMagnitude)
        var size = w.contentRect(forFrameRect: w.frame).size
        let clamped = min(max(size.width, prefs.minWidth), prefs.maxWidth)
        if clamped != size.width { size.width = clamped; w.setContentSize(size) }
        w.level = prefs.alwaysOnTop ? .floating : .normal
        w.collectionBehavior.insert(.fullScreenAuxiliary)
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

    private func render() {
        count = store.needsMe
        guard let b = item.button else { return }
        let img = NSImage(systemSymbolName: "rectangle.stack.fill", accessibilityDescription: "Agent Board")
        img?.isTemplate = true
        b.image = img
        b.imagePosition = count > 0 ? .imageLeading : .imageOnly
        b.title = count > 0 ? " \(count)" : ""
        b.toolTip = count > 0 ? "Agent Board: \(count) need\(count == 1 ? "s" : "") you" : "Agent Board"
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { showMenu() } else { WindowHub.shared.show() }
    }

    private func showMenu() {
        let m = NSMenu()
        let head = NSMenuItem(title: count > 0 ? "\(count) need\(count == 1 ? "s" : "") you" : "Nothing needs you", action: nil, keyEquivalent: "")
        head.isEnabled = false
        m.addItem(head)
        m.addItem(.separator())
        m.addItem(item("Show Agent Board", #selector(show)))
        let top = item("Always on Top", #selector(toggleTop))
        top.state = prefs.alwaysOnTop ? .on : .off
        m.addItem(top)
        m.addItem(item("Settings…", #selector(settings), ","))
        m.addItem(.separator())
        m.addItem(item("Quit Agent Board", #selector(quit), "q"))
        self.item.menu = m
        self.item.button?.performClick(nil)
        self.item.menu = nil
    }
    private func item(_ t: String, _ a: Selector, _ k: String = "") -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.target = self; return i }
    @objc private func show() { WindowHub.shared.show() }
    @objc private func toggleTop() { prefs.alwaysOnTop.toggle() }
    @objc private func settings() { NSApp.activate(ignoringOtherApps: true); NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) }
    @objc private func quit() { NSApp.terminate(nil) }
}
