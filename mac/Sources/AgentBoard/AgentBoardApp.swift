import SwiftUI
import AppKit
import Combine
import AgentBoardCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    var status: StatusItemController?
    let watchdog = MainThreadWatchdog { BoardLog.note($0) }
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        watchdog.start()
        MainActor.assumeIsolated {
            status = StatusItemController(store: .shared, prefs: .shared)
            BoardStore.shared.start()
            HotKeyWiring.start()
            NeedsYouNotifier.shared.start()
            BoardKeys.shared.install()
            let env = ProcessInfo.processInfo.environment
            if let a = env["AGENTBOARD_APPEARANCE"].flatMap(AppearanceChoice.init(rawValue:)) { Prefs.shared.appearance = a }
            if let z = env["AGENTBOARD_ZOOM"].flatMap(Int.init) { Prefs.shared.zoom = Zoom.clamp(z) }
            if let v = env["AGENTBOARD_VIEW"].flatMap(ViewName.init(rawValue:)) { BoardStore.shared.view = v }
            // Demo data only: starts on that profile (its id or name; `no-profile`; empty for All).
            if BoardStore.demo, let p = env["AGENTBOARD_PROFILE"] {
                Prefs.shared.activeProfile = Prefs.shared.profiles.first { $0.id == p || $0.name == p }?.id ?? (p == NO_PROFILE ? p : "")
            }
            if let sc = env["AGENTBOARD_SETTINGS_SCREEN"].flatMap(SettingsScreen.init(rawValue:)) { SettingsView.initialScreen = sc }
            if env["AGENTBOARD_OPEN_SETTINGS"] == "1" {
                // For screenshots: open Settings, and with AGENTBOARD_SETTINGS_ONLY=1 close the board window.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    NSApp.activate(ignoringOtherApps: true)
                    NotificationCenter.default.post(name: .openAgentBoardSettings, object: nil)
                    if env["AGENTBOARD_SETTINGS_ONLY"] == "1" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { WindowHub.shared.window?.orderOut(nil) }
                    }
                }
            }
            if env["AGENTBOARD_STATUS_FRAME"] == "1" {
                // For the menu bar screenshot: prints the status item's frame in screen coordinates (top-left origin).
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    if let f = self.status?.buttonFrame { print("statusitem \(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))"); fflush(stdout) }
                }
            }
            if let wd = env["AGENTBOARD_WIDTH"].flatMap(Double.init) {
                // For screenshots at a given width: waits for the window, then sizes it (float it in AeroSpace first).
                DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
                    if let w = WindowHub.shared.window {
                        var sz = w.contentRect(forFrameRect: w.frame).size; sz.width = wd
                        if let h = env["AGENTBOARD_HEIGHT"].flatMap(Double.init) { sz.height = h }
                        w.setContentSize(sz)
                        // AGENTBOARD_ORIGIN=x,y: the window's top-left corner, in screen points from the top-left.
                        let o = (env["AGENTBOARD_ORIGIN"] ?? "").split(separator: ",").compactMap { Double($0) }
                        if o.count == 2, let screen = NSScreen.screens.first { w.setFrameTopLeftPoint(NSPoint(x: o[0], y: screen.frame.maxY - o[1])) }
                    }
                }
            }
            if env["AGENTBOARD_SWITCHER"] == "1" {
                // For screenshots: opens the quick switcher once the board has data, with AGENTBOARD_SWITCHER_QUERY typed.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    SwitcherController.shared.show()
                    if let q = env["AGENTBOARD_SWITCHER_QUERY"] { SwitcherController.shared.query = q }
                    // AGENTBOARD_SWITCHER_MOVE=<n>: ↓ n times (to show rows below the fold).
                    if let n = env["AGENTBOARD_SWITCHER_MOVE"].flatMap(Int.init) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { SwitcherController.shared.move(n) }
                    }
                    // ⌥⌘C on the selected row, for screenshots.
                    if env["AGENTBOARD_SWITCHER_COPYPATH"] == "1" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { SwitcherController.shared.copyPathCurrent() }
                    }
                }
            }
            if let n = env["AGENTBOARD_SELECT"].flatMap(Int.init) {
                // For screenshots: selects the board's n-th stop (0 is the first) as if moved there with ↓.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    let stops = BoardStore.shared.stops
                    if stops.indices.contains(n) { BoardStore.shared.selection = stops[n] }
                }
            }
            if BoardStore.demo, let title = env["AGENTBOARD_REPLY"] {
                // For screenshots, demo data only: opens the reply field on the card with this title, types
                // AGENTBOARD_REPLY_TEXT, and with AGENTBOARD_REPLY_SEND=1 sends it (a simulated send).
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    let store = BoardStore.shared
                    guard let (a, w) = store.snapshot.workspaces.lazy.compactMap({ w in w.agents.first { $0.title == title }.map { ($0, w) } }).first
                    else { return }
                    store.selection = .card(agent: a.id, ws: w.id)
                    // AGENTBOARD_REPLY_PREFILL=1: as a click on the card's suggestion line (the field takes it, selected).
                    if env["AGENTBOARD_REPLY_PREFILL"] == "1" { store.openReply(a, prefill: store.suggestion(for: a)); return }
                    store.openReply(a)
                    store.setReplyText(a.id, env["AGENTBOARD_REPLY_TEXT"] ?? "")
                    if env["AGENTBOARD_REPLY_SEND"] == "1" { Task { await store.sendReply(a, in: w) } }
                }
            }
            if env["AGENTBOARD_OPEN_CLOSE_SHEET"] == "1" {
                // For screenshots: opens the "Close merged worktrees" sheet once PRs and the uncommitted check are in.
                Task { @MainActor in
                    await SelfTest.waitForPullRequests()
                    await BoardStore.shared.openCloseSheet()
                }
            }
            if let mode = env["AGENTBOARD_SELFTEST"] { SelfTest.run(mode) }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { WindowHub.shared.show() }
        return true
    }
}

@main
struct AgentBoardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = BoardStore.shared
    @StateObject private var prefs = Prefs.shared

    init() { Theme.Fonts.register() }

    var body: some Scene {
        Window("Orca Agents", id: "main") {
            ContentView().environmentObject(store).environmentObject(prefs)
        }
        .defaultSize(width: 470, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .toolbar) {
                // The board window's and the quick switcher's key monitors take these keys first (and ⌘= / ⌘⇧= too).
                Button(L("Zoom In")) { prefs.zoom(.zoomIn) }.keyboardShortcut("+").disabled(prefs.zoom == Zoom.steps.last)
                Button(L("Zoom Out")) { prefs.zoom(.zoomOut) }.keyboardShortcut("-").disabled(prefs.zoom == Zoom.steps.first)
                Button(L("Actual Size")) { prefs.zoom(.actualSize) }.keyboardShortcut("0").disabled(prefs.zoom == Zoom.actualSize)
            }
            CommandMenu(L("Profiles")) { ProfileMenuItems(shortcuts: true).environmentObject(prefs).environmentObject(store) }
            CommandGroup(after: .windowArrangement) {
                Toggle(L("Always on Top"), isOn: $prefs.alwaysOnTop).keyboardShortcut("t", modifiers: [.command, .option])
            }
            CommandGroup(after: .newItem) {
                Button(L("Refresh")) { Task { await store.refreshNow() } }.keyboardShortcut("r")
                Button(L("Close Merged Worktrees…")) { Task { await store.openCloseSheet() } }
                    .disabled(store.closableCount == 0)
            }
        }
        Settings { SettingsView().environmentObject(prefs).environmentObject(store) }
    }
}

/// Launch-time checks driven by the environment, for the screenshots and the evidence in the README:
/// `AGENTBOARD_SELFTEST=resize` tries to make the window far wider than the maximum and prints the result.
@MainActor
enum SelfTest {
    /// Waits for the first board read, then for the PR states and the uncommitted check.
    static func waitForPullRequests() async {
        let s = BoardStore.shared
        for _ in 0..<150 where !s.loaded { try? await Task.sleep(for: .milliseconds(200)) }
        try? await Task.sleep(for: .milliseconds(500))
        for _ in 0..<600 where !s.prIdle { try? await Task.sleep(for: .milliseconds(200)) }
        await s.refreshPullRequests()
    }

    static func run(_ mode: String) {
        if mode == "close-list" {
            // Prints every PR's state and the close sheet's rows (eligible or why not), then quits. Removes nothing.
            Task { @MainActor in
                await waitForPullRequests()
                let s = BoardStore.shared
                for w in s.snapshot.workspaces where !w.prs.isEmpty {
                    let prs = w.prs.map { pr in "#\(pr.number) \(s.prStatus(pr).map(prSummaryText) ?? "unknown")" }.joined(separator: ", ")
                    print("pr: \(w.host) \(w.repo)/\(w.name)\(w.isMain ? " [main]" : "")\(w.isBot || w.workBot != nil ? " [bot]" : ""): \(prs)")
                }
                for (id, d) in s.dirty.sorted(by: { $0.key < $1.key }) { print("dirty: \(id) = \(d)") }
                for r in s.closeRowsNow {
                    print("close: \(r.eligible ? "ELIGIBLE" : "can't verify") \(r.ws.host) \(r.ws.repo)/\(r.ws.name) PR \(r.prNumbers) \(r.blocker ?? "")")
                }
                print("close: \(s.closableCount) eligible")
                exit(0)
            }
            return
        }
        if mode == "runs" || mode == "runs-older" {
            // Reads the Runs (read-only, as the Runs view does), prints what the view would draw, then quits.
            Task { @MainActor in
                await waitForPullRequests()
                let s = BoardStore.shared
                s.showOlderRuns = mode == "runs-older"
                let t0 = Date()
                await s.refreshRuns()
                let first = Int(Date().timeIntervalSince(t0) * 1000)
                let t1 = Date()
                await s.refreshRuns()
                print("runs: read \(first) ms, again (cached) \(Int(Date().timeIntervalSince(t1) * 1000)) ms; errors: \(s.runsErrors)")
                let c = s.runsContentNow
                print("runs: \(c.groups.count) shown, \(c.older) older; pills needs-you \(c.counts.needsMe) running \(c.counts.running) review \(c.counts.review)")
                for g in c.groups {
                    let coord = g.coordinator.map { "\($0.ws.host) \($0.ws.repo)/\($0.ws.name) · \($0.agent.title ?? "-")" } ?? "none on the board"
                    print("run \(g.run.run.id) [\(g.hosts.joined(separator: ", "))] \(ago(g.lastAt, now: s.now)) · \(g.run.run.objective)")
                    print("  coordinator: \(coord) (\(g.run.coordinator.map { "\($0)" } ?? "unknown"))")
                    for i in g.items {
                        let prs = (i.ws?.prs ?? []).map { pr in "#\(pr.number) \(s.prStatus(pr)?.state.rawValue ?? "?")" }.joined(separator: " ")
                        print("  - [\(i.state.rawValue)] \(i.title.prefix(70)) · \(i.ws.map { "\($0.host) \($0.name)" } ?? "no workspace (\(i.dispatch?.host ?? "-"))") \(prs)")
                    }
                }
                exit(0)
            }
            return
        }
        if mode.hasPrefix("open:") {
            // `open:<orca session id>`: press that agent's card, print Orca's reply, quit.
            let id = String(mode.dropFirst(5))
            Task { @MainActor in
                let s = BoardStore.shared
                for _ in 0..<100 where !s.loaded { try? await Task.sleep(for: .milliseconds(200)) }
                guard let (a, w) = s.agent(orcaSession: id) else { print("selftest open: agent \(id) not found among \(s.snapshot.workspaces.flatMap(\.agents).count) agents"); exit(1) }
                print("selftest open: \(w.host) \(w.repo)/\(w.name) env=\(w.env) pane=\(a.paneKey ?? "-")")
                await s.open(a, in: w)
                print("selftest open: reveal reply = \(s.lastReveal ?? "none"); toast = \(s.toast?.text ?? "none")")
                exit(0)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard mode.hasPrefix("resize"), let w = WindowHub.shared.window else { print("selftest: no window"); exit(1) }
            let p = Prefs.shared
            print("selftest: contentMax=\(w.contentMaxSize) contentMin=\(w.contentMinSize) styleMask=\(w.styleMask.rawValue) fullScreen=\(w.collectionBehavior.contains(.fullScreenPrimary)) level=\(w.level.rawValue)")
            let before = w.contentRect(forFrameRect: w.frame).width
            w.setContentSize(NSSize(width: 2000, height: 700))
            let wide = w.contentRect(forFrameRect: w.frame).width
            w.setContentSize(NSSize(width: 50, height: 700))
            let narrow = w.contentRect(forFrameRect: w.frame).width
            print("selftest resize: setting min=\(Int(p.minWidth)) max=\(Int(p.maxWidth)); width before=\(Int(before)); asked 2000 -> \(Int(wide)); asked 50 -> \(Int(narrow))")
            exit(0)
        }
    }
}

/// Keeps the global shortcut registered as Settings say: on, off, or new keys, as soon as they change.
@MainActor
enum HotKeyWiring {
    private static var bag = Set<AnyCancellable>()
    static func start() {
        GlobalHotKey.shared.action = { SwitcherController.shared.toggle() }
        let p = Prefs.shared
        p.$model.map(\.switcherEnabled).removeDuplicates().combineLatest(p.$switcherShortcut).receive(on: RunLoop.main)
            .sink { on, k in GlobalHotKey.shared.update(enabled: on, shortcut: k) }.store(in: &bag)
    }
    static func apply() { GlobalHotKey.shared.update(enabled: Prefs.shared.switcherEnabled, shortcut: Prefs.shared.switcherShortcut) }
}

extension Notification.Name {
    static let openAgentBoardSettings = Notification.Name("AgentBoardOpenSettings")
    /// Settings shows the screen named by the object (a `SettingsScreen` raw value).
    static let showSettingsScreen = Notification.Name("AgentBoardShowSettingsScreen")
}
