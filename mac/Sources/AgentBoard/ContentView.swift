import SwiftUI
import AgentBoardCore

struct ContentView: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            Header().zIndex(1)
            Hairline()
            Board().overlay(alignment: .top) { ZoomBadge(percent: prefs.zoom).padding(.top, 12) }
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
        .environment(\.zoom, prefs.zoomScale)
    }
}

/// "125%" for about a second after a zoom change, as browsers show it. It never takes a click.
struct ZoomBadge: View {
    let percent: Int
    @State private var shown = false
    @State private var hide: Task<Void, Never>?
    var body: some View {
        Group {
            if shown {
                Text(verbatim: "\(percent)%").font(Theme.Fonts.bodyMedium).foregroundStyle(Theme.foreground).monospacedDigit()
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.card))
                    .overlay(Capsule().strokeBorder(Theme.input, lineWidth: 1))
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    .transition(.opacity)
                    .accessibilityLabel(L("Zoom %d%%", percent))
            }
        }
        .environment(\.zoom, 1)
        .allowsHitTesting(false)
        .onChange(of: percent) { _, _ in
            withAnimation(.easeOut(duration: 0.1)) { shown = true }
            hide?.cancel()
            hide = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1000))
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.2)) { shown = false }
            }
        }
    }
}

struct ToastView: View {
    @Environment(\.zoom) private var z
    let toast: Toast
    var body: some View {
        let edge: Color = toast.tone == .danger ? Theme.failed : toast.tone == .warning ? Theme.waiting : Theme.input
        Text(toast.text).font(Theme.Fonts.meta).foregroundStyle(Theme.foreground)
            .multilineTextAlignment(.leading).lineLimit(4)
            .padding(.horizontal, 16 * z).padding(.vertical, 10 * z)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(edge, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .padding(.horizontal, 16 * z)
    }
}

struct Header: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs

    private var gear: some View {
        IconButton(icon: .gear, help: elementsTooltip(prefs.hidden), on: prefs.elementsOpen,
                   tint: prefs.hidden.isEmpty || prefs.elementsOpen ? nil : Theme.primary, size: HEADER_CONTROL_HEIGHT) {
            withAnimation(.easeOut(duration: 0.18)) { prefs.elementsOpen.toggle() }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12 * z) {
            // The profile picker, the view control, the machines chip and the gear; narrow, the view control gets its own row.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8 * z) {
                    ProfilePicker()
                    Spacer(minLength: 8 * z)
                    SegmentedControl(items: ViewName.allCases, selection: $store.view)
                    MachinesChipView()
                    gear
                }
                VStack(alignment: .leading, spacing: 10 * z) {
                    HStack(spacing: 8 * z) { ProfilePicker(); Spacer(minLength: 8 * z); MachinesChipView(); gear }
                    SegmentedControl(items: ViewName.allCases, selection: $store.view)
                }
            }
            .zIndex(1)
            SearchField(text: $store.search, focusToken: store.focusSearch,
                        placeholder: store.view == .runs ? L("Search Runs, tasks, branches or PRs") : L("Search agents, projects or messages"))
            if prefs.elementsOpen { ElementsPanel().transition(.opacity.combined(with: .move(edge: .top))) }
            FilterPills().zIndex(2)
        }
        .padding(.horizontal, 20 * z).padding(.top, 16 * z).padding(.bottom, 12 * z)
    }
}

/// One row (wrapping when zoomed in): the status pills, a thin divider, then the scope pills.
struct FilterPills: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs

    var body: some View {
        // Which pills, their counts and texts: Core's `boardPills`. Here only the icon and colour of each.
        let row = boardPills(view: store.view, filters: prefs.filters,
                             counts: store.view == .runs ? FilterCounts() : filterCounts(store.snapshot, store.fam, store.query),
                             runs: store.view == .runs ? store.runsContentNow.counts : RunsFilterCounts(),
                             staleNote: store.view == .runs ? nil : staleCountNote(store.snapshot))
        FlowRow(spacing: 6 * z, lineSpacing: 8 * z) {
            ForEach(row.status) { pill($0) }
            PillDivider()
            ForEach(row.scope) { pill($0) }
        }
    }

    @ViewBuilder private func pill(_ p: PillSpec) -> some View {
        if p.key == .recent {
            RecentPill(spec: p)
        } else {
            let look = Self.look(p.key)
            FilterPill(label: p.label, icon: look.icon, tint: look.tint, count: p.count, text: p.text, on: p.on, detail: p.detail, hint: p.hint,
                       slashed: p.slashed) { prefs.filters[p.key].toggle() }
        }
    }

    static func look(_ k: FilterKey) -> (icon: PhosphorIcon, tint: Color) {
        switch k {
        case .needsMe: (.handPalm, Theme.waiting)
        case .running: (.circleNotch, Theme.working)
        case .unread: (.bellSimple, Theme.unread)
        case .review: (.eye, Theme.unread)
        case .main: (.house, Theme.mutedForeground)
        case .recent: (.clock, Theme.mutedForeground)
        case .hideChildren: (.gitBranch, Theme.mutedForeground)
        case .hideIdle: (.moon, Theme.mutedForeground)
        case .hideBotHomes: (.robot, Theme.mutedForeground)
        }
    }
}

/// The clock and the period ("3d"): a click toggles it, a right-click picks the period (and turns it on).
struct RecentPill: View {
    @EnvironmentObject var prefs: Prefs
    let spec: PillSpec
    var body: some View {
        FilterPill(label: spec.label, icon: .clock, text: spec.text, on: spec.on, detail: spec.detail, hint: spec.hint) {
            prefs.filters.recent.toggle()
        }
        .contextMenu {
            ForEach(RECENT_PERIODS, id: \.self) { d in
                Button { prefs.filters.recentDays = d; prefs.filters.recent = true } label: {
                    Text(verbatim: (prefs.filters.recentDays == d ? "✓ " : "") + recentPeriodLabel(d))
                }
            }
        }
    }
}

/// "All ▾" or the active profile's name, where the title was: picks the profile the board shows.
struct ProfilePicker: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var prefs: Prefs
    @State private var hover = false
    var body: some View {
        Menu {
            ProfileMenuItems(shortcuts: true)
        } label: {
            HStack(spacing: 6 * z) {
                Text(verbatim: prefs.activeProfileName ?? L("All")).font(Theme.Fonts.windowTitle).foregroundStyle(Theme.foreground)
                    .lineLimit(1).truncationMode(.tail)
                PhosphorIcon.caretDown.image(12).foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
            }
            .padding(.horizontal, 8 * z)
            .frame(height: HEADER_CONTROL_HEIGHT * z)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.muted : Color.clear))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .padding(.leading, -8 * z)
        .onHover { hover = $0 }
        .help(L("Profile: which projects the board shows"))
        .accessibilityLabel(L("Profile: %@", prefs.activeProfileName ?? L("All")))
    }
}

/// All, each profile with a check (and its ⌘1…⌘9 shortcut), then Edit profiles…: the picker's menu and the View menu.
struct ProfileMenuItems: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    var shortcuts = false
    var body: some View {
        Toggle(L("All"), isOn: Binding(get: { prefs.activeProfile.isEmpty }, set: { if $0 { prefs.activeProfile = "" } }))
            .keyboardShortcut(shortcuts ? KeyboardShortcut("0", modifiers: [.command, .option]) : nil)
        ForEach(Array(prefs.profiles.enumerated()), id: \.element.id) { i, p in
            Toggle(isOn: Binding(get: { prefs.activeProfile == p.id }, set: { if $0 { prefs.activeProfile = p.id } })) { Text(verbatim: p.name) }
                .keyboardShortcut(shortcuts && i < 9 ? KeyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: .command) : nil)
        }
        let loose = unfiled(store.snapshot, prefs.profiles).count
        if loose > 0 {
            Toggle(isOn: Binding(get: { prefs.activeProfile == NO_PROFILE }, set: { if $0 { prefs.activeProfile = NO_PROFILE } })) {
                Text(L("No profile · %d", loose))
            }
        }
        Divider()
        Button(L("Edit profiles…")) { openProfilesSettings() }
    }
}

@MainActor func openProfilesSettings() {
    SettingsView.pendingScreen = .profiles
    NotificationCenter.default.post(name: .showSettingsScreen, object: SettingsScreen.profiles.rawValue)
    NSApp.activate(ignoringOtherApps: true)
    NotificationCenter.default.post(name: .openAgentBoardSettings, object: nil)
}

/// A check per profile: adds or removes a project (or a bot) from each.
struct ProfileToggles: View {
    @EnvironmentObject var prefs: Prefs
    let key: String
    var body: some View {
        ForEach(prefs.profiles) { p in
            Toggle(isOn: Binding(get: { p.members.contains(key) }, set: { _ in
                if let i = prefs.profiles.firstIndex(where: { $0.id == p.id }) { prefs.profiles[i] = toggleMember(prefs.profiles[i], key) }
            })) { Text(verbatim: p.name) }
        }
    }
}

/// The quiet mark of a project or bot that is in no profile: a click offers the profiles. Nothing once it is in one.
struct NoProfileMark: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var prefs: Prefs
    let key: String
    @State private var hover = false
    var body: some View {
        if inNoProfile(key, prefs.profiles) {
            Menu {
                Section(L("Put in a profile")) { ProfileToggles(key: key) }
                Divider()
                Button(L("Edit profiles…")) { openProfilesSettings() }
            } label: {
                PhosphorIcon.folderDashed.image(14)
                    .foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
                    .frame(width: 20 * z, height: 20 * z)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Theme.muted : Color.clear))
                    .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .onHover { hover = $0 }
            .help(L("In no profile. Click to put it in one."))
            .accessibilityLabel(L("In no profile"))
        }
    }
}

/// The end of the board in "No profile": the projects and bots this view does not show (no chat here, or the pills,
/// the search or the machine picker hide them), so every one the picker counts can be filed; or that none is left.
struct NoProfileRest: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let shown: Set<String>
    var body: some View {
        let loose = unfiled(store.snapshot, prefs.profiles)
        let rest = loose.filter { !shown.contains($0.key) }
        if loose.isEmpty {
            VStack(spacing: 12 * z) {
                Text(L("Every project and bot is in a profile.")).foregroundStyle(Theme.mutedForeground)
                QuietButton(title: L("Back to All")) { prefs.activeProfile = "" }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 30 * z)
        } else if !rest.isEmpty {
            Eyebrow(L("Not shown in this view")).padding(.leading, 4 * z).padding(.top, 8 * z)
            ForEach(rest) { c in
                HStack(spacing: 8 * z) {
                    (c.kind == .bot ? PhosphorIcon.robot : PhosphorIcon.folder).image(14).foregroundStyle(Theme.mutedForeground)
                    Text(verbatim: c.name).font(Theme.Fonts.bodyMedium).foregroundStyle(Theme.foreground).lineLimit(1)
                    Spacer(minLength: 4 * z)
                    NoProfileMark(key: c.key)
                }
                .padding(.horizontal, 6 * z).padding(.vertical, 4 * z)
            }
        }
    }
}

/// "Profiles ▸" with a check per profile: adds or removes a project (or a bot) from each. Nothing when there is no profile.
struct ProfilesSubmenu: View {
    @EnvironmentObject var prefs: Prefs
    let key: String
    var body: some View {
        if !prefs.profiles.isEmpty {
            Menu(L("Profiles")) {
                ProfileToggles(key: key)
                Divider()
                Button(L("Edit profiles…")) { openProfilesSettings() }
            }
        }
    }
}

/// Scroll ids of the board's direct children (sections and workspace blocks), next to the stops' own ids.
func sectionId(_ key: String) -> String { "section:\(key)" }
func blockId(_ wsId: String) -> String { "block:\(wsId)" }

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

struct SearchField: View {
    @Environment(\.zoom) private var z
    @Binding var text: String
    /// Changes when ⌘F asks for the focus.
    var focusToken = 0
    var placeholder = L("Search agents, projects or messages")
    @FocusState private var focus: Bool
    var body: some View {
        HStack(spacing: 8 * z) {
            PhosphorIcon.magnifyingGlass.image(16).foregroundStyle(Theme.mutedForeground)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain).font(Theme.Fonts.body).focused($focus)
                .frame(height: Theme.Fonts.body.lineHeight(z))
            if !text.isEmpty {
                Button { text = "" } label: { PhosphorIcon.xCircle.image(16).foregroundStyle(Theme.mutedForeground) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12 * z).padding(.vertical, 8 * z)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(focus ? Theme.primary.opacity(0.6) : Theme.input, lineWidth: 1))
        .onChange(of: focusToken) { _, _ in focus = true }
    }
}

struct ElementsPanel: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        let n = prefs.hidden.count
        VStack(alignment: .leading, spacing: 10 * z) {
            HStack {
                Text(n > 0 ? L("Card elements · %d hidden", n) : L("Card elements")).font(Theme.Fonts.bodyMedium)
                Spacer()
                Button(L("Show all")) { prefs.hidden = [] }.disabled(n == 0)
                Button(L("Done")) { withAnimation { prefs.elementsOpen = false } }
            }
            .buttonStyle(.plain).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 8 * z) {
                ForEach(CardElement.allCases, id: \.self) { e in
                    Toggle(isOn: Binding(get: { !prefs.hidden.contains(e) }, set: { on in if on { prefs.hidden.remove(e) } else { prefs.hidden.insert(e) } })) {
                        Text(e.label).font(Theme.Fonts.meta).foregroundStyle(Theme.foreground)
                    }.toggleStyle(.checkbox)
                }
            }
            Text(L("The status icon and the title always show.")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
        }
        .padding(14 * z)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct Board: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs

    var body: some View {
        let snap = store.snapshot, f = store.fam
        let content = boardContent(snap, f, store.query, pinBots: prefs.showBotsBoard)
        let runs = store.view == .runs ? store.runsContentNow : RunsContent()
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 10 * z) {
                ForEach(snap.notices, id: \.self) { Banner(text: $0, tone: Theme.waiting) }
                if !snap.errors.isEmpty { Banner(text: snap.errors.joined(separator: "\n"), tone: Theme.failed) }
                ForEach(store.orphanReplies, id: \.id) { o in OrphanReplyBanner(id: o.id, title: o.title, text: o.text, error: o.error) }
                if store.view == .runs {
                    ForEach(store.runsErrors, id: \.self) { Banner(text: L("Runs: %@", $0), tone: Theme.failed) }
                    HStack {
                        Text(runsCountText(runs.groups.count, runs.groups.reduce(0) { $0 + $1.items.count })).lineLimit(1)
                        CollapseAllButton(keys: runs.groupKeys)
                        Spacer()
                        UpdatedButton(text: runsUpdatedText)
                    }
                    .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).padding(.horizontal, 4 * z).padding(.bottom, 2 * z)
                } else {
                HStack {
                    Text(boardCountText(content)).lineLimit(1)
                    if store.view == .projects { CollapseAllButton(keys: content.groupKeys) }
                    Spacer()
                    CloseMergedButton()
                    UpdatedButton(text: updatedText)
                }
                .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).padding(.horizontal, 4 * z).padding(.bottom, 2 * z)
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
                    if prefs.activeProfile != NO_PROFILE, let e = runsEmptyState(runs, snap, loaded: store.runsLoaded, profileName: prefs.activeProfileName, scope: prefs.profileScope,
                                              searching: store.searching, filters: prefs.filters, days: store.runsQuery.days) {
                        EmptyStateView(state: e)
                    }
                }
                if store.loaded, prefs.activeProfile == NO_PROFILE {
                    NoProfileRest(shown: shownKeys(content, runs))
                } else if store.view != .runs,
                   let e = boardEmptyState(snap, content: content, loaded: store.loaded, profileName: prefs.activeProfileName, scope: prefs.profileScope) {
                    EmptyStateView(state: e)
                }
            }
            .padding(.horizontal, 16 * z).padding(.top, 14 * z).padding(.bottom, 28 * z)
        }
        .background(Theme.background)
        .onChange(of: store.selection) { _, sel in
            guard let sel else { return }
            reveal(sel, proxy: proxy)
        }
        }
        .overlay { if !store.loaded { ProgressView().controlSize(.small) } }
    }

    /// Scrolls the selection into view (the least scrolling that shows it). The board is a plain stack, so every
    /// card and header is laid out and has its id.
    private func reveal(_ sel: NavStop, proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(sel.id) }
    }

    /// The projects and bots with something in the current view.
    private func shownKeys(_ c: BoardContent, _ r: RunsContent) -> Set<String> {
        let ws = switch store.view {
        case .runs: r.groups.flatMap { g in [g.coordinator?.ws].compactMap { $0 } + g.items.compactMap(\.ws) }
        case .list: c.list.map(\.ws.ws) + (c.pinned?.nodes.map(\.ws.ws) ?? [])
        case .projects, .tree: c.visible.map(\.ws)
        }
        return Set(ws.map(profileMemberKey))
    }

    private var runsUpdatedText: String { AgentBoardCore.runsUpdatedText(loaded: store.runsLoaded, at: store.runsAt, now: store.now) }

    private var updatedText: String {
        AgentBoardCore.updatedText(loaded: store.loaded, refreshing: store.refreshing, at: store.snapshot.at, now: store.now)
    }
}

/// "updated 2m" at the end of the count row: a click refreshes now (as ⌘R does).
struct UpdatedButton: View {
    @EnvironmentObject var store: BoardStore
    let text: String
    @State private var hover = false
    var body: some View {
        Button { Task { await store.refreshNow() } } label: {
            Text(text).underline(hover).foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground).lineLimit(1).fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hover = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .help(L("Refresh now (⌘R)"))
        .accessibilityLabel(text).accessibilityHint(L("Refresh now (⌘R)"))
    }
}

/// An empty board's line. A profile that shows nothing (no project of it on the board yet, or nothing passing the
/// pills and search) also offers to edit profiles.
struct EmptyStateView: View {
    @Environment(\.zoom) private var z
    let state: EmptyState
    var body: some View {
        switch state {
        case .plain(let text):
            Text(text).foregroundStyle(Theme.mutedForeground).frame(maxWidth: .infinity).padding(.vertical, 30 * z)
        case .profile(let text):
            VStack(spacing: 12 * z) {
                Text(text).foregroundStyle(Theme.mutedForeground).multilineTextAlignment(.center)
                QuietButton(title: L("Edit profiles…")) { openProfilesSettings() }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 30 * z)
        }
    }
}

/// "Collapse all" / "Expand all" for the visible project groups, in the quiet meta style of the Elements panel buttons.
struct CollapseAllButton: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var prefs: Prefs
    let keys: [String]
    @State private var hover = false
    var body: some View {
        if !keys.isEmpty {
            let collapsed = allCollapsed(keys: keys, closed: prefs.closedGroups)
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { prefs.closedGroups = toggleAll(keys: keys, closed: prefs.closedGroups) }
            } label: {
                HStack(spacing: 4 * z) {
                    (collapsed ? PhosphorIcon.caretDown : PhosphorIcon.caretRight).image(12)
                    Text(collapsed ? L("Expand all") : L("Collapse all"))
                }
                .lineLimit(1).fixedSize()
                .font(Theme.Fonts.meta).foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }
            .padding(.leading, 8 * z)
        }
    }
}

/// "Close 3 merged": shown only when at least one worktree can be closed; opens the confirmation sheet.
struct CloseMergedButton: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @State private var hover = false
    var body: some View {
        let n = store.closableCount
        if n > 0 {
            Button { Task { await store.openCloseSheet() } } label: {
                HStack(spacing: 4 * z) {
                    PhosphorIcon.broom.image(14)
                    Text(L("Close %d merged", n))
                }
                .lineLimit(1).fixedSize()
                .font(Theme.Fonts.meta).foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }
            .help(L("Close the worktrees whose pull requests are all merged and that have no uncommitted changes"))
            .padding(.trailing, 8 * z)
        }
    }
}

/// "Show 3 more" / "Show less" under a bot's chats, in the quiet meta style of "Collapse all".
struct ShowMoreButton: View {
    @Environment(\.zoom) private var z
    let text: String
    let expanded: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4 * z) {
                (expanded ? PhosphorIcon.caretDown : PhosphorIcon.caretRight).image(12)
                Text(text)
            }
            .font(Theme.Fonts.meta).foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .padding(.leading, 6 * z)
    }
}

struct Banner: View {
    @Environment(\.zoom) private var z
    let text: String
    let tone: Color
    var body: some View {
        Text(text).font(Theme.Fonts.meta).foregroundStyle(tone).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14 * z).padding(.vertical, 10 * z)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct ProjectSection: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let group: ProjectGroup
    @State private var hover = false

    /// The project name is never the part that gives way: host badges go first, then the age, and the status counts last.
    private func groupHeader(closed: Bool, hosts: Bool, age: Bool) -> some View {
        HStack(spacing: 8 * z) {
            (closed ? PhosphorIcon.caretRight : PhosphorIcon.caretDown).image(14).foregroundStyle(Theme.mutedForeground).frame(width: 14 * z)
            Text(group.name).font(Theme.Fonts.headline).lineLimit(1).truncationMode(.tail)
            if hosts { ForEach(group.hosts, id: \.self) { HostBadge(host: $0) } }
            Spacer(minLength: 4 * z)
            HStack(spacing: 6 * z) {
                ForEach(group.statusCounts.shown, id: \.status) { StatusCountPair(status: $0.status, count: $0.count) }
            }
            if age {
                Text(L("%d ws · %@", group.nodes.count, ago(group.lastAt, now: store.now))).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).lineLimit(1)
            }
            if group.key != BOTS_PROJECT { NoProfileMark(key: group.key) }
        }
    }

    private var stop: NavStop { .group(group.key) }

    var body: some View {
        let closed = prefs.closedGroups.contains(group.key)
        let selected = store.selection == stop
        VStack(alignment: .leading, spacing: 10 * z) {
            ViewThatFits(in: .horizontal) {
                groupHeader(closed: closed, hosts: true, age: true)
                groupHeader(closed: closed, hosts: false, age: true)
                groupHeader(closed: closed, hosts: false, age: false)
            }
            .padding(.horizontal, 4 * z).padding(.vertical, 6 * z)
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
            .contextMenu { if group.key != BOTS_PROJECT { ProfilesSubmenu(key: group.key) } }
            .id(stop.id)
            if !closed {
                VStack(alignment: .leading, spacing: 10 * z) {
                    if group.key == BOTS_PROJECT {
                        ForEach(group.nodes) { BotBlock(node: $0) }
                    } else {
                        ForEach(group.nodes) { WorkspaceBlock(node: $0, showProject: false) }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.bottom, 8 * z)
        .clipped()
    }
}

/// "2 [icon]": how many agents of a project are in one state. Static icons, no spinner.
struct StatusCountPair: View {
    @Environment(\.zoom) private var z
    let status: CardStatus
    let count: Int
    private var label: String { statusCountLabel(status, count) }
    var body: some View {
        HStack(spacing: 3 * z) {
            Text("\(count)").font(Theme.Fonts.metaMedium)
            statusIcon(status).image(14)
        }
        .foregroundStyle(Theme.tint(status)).lineLimit(1).fixedSize()
        .help(label).accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}

/// A workspace header with its agent cards (Projects and Tree views).
struct WorkspaceBlock: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let node: TreeNode
    let showProject: Bool
    @State private var hover = false

    var body: some View {
        let w = node.ws.ws, snap = store.snapshot
        VStack(alignment: .leading, spacing: 8 * z) {
            if let fp = node.foreignParent {
                Text(L("child of %@", fp)).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
            }
            HStack(spacing: 8 * z) {
                if w.unread { Circle().fill(Theme.unread).frame(width: 8 * z, height: 8 * z) }
                (w.isBot ? PhosphorIcon.folder : w.isMain ? PhosphorIcon.house : PhosphorIcon.gitBranch).image(14)
                Text((showProject ? "\(snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo) / " : "") + w.name)
                    .font(Theme.Fonts.mono(12)).foregroundStyle(Theme.foreground).lineLimit(1)
                HostBadge(host: w.host, stale: w.staleSince != nil)
                Spacer(minLength: 4 * z)
                if !w.prs.isEmpty { PrBadges(prs: w.prs) }
                if let k = w.kanban, k != "in-progress" { Tag(text: k) }
                if w.pinned { PhosphorIcon.pushPin.image(14) }
                Text(ago(w.lastAt, now: store.now)).font(Theme.Fonts.mono(12))
                // Its cards carry the mark; without one, the header does.
                if showProject && node.ws.agents.isEmpty { NoProfileMark(key: profileMemberKey(w)) }
            }
            .foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
            .padding(.horizontal, 6 * z).padding(.vertical, 4 * z)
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
                ProfilesSubmenu(key: profileMemberKey(w))
            }
            .help(w.staleSince.map { staleTooltip(host: w.host, since: $0) } ?? L("Open workspace in Orca"))
            if node.ws.agents.isEmpty {
                Text(L("no open agent")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).padding(.leading, 6 * z)
            } else {
                VStack(spacing: 10 * z) {
                    ForEach(node.ws.agents) { AgentCard(agent: $0, ws: w, allAgents: node.ws.allAgents) }
                }.environment(\.cardContext, .grouped)
            }
        }
        .opacity(w.staleSince != nil ? 0.7 : 1)
        .padding(.leading, CGFloat(node.depth) * 18 * z)
        .overlay(alignment: .leading) {
            if node.depth > 0 { Hairline(axis: .vertical).padding(.leading, (CGFloat(node.depth) * 18 - 9) * z) }
        }
    }
}

/// One bot in the Bots group: a header (avatar, name, machine; status counts while collapsed) that collapses like a
/// project group, its Home Chat first, then its other chats newest first up to "Show N more".
struct BotBlock: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let node: TreeNode
    @State private var hover = false

    var body: some View {
        let w = node.ws.ws
        let key = botGroupKey(w)
        let closed = prefs.closedGroups.contains(key)
        let stop = NavStop.group(key)
        let selected = store.selection == stop
        VStack(alignment: .leading, spacing: 8 * z) {
            HStack(spacing: 8 * z) {
                (closed ? PhosphorIcon.caretRight : PhosphorIcon.caretDown).image(12).foregroundStyle(Theme.mutedForeground).frame(width: 12 * z)
                BotAvatarView(avatar: w.avatar, name: w.bot ?? w.name, size: 24)
                if w.unread { Circle().fill(Theme.unread).frame(width: 8 * z, height: 8 * z) }
                Text(w.bot ?? w.name).font(Theme.Fonts.bodyMedium).foregroundStyle(Theme.foreground).lineLimit(1).truncationMode(.tail)
                HostBadge(host: w.host, stale: w.staleSince != nil)
                Spacer(minLength: 4 * z)
                if closed {
                    HStack(spacing: 6 * z) {
                        ForEach(statusCounts([node.ws]).shown, id: \.status) { StatusCountPair(status: $0.status, count: $0.count) }
                    }
                }
                Text(ago(w.lastAt, now: store.now)).font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                NoProfileMark(key: profileMemberKey(w))
            }
            .padding(.horizontal, 6 * z).padding(.vertical, 4 * z)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover || selected ? Theme.muted : Color.clear))
            .modifier(SelectionRing(selected: selected, radius: 8))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture {
                store.selection = stop
                store.setGroup(key, open: closed)
            }
            .contextMenu {
                Button(L("Open in Orca")) { Task { await store.open(w.agents.first(where: \.home) ?? w.agents.first, in: w) } }
                if let a = w.agents.first, canMarkRead(a, w) {
                    Button(L("Mark workspace as read")) { Task { await store.markRead(w) } }
                }
                if canCopyPath(w) { Button(L("Copy workspace path")) { store.copy(w.path, what: L("workspace path")) } }
                ProfilesSubmenu(key: profileMemberKey(w))
            }
            .help(w.staleSince.map { staleTooltip(host: w.host, since: $0) } ?? (closed ? L("Show this bot's chats") : L("Hide this bot's chats")))
            .id(stop.id)
            if !closed {
                if node.ws.agents.isEmpty {
                    Text(L("no open agent")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).padding(.leading, 6 * z)
                } else {
                    let ek = botKey(w)
                    let expanded = prefs.expandedBots.contains(ek)
                    let chats = botChats(store.fam, node.ws, expanded: expanded, searching: store.searching)
                    VStack(spacing: 10 * z) {
                        ForEach(chats.shown) { AgentCard(agent: $0, ws: w, allAgents: node.ws.allAgents) }
                    }.environment(\.cardContext, .grouped)
                    if chats.hidden > 0 {
                        ShowMoreButton(text: expanded ? L("Show less") : L("Show %d more", chats.hidden), expanded: expanded) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                if expanded { prefs.expandedBots.remove(ek) } else { prefs.expandedBots.insert(ek) }
                            }
                        }
                    }
                }
            }
        }
        .opacity(w.staleSince != nil ? 0.7 : 1)
    }
}

/// A reply whose chat left the board before it was sent: its text stays here until copied or discarded.
struct OrphanReplyBanner: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    let id: String
    let title: String
    let text: String
    var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8 * z) {
            HStack(alignment: .top, spacing: 6 * z) {
                PhosphorIcon.warningCircle.image(14).padding(.top, 1 * z)
                VStack(alignment: .leading, spacing: 4 * z) {
                    Text(L("“%@” is no longer on the board and your reply did not reach it:", title))
                    if let error { Text(error).foregroundStyle(Theme.mutedForeground) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .font(Theme.Fonts.meta).foregroundStyle(Theme.waiting)
            Text(text).font(Theme.Fonts.body).foregroundStyle(Theme.foreground).textSelection(.enabled)
                .lineLimit(6).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6 * z) {
                Spacer()
                QuietButton(title: L("Discard")) { store.cancelReply(id) }
                QuietButton(title: L("Copy text")) { store.copy(text, what: L("the reply")) }
            }
        }
        .padding(.horizontal, 14 * z).padding(.vertical, 10 * z)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}
