import SwiftUI
import AgentBoardCore

struct ContentView: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            Header()
            Hairline()
            Board()
        }
        .background(Theme.background)
        .overlay(alignment: .bottom) {
            if let t = store.toast { ToastView(toast: t).padding(.bottom, 16).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .frame(minWidth: prefs.minWidth, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
        .agentBoardTheme()
        .background(WindowConfigurator())
        .onReceive(NotificationCenter.default.publisher(for: .openAgentBoardSettings)) { _ in openSettings() }
        .sheet(item: $store.closeSheet) { req in CloseMergedSheet(request: req).environmentObject(store).agentBoardTheme() }
    }
}

struct ToastView: View {
    let toast: Toast
    var body: some View {
        let edge: Color = toast.tone == .danger ? Theme.failed : toast.tone == .warning ? Theme.waiting : Theme.input
        Text(toast.text).font(Theme.Fonts.meta).foregroundStyle(Theme.foreground)
            .multilineTextAlignment(.leading).lineLimit(4)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(edge, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .padding(.horizontal, 16)
    }
}

struct Header: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs

    var body: some View {
        let counts = filterCounts(store.snapshot, store.fam, store.query)
        let runs = store.view == .runs ? store.runsContentNow.counts : RunsFilterCounts()
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Text("Agent Board").font(Theme.Fonts.windowTitle).lineLimit(1).fixedSize()
                    Spacer(minLength: 8)
                    SegmentedControl(items: ViewName.allCases, selection: $store.view)
                }
                HStack { Spacer(minLength: 0); SegmentedControl(items: ViewName.allCases, selection: $store.view) }
            }
            HStack(spacing: 4) {
                SearchField(text: $store.search, focusToken: store.focusSearch,
                            placeholder: store.view == .runs ? L("Search Runs, tasks, branches or PRs") : L("Search agents, projects or messages"))
                HostPicker()
                IconButton(icon: .slidersHorizontal, help: elementsTooltip(prefs.hidden), on: prefs.elementsOpen,
                           tint: prefs.hidden.isEmpty || prefs.elementsOpen ? nil : Theme.primary) {
                    withAnimation(.easeOut(duration: 0.18)) { prefs.elementsOpen.toggle() }
                }
                IconButton(icon: .arrowsClockwise, help: L("Refresh")) { Task { await store.refreshNow() } }
            }
            if prefs.elementsOpen { ElementsPanel().transition(.opacity.combined(with: .move(edge: .top))) }
            if store.view == .runs {
                // The Runs view's own pills: Needs you and Running count tasks' workers; Review is only here.
                FlowRow(spacing: 8, lineSpacing: 8) {
                    FilterPill(label: L("Needs you"), icon: .handPalm, tint: Theme.waiting, count: runs.needsMe, on: prefs.filters.needsMe) { prefs.filters.needsMe.toggle() }
                    FilterPill(label: L("Running"), icon: .circleNotch, tint: Theme.working, count: runs.running, on: prefs.filters.running) { prefs.filters.running.toggle() }
                    FilterPill(label: L("Review"), icon: .eye, tint: Theme.unread, count: runs.review, on: prefs.filters.review) { prefs.filters.review.toggle() }
                        .help(L("Workers that finished with an open pull request, waiting for you to review or merge it"))
                    RecentPill()
                }
            } else {
                FlowRow(spacing: 8, lineSpacing: 8) {
                    FilterPill(label: L("Needs you"), icon: .handPalm, tint: Theme.waiting, count: counts.needsMe, on: prefs.filters.needsMe,
                               help: staleCountNote(store.snapshot)) { prefs.filters.needsMe.toggle() }
                    FilterPill(label: L("Running"), icon: .circleNotch, tint: Theme.working, count: counts.running, on: prefs.filters.running) { prefs.filters.running.toggle() }
                    FilterPill(label: L("Unread"), icon: .bellSimple, tint: Theme.unread, count: counts.unread, on: prefs.filters.unread) { prefs.filters.unread.toggle() }
                    if store.view == .list { FilterPill(label: L("Hide children"), on: prefs.filters.hideChildren) { prefs.filters.hideChildren.toggle() } }
                    FilterPill(label: L("Hide idle"), on: prefs.filters.hideIdle) { prefs.filters.hideIdle.toggle() }
                    RecentPill()
                }
            }
            HealthStrip()
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 16)
    }
}

/// "Recent · 7d": a click toggles it, a right-click picks the period (and turns it on).
struct RecentPill: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        FilterPill(label: L("Recent · %dd", prefs.filters.recentDays), on: prefs.filters.recent) { prefs.filters.recent.toggle() }
            .contextMenu {
                ForEach(RECENT_PERIODS, id: \.self) { d in
                    Button { prefs.filters.recentDays = d; prefs.filters.recent = true } label: {
                        Text(verbatim: (prefs.filters.recentDays == d ? "✓ " : "") + recentPeriodLabel(d))
                    }
                }
            }
            .help(L("Click to hide workspaces with no activity in the last %@. Right-click to change the period. Anything that needs you or runs always shows.", recentPeriodLabel(prefs.filters.recentDays)))
    }
}

/// Scroll ids of the board's direct children (sections and workspace blocks), next to the stops' own ids.
func sectionId(_ key: String) -> String { "section:\(key)" }
func blockId(_ wsId: String) -> String { "block:\(wsId)" }

/// The stops drawn right now (cards and headers appear and disappear as the lazy board scrolls). Plain state, not
/// published: it only decides how to scroll.
@MainActor enum Realized { static var ids = Set<String>() }

/// The keyboard selection's look: a ring in the focus colour of the search field, on the hover background. No
/// coloured bar.
struct SelectionRing: ViewModifier {
    let selected: Bool
    let radius: CGFloat
    func body(content: Content) -> some View {
        content.overlay {
            if selected {
                RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.primary.opacity(0.55), lineWidth: 1.5)
            }
        }
    }
}

func recentPeriodLabel(_ d: Int) -> String { d == 1 ? L("1 day") : L("%d days", d) }

struct HostPicker: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    @State private var hover = false
    var body: some View {
        Menu {
            Button(L("All hosts")) { prefs.host = "" }
            Divider()
            ForEach(store.snapshot.hosts, id: \.self) { h in
                Button { prefs.host = h } label: { Text(verbatim: (prefs.host == h ? "✓ " : "") + h) }
            }
        } label: {
            PhosphorIcon.desktop.image(16)
                .foregroundStyle(prefs.host.isEmpty ? (hover ? Theme.foreground : Theme.mutedForeground) : Theme.primary)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(!prefs.host.isEmpty ? Theme.accent : (hover ? Theme.muted : Color.clear)))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .help(prefs.host.isEmpty ? L("Filter by host: all hosts") : L("Filter by host: %@", prefs.host))
    }
}

struct SearchField: View {
    @Binding var text: String
    /// Changes when ⌘F asks for the focus.
    var focusToken = 0
    var placeholder = L("Search agents, projects or messages")
    @FocusState private var focus: Bool
    var body: some View {
        HStack(spacing: 8) {
            PhosphorIcon.magnifyingGlass.image(16).foregroundStyle(Theme.mutedForeground)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain).font(Theme.Fonts.body).focused($focus)
            if !text.isEmpty {
                Button { text = "" } label: { PhosphorIcon.xCircle.image(16).foregroundStyle(Theme.mutedForeground) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(focus ? Theme.primary.opacity(0.6) : Theme.input, lineWidth: 1))
        .onChange(of: focusToken) { _, _ in focus = true }
    }
}

struct ElementsPanel: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        let n = prefs.hidden.count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(n > 0 ? L("Card elements · %d hidden", n) : L("Card elements")).font(Theme.Fonts.bodyMedium)
                Spacer()
                Button(L("Show all")) { prefs.hidden = [] }.disabled(n == 0)
                Button(L("Done")) { withAnimation { prefs.elementsOpen = false } }
            }
            .buttonStyle(.plain).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 8) {
                ForEach(CardElement.allCases, id: \.self) { e in
                    Toggle(isOn: Binding(get: { !prefs.hidden.contains(e) }, set: { on in if on { prefs.hidden.remove(e) } else { prefs.hidden.insert(e) } })) {
                        Text(e.label).font(Theme.Fonts.meta).foregroundStyle(Theme.foreground)
                    }.toggleStyle(.checkbox)
                }
            }
            Text(L("The status icon and the title always show.")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct Board: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs

    var body: some View {
        let snap = store.snapshot, f = store.fam
        let content = boardContent(snap, f, store.query, pinBots: prefs.showBotsBoard)
        let vis = content.visible
        let count = vis.reduce(0) { $0 + $1.agents.count }
        let runs = store.view == .runs ? store.runsContentNow : RunsContent()
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(snap.notices, id: \.self) { Banner(text: $0, tone: Theme.waiting) }
                if !snap.errors.isEmpty { Banner(text: snap.errors.joined(separator: "\n"), tone: Theme.failed) }
                ForEach(store.orphanReplies, id: \.id) { o in OrphanReplyBanner(id: o.id, title: o.title, text: o.text, error: o.error) }
                if store.view == .runs {
                    ForEach(store.runsErrors, id: \.self) { Banner(text: L("Runs: %@", $0), tone: Theme.failed) }
                    HStack {
                        Text(runsCountText(runs.groups.count, runs.groups.reduce(0) { $0 + $1.items.count })).lineLimit(1)
                        CollapseAllButton(keys: runs.groupKeys)
                        Spacer()
                        Text(runsUpdatedText)
                    }
                    .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).padding(.horizontal, 4).padding(.bottom, 2)
                } else {
                HStack {
                    Text(L("%d agents · %d workspaces", count, vis.count)).lineLimit(1)
                    if store.view == .projects { CollapseAllButton(keys: content.groupKeys) }
                    Spacer()
                    CloseMergedButton()
                    Text(updatedText)
                }
                .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).padding(.horizontal, 4).padding(.bottom, 2)
                }

                if let bots = content.pinned { ProjectSection(group: bots).id(sectionId(bots.key)) }
                switch store.view {
                case .list:
                    ForEach(content.list) { it in
                        AgentCard(agent: it.agent, ws: it.ws.ws, allAgents: it.ws.allAgents)
                    }
                case .tree:
                    ForEach(content.tree) { n in WorkspaceBlock(node: n, showProject: true).id(blockId(n.ws.ws.id)) }
                case .projects:
                    ForEach(content.projects) { g in ProjectSection(group: g).id(sectionId(g.key)) }
                case .runs:
                    ForEach(runs.groups) { g in RunSection(group: g).id(sectionId(g.key)) }
                    ShowOlderRow(older: runs.older)
                    if runs.groups.isEmpty {
                        Text(!store.runsLoaded ? L("Reading Runs…") : store.searching || prefs.filters.needsMe || prefs.filters.running || prefs.filters.review
                             ? L("Nothing matches these filters.") : L("No Runs in the last %@.", recentPeriodLabel(store.runsQuery.days)))
                            .foregroundStyle(Theme.mutedForeground).frame(maxWidth: .infinity).padding(.vertical, 30)
                    }
                }
                if vis.isEmpty && store.loaded && store.view != .runs {
                    Text(snap.workspaces.isEmpty ? L("Nothing to show yet.") : L("Nothing matches these filters."))
                        .foregroundStyle(Theme.mutedForeground).frame(maxWidth: .infinity).padding(.vertical, 30)
                }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 28)
        }
        .background(Theme.background)
        .onChange(of: store.selection) { _, sel in
            guard let sel else { return }
            reveal(sel, content: content, proxy: proxy)
        }
        }
        .overlay { if !store.loaded { ProgressView().controlSize(.small) } }
    }

    /// Scrolls the selection into view (the least scrolling that shows it). The board's stack is lazy and only
    /// knows its direct children until they are drawn, so a card not drawn yet is reached through its section or
    /// workspace block first.
    private func reveal(_ sel: NavStop, content: BoardContent, proxy: ScrollViewProxy) {
        let target = sel.id
        if Realized.ids.contains(target) {
            withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(target) }
            return
        }
        var container: String?
        switch sel {
        case .group(let k): container = sectionId(k)
        case .card(_, let wid):
            if content.pinned?.nodes.contains(where: { $0.ws.ws.id == wid }) == true { container = sectionId(BOTS_PROJECT) }
            else if store.view == .tree { container = blockId(wid) }
            else if store.view == .projects, let g = content.projects.first(where: { $0.nodes.contains { $0.ws.ws.id == wid } }) { container = sectionId(g.key) }
            else if store.view == .runs, let g = store.runsContentNow.groups.first(where: { g in
                g.coordinator?.ws.id == wid || g.items.contains { $0.ws?.id == wid } }) { container = sectionId(g.key) }
        }
        if let container { proxy.scrollTo(container, anchor: .top) }
        DispatchQueue.main.async { proxy.scrollTo(target) }
    }

    private var runsUpdatedText: String {
        if !store.runsLoaded { return L("loading…") }
        return L("updated %@", ago(store.runsAt, now: store.now))
    }

    private var updatedText: String {
        if store.refreshing && !store.loaded { return L("loading…") }
        if !store.loaded { return "" }
        return L("updated %@", ago(store.snapshot.at, now: store.now))
    }
}

/// "Collapse all" / "Expand all" for the visible project groups, in the quiet meta style of the Elements panel buttons.
struct CollapseAllButton: View {
    @EnvironmentObject var prefs: Prefs
    let keys: [String]
    @State private var hover = false
    var body: some View {
        if !keys.isEmpty {
            let collapsed = allCollapsed(keys: keys, closed: prefs.closedGroups)
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { prefs.closedGroups = toggleAll(keys: keys, closed: prefs.closedGroups) }
            } label: {
                HStack(spacing: 4) {
                    (collapsed ? PhosphorIcon.caretDown : PhosphorIcon.caretRight).image(12)
                    Text(collapsed ? L("Expand all") : L("Collapse all"))
                }
                .lineLimit(1).fixedSize()
                .font(Theme.Fonts.meta).foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }
            .padding(.leading, 8)
        }
    }
}

/// "Close 3 merged": shown only when at least one worktree can be closed; opens the confirmation sheet.
struct CloseMergedButton: View {
    @EnvironmentObject var store: BoardStore
    @State private var hover = false
    var body: some View {
        let n = store.closableCount
        if n > 0 {
            Button { Task { await store.openCloseSheet() } } label: {
                HStack(spacing: 4) {
                    PhosphorIcon.broom.image(14)
                    Text(L("Close %d merged", n))
                }
                .lineLimit(1).fixedSize()
                .font(Theme.Fonts.meta).foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }
            .help(L("Close the worktrees whose pull requests are all merged and that have no uncommitted changes"))
            .padding(.trailing, 8)
        }
    }
}

/// "Show 3 more" / "Show less" under a bot's chats, in the quiet meta style of "Collapse all".
struct ShowMoreButton: View {
    let text: String
    let expanded: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                (expanded ? PhosphorIcon.caretDown : PhosphorIcon.caretRight).image(12)
                Text(text)
            }
            .font(Theme.Fonts.meta).foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .padding(.leading, 6)
    }
}

struct Banner: View {
    let text: String
    let tone: Color
    var body: some View {
        Text(text).font(Theme.Fonts.meta).foregroundStyle(tone).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct ProjectSection: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let group: ProjectGroup
    @State private var hover = false

    /// The project name is never the part that gives way: host badges go first, then the age, and the status counts last.
    private func groupHeader(closed: Bool, hosts: Bool, age: Bool) -> some View {
        HStack(spacing: 8) {
            (closed ? PhosphorIcon.caretRight : PhosphorIcon.caretDown).image(14).foregroundStyle(Theme.mutedForeground).frame(width: 14)
            Text(group.name).font(Theme.Fonts.headline).lineLimit(1).truncationMode(.tail)
            if hosts { ForEach(group.hosts, id: \.self) { HostBadge(host: $0) } }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                ForEach(group.statusCounts.shown, id: \.status) { StatusCountPair(status: $0.status, count: $0.count) }
            }
            if age {
                Text(L("%d ws · %@", group.nodes.count, ago(group.lastAt, now: store.now))).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).lineLimit(1)
            }
        }
    }

    private var stop: NavStop { .group(group.key) }

    var body: some View {
        let closed = prefs.closedGroups.contains(group.key)
        let selected = store.selection == stop
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                groupHeader(closed: closed, hosts: true, age: true)
                groupHeader(closed: closed, hosts: false, age: true)
                groupHeader(closed: closed, hosts: false, age: false)
            }
            .padding(.horizontal, 4).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover || selected ? Theme.muted : Color.clear))
            .modifier(SelectionRing(selected: selected, radius: 8))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture {
                store.selection = stop
                withAnimation(.easeInOut(duration: 0.2)) {
                    if closed { prefs.closedGroups.remove(group.key) } else { prefs.closedGroups.insert(group.key) }
                }
            }
            .id(stop.id)
            .onAppear { Realized.ids.insert(stop.id) }
            .onDisappear { Realized.ids.remove(stop.id) }
            if !closed {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(group.nodes) { WorkspaceBlock(node: $0, showProject: false, limitBotChats: group.key == BOTS_PROJECT) }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.bottom, 8)
        .clipped()
    }
}

/// "2 [icon]": how many agents of a project are in one state. Static icons, no spinner.
struct StatusCountPair: View {
    let status: CardStatus
    let count: Int
    private var label: String {
        switch status {
        case .working: L("%d running", count)
        case .waiting: L(count > 1 ? "%d need you" : "%d needs you", count)
        case .failed: L("%d failed", count)
        case .unread: L("%d unread", count)
        case .done: L("%d finished", count)
        }
    }
    var body: some View {
        HStack(spacing: 3) {
            Text("\(count)").font(Theme.Fonts.metaMedium)
            statusIcon(status).image(14)
        }
        .foregroundStyle(Theme.tint(status)).lineLimit(1).fixedSize()
        .help(label).accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}

/// A workspace header with its agent cards (Projects and Tree views).
struct WorkspaceBlock: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let node: TreeNode
    let showProject: Bool
    /// In the Bots group: a bot shows its newest chats (and any that need you or run) until "Show N more".
    var limitBotChats = false
    @State private var hover = false

    var body: some View {
        let w = node.ws.ws, snap = store.snapshot
        VStack(alignment: .leading, spacing: 8) {
            if let fp = node.foreignParent {
                Text(L("child of %@", fp)).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
            }
            HStack(spacing: 8) {
                if w.unread { Circle().fill(Theme.unread).frame(width: 8, height: 8) }
                (w.isBot ? PhosphorIcon.folder : w.isMain ? PhosphorIcon.house : PhosphorIcon.gitBranch).image(14)
                Text((showProject ? "\(snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo) / " : "") + w.name)
                    .font(Theme.Fonts.mono(12)).foregroundStyle(Theme.foreground).lineLimit(1)
                HostBadge(host: w.host, stale: w.staleSince != nil)
                Spacer(minLength: 4)
                if !w.prs.isEmpty { PrBadges(prs: w.prs) }
                if let k = w.kanban, k != "in-progress" { Tag(text: k) }
                if w.pinned { PhosphorIcon.pushPin.image(14) }
                Text(ago(w.lastAt, now: store.now)).font(Theme.Fonts.mono(12))
            }
            .foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.muted : Color.clear))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { Task { await store.open(w.agents.first, in: w) } }
            .contextMenu {
                if let a = w.agents.first, canMarkRead(a, w) {
                    Button(L("Mark workspace as read")) { Task { await store.markRead(w) } }
                }
                if canCopyPath(w) { Button(L("Copy workspace path")) { store.copy(w.path, what: L("workspace path")) } }
                if store.closeRow(w)?.eligible == true {
                    Divider()
                    Button(L("Close worktree…")) { Task { await store.openCloseSheet(only: w.id) } }
                }
            }
            .help(w.staleSince.map { staleTooltip(host: w.host, since: $0) } ?? L("Open workspace in Orca"))
            if node.ws.agents.isEmpty {
                Text(L("no open agent")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).padding(.leading, 6)
            } else {
                let key = botKey(w)
                let expanded = prefs.expandedBots.contains(key)
                let chats = limitBotChats
                    ? botChats(store.fam, node.ws, expanded: expanded, searching: !store.search.trimmingCharacters(in: .whitespaces).isEmpty)
                    : BotChats(shown: node.ws.agents, hidden: 0)
                VStack(spacing: 10) {
                    ForEach(chats.shown) { AgentCard(agent: $0, ws: w, allAgents: node.ws.allAgents) }
                }.environment(\.cardContext, .grouped)
                if chats.hidden > 0 {
                    ShowMoreButton(text: expanded ? L("Show less") : L("Show %d more", chats.hidden), expanded: expanded) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            if expanded { prefs.expandedBots.remove(key) } else { prefs.expandedBots.insert(key) }
                        }
                    }
                }
            }
        }
        .opacity(w.staleSince != nil ? 0.7 : 1)
        .padding(.leading, CGFloat(node.depth) * 18)
        .overlay(alignment: .leading) {
            if node.depth > 0 { Hairline(axis: .vertical).padding(.leading, CGFloat(node.depth) * 18 - 9) }
        }
    }
}

/// A reply whose chat left the board before it was sent: its text stays here until copied or discarded.
struct OrphanReplyBanner: View {
    @EnvironmentObject var store: BoardStore
    let id: String
    let title: String
    let text: String
    var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                PhosphorIcon.warningCircle.image(14).padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("“%@” is no longer on the board and your reply did not reach it:", title))
                    if let error { Text(error).foregroundStyle(Theme.mutedForeground) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .font(Theme.Fonts.meta).foregroundStyle(Theme.waiting)
            Text(text).font(Theme.Fonts.body).foregroundStyle(Theme.foreground).textSelection(.enabled)
                .lineLimit(6).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Spacer()
                QuietButton(title: L("Discard")) { store.cancelReply(id) }
                QuietButton(title: L("Copy text")) { store.copy(text, what: L("the reply")) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}
