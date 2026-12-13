import Foundation

// What the board says, as data each app draws: the pill row, the count row, the empty states, the tray (menu bar)
// count, the needs-you notification, and the quick switcher's messages. Every string goes through `L`.

// MARK: Pills

/// One filter pill: what it shows and what it says. Each app picks the icon and colour from `key`.
public struct PillSpec: Equatable, Sendable, Identifiable {
    public var key: FilterKey
    public var label: String
    /// The status pills' count.
    public var count: Int?
    /// Text after the icon that is not a count (Recent's period, "3d").
    public var text: String?
    public var on: Bool
    /// A second line in the hover label.
    public var detail: String?
    /// The long explanation (VoiceOver's hint, a tooltip).
    public var hint: String?
    /// The icon is struck through (Hide children).
    public var slashed = false
    public var id: String { key.rawValue }
}

/// The pill row: the status pills, a thin divider, then the scope pills.
public struct PillRow: Equatable, Sendable {
    public var status: [PillSpec]
    public var scope: [PillSpec]
    public var all: [PillSpec] { status + scope }
}

/// "1 day", "3 days".
public func recentPeriodLabel(_ d: Int) -> String { d == 1 ? L("1 day") : L("%d days", d) }

/// The Recent pill: a click toggles it, a right-click picks the period (and turns it on).
public func recentPill(_ f: Filters) -> PillSpec {
    PillSpec(key: .recent, label: L("Recent: last %@", recentPeriodLabel(f.recentDays)), text: L("%dd", f.recentDays), on: f.recent,
             detail: L("Right-click to change the period"),
             hint: L("Click to hide workspaces with no activity in the last %@. Right-click to change the period. Anything that needs you or runs always shows.", recentPeriodLabel(f.recentDays)))
}

/// The pills of a view. The Runs view has its own: Needs you and Running count tasks' workers, and Review is only
/// there. Hide children is only in List.
public func boardPills(view: ViewName, filters f: Filters, counts: FilterCounts, runs: RunsFilterCounts, staleNote: String?) -> PillRow {
    if view == .runs {
        return PillRow(status: [
            PillSpec(key: .needsMe, label: L("Needs you"), count: runs.needsMe, on: f.needsMe),
            PillSpec(key: .running, label: L("Running"), count: runs.running, on: f.running),
            PillSpec(key: .review, label: L("Review"), count: runs.review, on: f.review,
                     hint: L("Workers that finished with an open pull request, waiting for you to review or merge it")),
        ], scope: [recentPill(f)])
    }
    var scope = [
        PillSpec(key: .main, label: L("Main"), on: f.main,
                 hint: L("Only each project's main workspace, where work usually starts. Bots and the floating workspace always show.")),
        recentPill(f),
    ]
    if view == .list {
        scope.append(PillSpec(key: .hideChildren, label: L("Hide children"), on: f.hideChildren,
                              hint: L("Hide workspaces whose parent is in the same project. A child of another project's workspace, or of a bot, stays with its “child of” line."),
                              slashed: true))
    }
    scope.append(PillSpec(key: .hideIdle, label: L("Hide idle"), on: f.hideIdle))
    return PillRow(status: [
        PillSpec(key: .needsMe, label: L("Needs you"), count: counts.needsMe, on: f.needsMe, detail: staleNote),
        PillSpec(key: .running, label: L("Running"), count: counts.running, on: f.running),
        PillSpec(key: .unread, label: L("Unread"), count: counts.unread, on: f.unread),
    ], scope: scope)
}

// MARK: The count row and empty states

/// "12 agents · 5 workspaces".
public func boardCountText(_ content: BoardContent) -> String {
    L("%d agents · %d workspaces", content.visible.reduce(0) { $0 + $1.agents.count }, content.visible.count)
}

/// "2 Runs · 8 tasks", with singulars.
public func runsCountText(_ runs: Int, _ tasks: Int) -> String {
    L(runs == 1 ? "%d Run" : "%d Runs", runs) + " · " + L(tasks == 1 ? "%d task" : "%d tasks", tasks)
}

/// "updated 2m" at the end of the count row ("loading…" during the first read).
public func updatedText(loaded: Bool, refreshing: Bool, at: Int64, now: Int64) -> String {
    if refreshing && !loaded { return L("loading…") }
    if !loaded { return "" }
    return L("updated %@", ago(at, now: now))
}

public func runsUpdatedText(loaded: Bool, at: Int64, now: Int64) -> String {
    loaded ? L("updated %@", ago(at, now: now)) : L("loading…")
}

/// What an empty board says. `profile`: the active profile shows nothing (the app offers to edit profiles).
public enum EmptyState: Equatable, Sendable {
    case plain(String)
    case profile(String)
    public var text: String { switch self { case .plain(let t), .profile(let t): t } }
}

/// At least one of the active profile's projects or bots is on the board now (always true for All).
public func profileMembersSeen(_ scope: Set<String>?, _ snap: BoardSnapshot) -> Bool {
    guard let scope else { return true }
    return snap.workspaces.contains { inProfile(scope, $0) }
}

/// The empty state of List, Projects and Tree, or nil when something shows (or before the first read).
public func boardEmptyState(_ snap: BoardSnapshot, content: BoardContent, loaded: Bool, profileName: String?, scope: Set<String>?) -> EmptyState? {
    guard content.visible.isEmpty, loaded else { return nil }
    if let name = profileName {
        return .profile(profileMembersSeen(scope, snap) ? L("Nothing in %@ matches these filters.", name) : L("No projects in %@ yet", name))
    }
    return .plain(snap.workspaces.isEmpty ? L("Nothing to show yet.") : L("Nothing matches these filters."))
}

/// The Runs view's empty state, or nil when it shows a Run.
public func runsEmptyState(_ content: RunsContent, _ snap: BoardSnapshot, loaded: Bool, profileName: String?, scope: Set<String>?,
                           searching: Bool, filters f: Filters, days: Int) -> EmptyState? {
    guard content.groups.isEmpty else { return nil }
    if loaded, let name = profileName {
        return .profile(profileMembersSeen(scope, snap) ? L("Nothing in %@ matches these filters.", name) : L("No projects in %@ yet", name))
    }
    if !loaded { return .plain(L("Reading Runs…")) }
    return .plain(searching || f.needsMe || f.running || f.review ? L("Nothing matches these filters.") : L("No Runs in the last %@.", recentPeriodLabel(days)))
}

/// "2 need you" on a project header's count, and in the other per-status labels.
public func statusCountLabel(_ status: CardStatus, _ count: Int) -> String {
    switch status {
    case .working: L("%d running", count)
    case .waiting: L(count > 1 ? "%d need you" : "%d needs you", count)
    case .failed: L("%d failed", count)
    case .unread: L("%d unread", count)
    case .done: L("%d finished", count)
    }
}

// MARK: Tray (menu bar)

/// "1 needs you", "3 need you".
public func needsYouText(_ count: Int) -> String { L(count == 1 ? "%d needs you" : "%d need you", count) }

/// The tray item's title: the needs-you count, or nothing.
public func trayTitle(_ count: Int) -> String { count > 0 ? " \(count)" : "" }

/// The tray item's tooltip, with the stale note when an offline host's agents are left out.
public func trayTooltip(_ count: Int, staleNote: String?) -> String {
    (count > 0 ? "Agent Board: " + needsYouText(count) : "Agent Board") + (staleNote.map { "\n" + $0 } ?? "")
}

/// The first line of the tray menu.
public func trayMenuHeader(_ count: Int) -> String { count > 0 ? needsYouText(count) : L("Nothing needs you") }

// MARK: Needs-you notifications

/// Agents that need you, remembered between snapshots: says which started needing you since the last one (none on
/// the first, so launching never notifies).
public struct NeedsYouWatch: Equatable, Sendable {
    public private(set) var known: Set<String>?
    public init() {}
    public mutating func update(_ snap: BoardSnapshot, _ f: Family) -> [String] {
        let keys = needsYouKeys(snap, f)
        let fresh = newlyNeedingYou(before: known, now: keys)
        known = Set(keys)
        return fresh
    }
}

/// A notification's text. `key` is the first agent's switcher key: clicking the notification opens the switcher on it.
public struct NeedsYouNote: Equatable, Sendable {
    public var title: String
    public var subtitle: String?
    public var body: String?
    public var key: String
}

/// One agent: its title, project / workspace · machine, and its status. Several: "3 need you".
public func needsYouNote(_ fresh: [String], _ snap: BoardSnapshot) -> NeedsYouNote? {
    guard let first = fresh.first else { return nil }
    if fresh.count == 1, let (a, w) = findAgent(switcherKey: first, in: snap) {
        let project = w.floating ? L("Floating workspace") : snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo
        return NeedsYouNote(title: a.title ?? a.prompt ?? L("(untitled)"),
                            subtitle: (w.floating ? project : "\(project) / \(w.name)") + " · \(w.host)",
                            body: cardStatus(a, w).label, key: first)
    }
    return NeedsYouNote(title: needsYouText(fresh.count), key: first)
}

// MARK: Quick switcher

/// The highlighted row: the selected id when it is still listed, else the first row.
public func switcherCurrent(_ entries: [SwitcherEntry], selected: String?) -> SwitcherEntry? {
    entries.first { $0.id == selected } ?? entries.first
}

/// The id selected after moving `delta` rows (clamped to the list), or nil for an empty list.
public func switcherMove(_ entries: [SwitcherEntry], selected: String?, by delta: Int) -> String? {
    guard !entries.isEmpty else { return nil }
    let i = entries.firstIndex { $0.id == switcherCurrent(entries, selected: selected)?.id } ?? 0
    return entries[min(entries.count - 1, max(0, i + delta))].id
}

/// What the empty switcher says.
public func switcherEmptyText(loaded: Bool, query: String) -> String {
    !loaded ? L("loading…") : query.isEmpty ? L("Nothing to show yet.") : L("Nothing matches “%@”.", query)
}

/// Reply from the switcher (⌘R / Ctrl+R): the card to select and reply on, or why not. `clearSearch`: the board's
/// search hid the card, so it is cleared (even when the filters still hide it).
public enum SwitcherReplyPlan: Equatable, Sendable {
    case reply(NavStop, clearSearch: Bool)
    case message(String, clearSearch: Bool)
}

/// `stops(searchCleared)` gives the board's stops with the search as it is, or cleared.
public func switcherReplyPlan(_ e: SwitcherEntry, searching: Bool, stops: (_ searchCleared: Bool) -> [NavStop]) -> SwitcherReplyPlan {
    guard let a = e.agent else { return .message(L("Projects and workspaces have no chat to reply to."), clearSearch: false) }
    guard canReply(a) else { return .message(L("Only chats take a reply; this is a terminal agent."), clearSearch: false) }
    let stop = NavStop.card(agent: a.id, ws: e.ws.id)
    let clear = searching && !stops(false).contains(stop)
    guard stops(clear).contains(stop) else {
        return .message(L("The board's filters or profile hide this chat: turn them off or pick All to reply from its card."), clearSearch: clear)
    }
    return .reply(stop, clearSearch: clear)
}

/// Copy from the switcher (⌘C / Ctrl+C): the Orca session id to copy, and the footer line.
public func switcherCopy(_ e: SwitcherEntry) -> (copy: String?, message: String, danger: Bool) {
    guard let a = e.agent else { return (nil, L("Projects and workspaces have no Orca session id."), true) }
    guard let ref = orcaSessionRef(a) else { return (nil, NO_ORCA_SESSION, true) }
    return (ref, L("Copied %@", ref), false)
}
