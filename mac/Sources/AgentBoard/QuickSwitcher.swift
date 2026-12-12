import SwiftUI
import AppKit
import AgentBoardCore

/// The quick switcher's window: a borderless, non-activating `NSPanel` at the floating level. It takes the keyboard
/// without activating Agent Board (the app you were in stays in front), shows on every Space and over full-screen
/// apps, and is not a standard window, so AeroSpace neither tiles it nor moves it to Agent Board's workspace.
final class SwitcherPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?
    var onResign: (() -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: SwitcherController.size.width, height: SwitcherController.size.height),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        identifier = NSUserInterfaceItemIdentifier("agent-board-switcher")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ e: NSEvent) {
        if e.type == .keyDown, onKey?(e) == true { return }
        super.sendEvent(e)
    }

    override func resignKey() {
        super.resignKey()
        onResign?()
    }
}

@MainActor
final class SwitcherController: ObservableObject {
    static let shared = SwitcherController()
    static let size = NSSize(width: 640, height: 452)

    @Published var query = "" { didSet { if query != oldValue { selected = nil; message = nil } } }
    /// The selected row's id (`SwitcherEntry.id`); nil means the first row.
    @Published var selected: String?
    /// A line in the footer instead of the key hints: what was copied, or why Orca could not open the agent.
    @Published var message: (text: String, danger: Bool)?
    @Published var busy = false
    /// Bumped on every show, so the search field takes the focus again.
    @Published var shown = 0

    private var panel: SwitcherPanel?
    private let store = BoardStore.shared
    private let prefs = Prefs.shared

    var isVisible: Bool { panel?.isVisible ?? false }

    var entries: [SwitcherEntry] {
        switcherEntries(store.snapshot, store.fam, host: prefs.host, floating: prefs.floatingChats, query: query, recent: prefs.recentOpened)
    }

    var current: SwitcherEntry? {
        let list = entries
        return list.first { $0.id == selected } ?? list.first
    }

    func toggle() { isVisible ? close() : show() }

    /// `needsYou`: the menu-bar click, with the first agent that needs you selected.
    func show(needsYou: Bool = false) {
        let p = panel ?? makePanel()
        panel = p
        query = ""
        selected = needsYou ? firstNeedsYou(entries)?.id : nil
        message = nil
        busy = false
        p.appearance = NSApp.appearance
        p.setFrame(Self.frame(on: Self.mouseScreen()), display: false)
        p.makeKeyAndOrderFront(nil)
        shown += 1
        if store.loaded { Task { await store.refresh() } }
    }

    func close() {
        guard let p = panel, p.isVisible else { return }
        p.orderOut(nil)
        // When Agent Board was the app in front, give the keyboard back to the board window.
        if NSApp.isActive, let w = WindowHub.shared.window, w.isVisible { w.makeKey() }
    }

    private func makePanel() -> SwitcherPanel {
        let p = SwitcherPanel()
        let root = SwitcherView().environmentObject(self).environmentObject(store).environmentObject(prefs)
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: Self.size)
        p.contentView = host
        p.onKey = { [weak self] e in self?.handle(e) ?? false }
        p.onResign = { [weak self] in self?.close() }
        return p
    }

    static func mouseScreen() -> NSScreen {
        let m = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Centred across, a little above the middle (where Spotlight sits), on the screen with the mouse.
    static func frame(on screen: NSScreen) -> NSRect {
        let v = screen.visibleFrame
        let x = v.midX - size.width / 2
        let y = v.minY + v.height * 0.56 - size.height / 2
        return NSRect(x: x.rounded(), y: max(v.minY, y).rounded(), width: size.width, height: size.height)
    }

    // MARK: Keys

    enum Key: UInt16 { case enter = 36, keypadEnter = 76, esc = 53, down = 125, up = 126, pageDown = 121, pageUp = 116, c = 8, r = 15 }

    /// ↑/↓ move, Enter opens, ⌘Enter opens and brings Orca to the front, ⌘R replies from the board, ⌘C copies the Orca session id (unless text
    /// is selected in the field), Esc closes. Everything else goes to the search field.
    func handle(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if let z = zoomAction(e) { prefs.zoom(z); return true }
        switch Key(rawValue: e.keyCode) {
        case .esc: close(); return true
        case .down where mods.isEmpty: move(1); return true
        case .up where mods.isEmpty: move(-1); return true
        case .pageDown where mods.isEmpty: move(7); return true
        case .pageUp where mods.isEmpty: move(-7); return true
        case .enter, .keypadEnter:
            if mods.isEmpty || mods == .command { openCurrent(front: mods == .command) }
            return true
        case .r where mods == .command:
            replyCurrent(); return true
        case .c where mods == .command:
            if let t = panel?.firstResponder as? NSTextView, t.selectedRange().length > 0 { return false }
            copyCurrent(); return true
        default:
            if mods == .control, let ch = e.charactersIgnoringModifiers {
                if ch == "n" { move(1); return true }
                if ch == "p" { move(-1); return true }
            }
            return false
        }
    }

    func move(_ delta: Int) {
        let list = entries
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == current?.id } ?? 0
        selected = list[min(list.count - 1, max(0, i + delta))].id
    }

    func openCurrent(front: Bool, entry: SwitcherEntry? = nil) {
        guard let e = entry ?? current, !busy else { return }
        selected = e.id
        busy = true
        message = (L("Opening in Orca…"), false)
        Task {
            // A project or workspace shows its newest agent's tab when it has one (that also focuses the workspace).
            let ok = await store.open(e.agent ?? latestOf(e.ws), in: e.ws, bringToFront: front ? true : nil, remember: e.id)
            busy = false
            if ok { close() } else { message = (store.toast?.text ?? L("Orca could not open this agent."), true) }
        }
    }

    /// ⌘R: shows the board, selects the chat's card (clearing the board's search when it hides the card) and opens
    /// its reply field. Nothing is sent from here.
    func replyCurrent() {
        guard let e = current else { return }
        guard let a = e.agent else { message = (L("Projects and workspaces have no chat to reply to."), true); return }
        guard canReply(a) else { message = (L("Only chats take a reply; this is a terminal agent."), true); return }
        let stop = NavStop.card(agent: a.id, ws: e.ws.id)
        if !store.stops.contains(stop) && store.searching { store.search = "" }
        guard store.stops.contains(stop) else { message = (L("The board's filters or profile hide this chat: turn them off or pick All to reply from its card."), true); return }
        close()
        WindowHub.shared.show()
        store.selection = stop
        // With a suggestion the field opens with it, all selected (like the card's suggestion line); a chat blocked
        // on a prompt keeps it as ghost text in the field.
        let s = store.suggestion(for: a)
        store.openReply(a, prefill: showsSuggestionLine(a, e.ws, suggestion: s, replyOpen: false) ? s : nil)
    }

    func copyCurrent() {
        guard let e = current else { return }
        guard let a = e.agent else { message = (L("Projects and workspaces have no Orca session id."), true); return }
        guard let ref = orcaSessionRef(a) else { message = (NO_ORCA_SESSION, true); return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(ref, forType: .string)
        message = (L("Copied %@", ref), false)
    }
}

// MARK: The view

struct SwitcherView: View {
    /// This view sets `\.zoom` for its content, so it reads the pref itself.
    private var z: CGFloat { prefs.zoomScale }
    @EnvironmentObject var ctl: SwitcherController
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    @FocusState private var focus: Bool

    var body: some View {
        let list = ctl.entries
        let current = list.first { $0.id == ctl.selected } ?? list.first
        VStack(spacing: 0) {
            HStack(spacing: 12 * z) {
                PhosphorIcon.magnifyingGlass.image(20).foregroundStyle(Theme.mutedForeground)
                TextField(L("Jump to an agent, project or workspace"), text: $ctl.query)
                    .textFieldStyle(.plain).font(Theme.Fonts.inter(18)).focused($focus)
                    .frame(height: Theme.Fonts.inter(18).lineHeight(z))
                if !prefs.host.isEmpty { HostBadge(host: prefs.host).help(L("Only %@: the board's host picker", prefs.host)) }
            }
            .padding(.horizontal, 18 * z).frame(height: 58 * z)
            Hairline()
            if list.isEmpty {
                VStack(spacing: 6 * z) {
                    Text(!store.loaded ? L("loading…") : ctl.query.isEmpty ? L("Nothing to show yet.") : L("Nothing matches “%@”.", ctl.query))
                        .font(Theme.Fonts.body).foregroundStyle(Theme.mutedForeground)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2 * z) {
                            let shown = Array(list.prefix(300))
                            let labelled = shown.contains { $0.section == .recent }
                            ForEach(Array(shown.enumerated()), id: \.element.id) { i, e in
                                if labelled, i == 0 || shown[i - 1].section != e.section { SectionLabel(section: e.section, first: i == 0) }
                                SwitcherRow(entry: e, selected: e.id == current?.id)
                                    .id(e.id)
                                    .onTapGesture { ctl.openCurrent(front: false, entry: e) }
                            }
                        }
                        .padding(8 * z)
                    }
                    .onChange(of: ctl.selected) { _, id in if let id { proxy.scrollTo(id) } }
                    .onChange(of: ctl.query) { _, _ in if let f = list.first { proxy.scrollTo(f.id, anchor: .top) } }
                }
            }
            Hairline()
            footer(count: list.count)
        }
        .overlay(alignment: .bottom) { ZoomBadge(percent: prefs.zoom).padding(.bottom, 48 * z) }
        .frame(width: SwitcherController.size.width, height: SwitcherController.size.height)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.input, lineWidth: 1))
        .agentBoardTheme()
        .onAppear { focus = true }
        .onChange(of: ctl.shown) { _, _ in focus = true }
        .environment(\.zoom, prefs.zoomScale)
    }

    private func footer(count: Int) -> some View {
        HStack(spacing: 14 * z) {
            if let m = ctl.message {
                Text(m.text).foregroundStyle(m.danger ? Theme.failed : Theme.mutedForeground).lineLimit(1).truncationMode(.middle)
            } else {
                // Zoomed in, the hints that fit: the rarer ones give way first.
                ViewThatFits(in: .horizontal) {
                    hints(["↑↓", "↩", "⌘↩", "⌘R", "⌘C", "esc"])
                    hints(["↑↓", "↩", "⌘R", "⌘C", "esc"])
                    hints(["↑↓", "↩", "⌘R", "esc"])
                    hints(["↩", "esc"])
                }
            }
            Spacer(minLength: 8 * z)
            Text(L(count == 1 ? "%d result" : "%d results", count)).foregroundStyle(Theme.mutedForeground).lineLimit(1).fixedSize()
        }
        .font(Theme.Fonts.meta)
        .padding(.horizontal, 16 * z).frame(height: 36 * z)
    }

    private func hints(_ keys: [String]) -> some View {
        let what = ["↑↓": L("move"), "↩": L("open"), "⌘↩": L("open and show Orca"), "⌘R": L("reply"), "⌘C": L("copy id"), "esc": L("close")]
        return HStack(spacing: 14 * z) { ForEach(keys, id: \.self) { hint($0, what[$0] ?? "") } }
    }

    private func hint(_ key: String, _ what: String) -> some View {
        HStack(spacing: 5 * z) {
            Text(key).font(Theme.Fonts.metaMedium).foregroundStyle(Theme.foreground)
            Text(what).foregroundStyle(Theme.mutedForeground)
        }.lineLimit(1).fixedSize()
    }
}

/// The small label above each block of the list when it has a Recent block: Needs you, Recent, Agents.
struct SectionLabel: View {
    @Environment(\.zoom) private var z
    let section: SwitcherSection
    let first: Bool
    var body: some View {
        Text(section == .needsYou ? L("Needs you") : section == .recent ? L("Recent") : L("Agents"))
            .font(Theme.Fonts.metaMedium).foregroundStyle(Theme.mutedForeground)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12 * z).padding(.top, (first ? 4 : 10) * z).padding(.bottom, 2 * z)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SwitcherRow: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    let entry: SwitcherEntry
    let selected: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12 * z) {
            if let a = entry.agent { agentRow(a) } else { placeRow }
        }
        .padding(.horizontal, 12 * z).padding(.vertical, 9 * z)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
            .fill(selected ? Theme.muted : hover ? Theme.cardHover : Color.clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func agentRow(_ a: BoardAgent) -> some View {
        let w = entry.ws
        let status = cardEmphasis(store.fam, a, w)
        StatusIcon(status: status)
        VStack(alignment: .leading, spacing: 3 * z) {
            Text(a.title ?? a.prompt ?? L("(untitled)"))
                .font(status == .done ? Theme.Fonts.cardTitleCalm : Theme.Fonts.cardTitle)
                .foregroundStyle(status == .done ? Theme.mutedForeground : Theme.foreground)
                .lineLimit(1).truncationMode(.tail)
            if let s = store.suggestion(for: a) {
                SuggestionText(text: s.text).help(L("Suggested reply: %@. ⌘R opens the reply field with it.", s.text))
            }
            detail(w.floating ? entry.project : "\(entry.project) / \(w.name)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Text(ago(a.updatedAt, now: store.now)).font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground)
    }

    /// A project (folder icon, opens its main workspace) or a workspace with no chat (branch icon).
    @ViewBuilder private var placeRow: some View {
        let w = entry.ws, project = entry.kind == .project
        (project ? PhosphorIcon.folder : PhosphorIcon.gitBranch).image(16).foregroundStyle(Theme.mutedForeground)
            .frame(width: 20 * z, height: 20 * z)
        VStack(alignment: .leading, spacing: 3 * z) {
            Text(project ? entry.project : w.name)
                .font(Theme.Fonts.cardTitle).foregroundStyle(Theme.foreground)
                .lineLimit(1).truncationMode(.tail)
            let branch = shortBranch(w.branch)
            detail(project ? [w.repo, branch].filter { !$0.isEmpty }.joined(separator: " · ")
                           : [entry.project, branch == w.name ? "" : branch].filter { !$0.isEmpty }.joined(separator: " / "))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Text(project ? L("project") : L("workspace")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
    }

    private func detail(_ text: String) -> some View {
        HStack(spacing: 8 * z) {
            if entry.ws.isBot { BotAvatarView(avatar: entry.ws.avatar, name: entry.ws.bot ?? entry.ws.name, size: 16) }
            Text(text)
                .font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground)
                .lineLimit(1).truncationMode(.middle)
            HostBadge(host: entry.ws.host, fill: selected ? Theme.accent : Theme.muted).layoutPriority(1)
        }
    }
}
