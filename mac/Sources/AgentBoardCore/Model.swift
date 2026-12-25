import Foundation

// The board's data and rules: a port of the plugin's `src/model.ts`. Pure: no Orca, no UI.

public enum AgentState: String, Sendable, Equatable { case working, waiting, blocked, done }
public enum AgentKind: String, Sendable, Equatable { case chat, terminal }

public struct BoardAgent: Identifiable, Equatable, Sendable {
    /// Unique on the board: `<workspace id>|<session or pane>`.
    public var id: String
    public var sessionId: String?
    /// Orca's own session id (`orcaSessionId`), without the `orca_session_id:` prefix.
    public var orcaSessionId: String?
    public var paneKey: String?
    /// CLI terminal handle (`term_…`) when the agent runs in a terminal.
    public var terminal: String?
    public var kind: AgentKind
    public var agent: String?
    public var state: AgentState
    public var outcome: String?
    public var interrupted: Bool
    public var title: String?
    public var prompt: String?
    /// The prompt as Orca has it, when `prompt` says it without the records of tasks it carries.
    public var promptWhole: String?
    public var last: String?
    /// The kinds of its live background work, one per task (`agent`, `command`, `monitor`, `workflow`, `unknown`):
    /// Orca's child-work views (`children`) that have not settled.
    public var background: [String]
    /// Milliseconds since 1970.
    public var updatedAt: Int64
    /// When its turn ended, while background work (a command, a subagent) keeps `state` working; else nil.
    public var turnEndedAt: Int64?
    public var unread: Bool
    /// The Orca session this chat was forked from (`forkedFrom.sessionId` in OrcaLink's chat status). Nil when it
    /// is not a fork, or when the host is read through the CLI, which does not say.
    public var forkedFrom: String?
    /// This is its bot's Home Chat (bot workspaces only).
    public var home: Bool

    public init(id: String, sessionId: String? = nil, orcaSessionId: String? = nil, paneKey: String? = nil, terminal: String? = nil,
                kind: AgentKind = .chat, agent: String? = nil, state: AgentState = .done, outcome: String? = nil,
                interrupted: Bool = false, title: String? = nil, prompt: String? = nil, last: String? = nil,
                background: [String] = [], updatedAt: Int64 = 0, turnEndedAt: Int64? = nil, unread: Bool = false, forkedFrom: String? = nil, home: Bool = false) {
        self.id = id; self.sessionId = sessionId; self.orcaSessionId = orcaSessionId; self.paneKey = paneKey
        self.terminal = terminal; self.kind = kind; self.agent = agent; self.state = state; self.outcome = outcome
        self.interrupted = interrupted; self.title = title; self.prompt = prompt; self.last = last
        self.background = background; self.updatedAt = updatedAt; self.turnEndedAt = turnEndedAt; self.unread = unread; self.forkedFrom = forkedFrom; self.home = home
    }
}

public struct BoardPr: Equatable, Sendable { public var number: Int; public var url: String
    public init(number: Int, url: String) { self.number = number; self.url = url } }

public struct BoardWorkspace: Identifiable, Equatable, Sendable {
    /// `<host>|<worktree id>`
    public var id: String
    public var host: String
    /// CLI `--environment` name for this host.
    public var env: String
    /// The server's own worktree id (what `terminal.reveal` wants).
    public var worktreeId: String
    /// The paired environment's id (nil for this computer): `terminal.reveal` addresses it as `runtime:<id>`.
    public var environmentId: String?
    /// CLI `--worktree` selector; nil when the CLI cannot address it (floating workspace).
    public var selector: String?
    public var project: String
    public var repo: String
    public var name: String
    public var branch: String
    public var path: String
    public var kanban: String?
    public var unread: Bool
    public var pinned: Bool
    public var isMain: Bool
    public var floating: Bool
    public var prs: [BoardPr]
    public var parentId: String?
    public var parentMissing: Bool
    public var lastAt: Int64
    /// The bot's name when this is a bot's home workspace (Orca's `botHome` + `bot`); nil for every other workspace.
    public var bot: String?
    /// The bot's name when a bot works in this Git worktree (Orca's `bot` without `botHome`). Never closed by the app.
    public var workBot: String?
    /// A bot home's picture (`bots.list` over OrcaLink); `.initial` when the host does not say (CLI) or has none.
    public var avatar: BotAvatar = .initial
    /// A bot home's Orca bot id (`bots.list` over OrcaLink); nil for every other workspace and when the host does not say.
    public var botId: String?
    /// The bot is paused in Orca, and the group Orca files it in (`BoardSnapshot.botGroups`).
    public var botPaused = false
    public var botGroup: String?
    /// How the Mac reaches this workspace's host over SSH (a paired server's endpoint host); nil for this Mac.
    public var sshHost: String?
    /// Newest first.
    public var agents: [BoardAgent]
    /// Set when the host is away and this is its last good answer: the ms since 1970 the host stopped answering.
    /// Stale agents never count as needing the person, running or unread.
    public var staleSince: Int64?

    public init(id: String, host: String = LOCAL_HOST, env: String = "local", worktreeId: String = "", environmentId: String? = nil,
                selector: String? = nil, project: String = "", repo: String = "", name: String = "", branch: String = "",
                path: String = "", kanban: String? = nil, unread: Bool = false, pinned: Bool = false, isMain: Bool = false,
                floating: Bool = false, prs: [BoardPr] = [], parentId: String? = nil, parentMissing: Bool = false,
                lastAt: Int64 = 0, bot: String? = nil, workBot: String? = nil, sshHost: String? = nil, agents: [BoardAgent] = [], staleSince: Int64? = nil) {
        self.staleSince = staleSince
        self.id = id; self.host = host; self.env = env; self.worktreeId = worktreeId; self.environmentId = environmentId
        self.selector = selector; self.project = project; self.repo = repo; self.name = name; self.branch = branch
        self.path = path; self.kanban = kanban; self.unread = unread; self.pinned = pinned; self.isMain = isMain
        self.floating = floating; self.prs = prs; self.parentId = parentId; self.parentMissing = parentMissing
        self.lastAt = lastAt; self.bot = bot; self.workBot = workBot; self.sshHost = sshHost; self.agents = agents
    }
    public var isBot: Bool { bot != nil }
}

/// How a bot's picture is drawn: the image Orca serves (`bots.avatar.read`), one of Orca's mascots, the emoji the
/// person picked, or a circle with the bot's initial.
public enum BotAvatar: Equatable, Sendable {
    /// PNG bytes, and a key that changes when the picture does (`<host>|<bot id>|<avatar version>`).
    case image(key: String, png: Data)
    /// The picture `mac/resources/mascots/<id>.webp` on its tile `color` (`#rrggbb`), over `<id>-rim.webp` when
    /// `isDarkTile(color)`; `outfit`: Orca's id of what it wears, which no app draws yet.
    case mascot(id: String, color: String, outfit: String?)
    case emoji(String)
    case initial
}

/// The mascots whose pictures we ship (docs/phone.md, "Bot pictures"); any other id draws as the initial.
public let MASCOT_IDS: Set<String> = ["A1", "B1", "D1", "E1", "F1", "G1", "H1", "H2", "I1", "J1", "K2", "L2", "M1", "N1", "O1", "P3", "Q1", "R3", "S2", "T1"]
/// The tile of a mascot whose bot has no colour, as in Orca.
public let MASCOT_COLOR = "#b3dbf4"

/// Dark enough (relative luminance under 0.18, Orca's rule) that a mascot needs its light rim. `color`: `#rrggbb`.
public func isDarkTile(_ color: String) -> Bool {
    guard let v = Int(color.dropFirst(), radix: 16) else { return false }
    let c = [v >> 16, v >> 8, v].map { x -> Double in
        let s = Double(x & 255) / 255
        return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] < 0.18
}

public struct BoardSnapshot: Equatable, Sendable {
    public var at: Int64 = 0
    public var tookMs: Int = 0
    /// Host labels, this computer first.
    public var hosts: [String] = []
    /// Project key -> display name.
    public var projects: [String: String] = [:]
    /// The key a folder had before it gained a Git remote (`<host>:<path>`) -> its key now (the remote).
    public var movedKeys: [String: String] = [:]
    public var workspaces: [BoardWorkspace] = []
    /// Per-host failures worth showing ("Build server: timed out").
    public var errors: [String] = []
    public var notices: [String] = []
    /// One entry per host, in `hosts` order.
    public var health: [HostHealth] = []
    /// Orca's groups of bots, by host in `hosts` order, then in Orca's order.
    public var botGroups: [BotGroup] = []
    public init() {}
}

public let LOCAL_HOST = "Local"
public var NOTICE_NO_CLI: String { L("Orca CLI not found: the board cannot read Orca. Set its path in Settings.") }

// MARK: Status

public enum CardStatus: String, CaseIterable, Sendable { case waiting, failed, working, unread, done }

public func isWaiting(_ a: BoardAgent) -> Bool { a.state == .waiting || a.state == .blocked }
public func isFailed(_ a: BoardAgent) -> Bool { a.state == .done && (a.outcome == "failure" || a.interrupted) }
public func latestOf(_ w: BoardWorkspace) -> BoardAgent? { w.agents.first }
public func isLatest(_ a: BoardAgent, _ w: BoardWorkspace) -> Bool { latestOf(w)?.id == a.id }
public func agentUnread(_ a: BoardAgent, _ w: BoardWorkspace) -> Bool { a.unread || (w.unread && isLatest(a, w)) }

public func cardStatus(_ a: BoardAgent, _ w: BoardWorkspace) -> (status: CardStatus, label: String) {
    if isWaiting(a) { return (.waiting, a.state == .blocked ? L("blocked: needs you") : L("needs you")) }
    if isFailed(a) { return (.failed, a.interrupted ? L("interrupted") : L("failed")) }
    if a.state == .working { return (.working, L("running")) }
    if agentUnread(a, w) { return (.unread, L("unread")) }
    return (.done, L("done"))
}

// MARK: Parents and children

public struct Family {
    public var byId: [String: BoardWorkspace]
    public var kids: [String: [BoardWorkspace]]
    /// Every agent with an Orca session id, by `<host>|<session id>` (fork sources are looked up here).
    public var bySession: [String: SessionHit]
    public init(byId: [String: BoardWorkspace] = [:], kids: [String: [BoardWorkspace]] = [:], bySession: [String: SessionHit] = [:]) {
        self.byId = byId; self.kids = kids; self.bySession = bySession
    }
}

public struct SessionHit: Equatable, Sendable { public var agent: BoardAgent; public var wsId: String }

public func family(_ workspaces: [BoardWorkspace]) -> Family {
    var byId: [String: BoardWorkspace] = [:]
    var bySession: [String: SessionHit] = [:]
    for w in workspaces {
        byId[w.id] = w
        for a in w.agents { if let s = a.orcaSessionId { bySession["\(w.host)|\(s)"] = SessionHit(agent: a, wsId: w.id) } }
    }
    var kids: [String: [BoardWorkspace]] = [:]
    for w in workspaces {
        guard let p = w.parentId, byId[p] != nil else { continue }
        kids[p, default: []].append(w)
    }
    return Family(byId: byId, kids: kids, bySession: bySession)
}

/// "Hide children" hides a workspace only when its parent is on the board and in the same project (the key the
/// board groups by). A child of another project's workspace, or of a bot's home, stays with its "child of" line.
public func hiddenAsChild(_ f: Family, _ w: BoardWorkspace) -> Bool {
    guard let p = w.parentId, let parent = f.byId[p] else { return false }
    return parent.project == w.project
}

public func descendants(_ f: Family, _ w: BoardWorkspace) -> [BoardWorkspace] {
    var out: [BoardWorkspace] = []
    var seen: Set<String> = [w.id]
    func walk(_ id: String) {
        for c in f.kids[id] ?? [] where !seen.contains(c.id) {
            seen.insert(c.id)
            out.append(c)
            walk(c.id)
        }
    }
    walk(w.id)
    return out
}

public struct ChildSummary: Equatable, Sendable { public var count = 0, working = 0, waiting = 0, failed = 0, unread = 0 }

public func childSummary(_ f: Family, _ w: BoardWorkspace) -> ChildSummary {
    let ds = descendants(f, w)
    let agents = ds.filter { $0.staleSince == nil }.flatMap(\.agents)
    return ChildSummary(
        count: ds.count,
        working: agents.filter { $0.state == .working }.count,
        waiting: agents.filter(isWaiting).count,
        failed: agents.filter(isFailed).count,
        unread: ds.filter { $0.unread || $0.agents.contains { $0.unread } }.count)
}

// MARK: Filters

/// Stale descendants (their host is away) are left out: what they last said is not news.
private func childAgents(_ f: Family, _ w: BoardWorkspace) -> [BoardAgent] { descendants(f, w).filter { $0.staleSince == nil }.flatMap(\.agents) }

public func agentRunning(_ f: Family, _ a: BoardAgent, _ w: BoardWorkspace) -> Bool {
    a.state == .working || (isLatest(a, w) && childAgents(f, w).contains { $0.state == .working })
}
/// Needs the person: waiting or blocked on them, or the latest chat of a workspace whose child waits.
/// Unread is NOT part of it here (the plugin's `src/model.ts` still counts unread); Unread is its own filter.
public func agentNeedsMe(_ f: Family, _ a: BoardAgent, _ w: BoardWorkspace) -> Bool {
    isWaiting(a) || (isLatest(a, w) && childAgents(f, w).contains(where: isWaiting))
}
/// The card is highlighted: a descendant waits for the person.
public func childNeedsMe(_ f: Family, _ a: BoardAgent, _ w: BoardWorkspace) -> Bool {
    isLatest(a, w) && childAgents(f, w).contains(where: isWaiting)
}
public func cardEmphasis(_ f: Family, _ a: BoardAgent, _ w: BoardWorkspace) -> CardStatus {
    childNeedsMe(f, a, w) ? .waiting : cardStatus(a, w).status
}

public enum FilterKey: String, CaseIterable, Codable, Sendable { case needsMe, running, unread, hideChildren, hideIdle, recent, review, main, hideBotHomes }
public enum ViewName: String, CaseIterable, Codable, Sendable { case list, projects, tree, runs
    public var title: String { switch self { case .list: L("List"); case .projects: L("Projects"); case .tree: L("Tree"); case .runs: L("Runs") } } }

public struct Filters: Equatable, Codable, Sendable {
    public var needsMe = false, running = false, unread = false, hideChildren = true, hideIdle = true
    /// "Recent": hides workspaces whose last activity is older than `recentDays` (unless they need the person or run).
    public var recent = false
    public var recentDays = RECENT_DEFAULT_DAYS
    /// "Review" (Runs view only): workers that finished with an open pull request.
    public var review = false
    /// "Main": only each project's primary workspace (Orca's `isMainWorktree`); bots and the floating workspace stay.
    public var main = false
    /// "Hide bot homes": the bots' Home Chats are left out; their other chats stay.
    public var hideBotHomes = false
    public init() {}
    public subscript(key: FilterKey) -> Bool {
        get { switch key { case .needsMe: needsMe; case .running: running; case .unread: unread; case .hideChildren: hideChildren; case .hideIdle: hideIdle; case .recent: recent; case .review: review; case .main: main; case .hideBotHomes: hideBotHomes } }
        set { switch key { case .needsMe: needsMe = newValue; case .running: running = newValue; case .unread: unread = newValue
            case .hideChildren: hideChildren = newValue; case .hideIdle: hideIdle = newValue; case .recent: recent = newValue; case .review: review = newValue
            case .main: main = newValue; case .hideBotHomes: hideBotHomes = newValue } }
    }
    // Filters saved by an older version lack the newer keys: each falls back to its default instead of dropping them all.
    private enum CodingKeys: String, CodingKey { case needsMe, running, unread, hideChildren, hideIdle, recent, recentDays, review, main, hideBotHomes }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        needsMe = try c.decodeIfPresent(Bool.self, forKey: .needsMe) ?? false
        running = try c.decodeIfPresent(Bool.self, forKey: .running) ?? false
        unread = try c.decodeIfPresent(Bool.self, forKey: .unread) ?? false
        hideChildren = try c.decodeIfPresent(Bool.self, forKey: .hideChildren) ?? true
        hideIdle = try c.decodeIfPresent(Bool.self, forKey: .hideIdle) ?? true
        recent = try c.decodeIfPresent(Bool.self, forKey: .recent) ?? false
        recentDays = recentPeriod(try c.decodeIfPresent(Int.self, forKey: .recentDays))
        review = try c.decodeIfPresent(Bool.self, forKey: .review) ?? false
        main = try c.decodeIfPresent(Bool.self, forKey: .main) ?? false
        hideBotHomes = try c.decodeIfPresent(Bool.self, forKey: .hideBotHomes) ?? false
    }
}

/// The periods the "Recent" pill offers, in days.
public let RECENT_PERIODS = [1, 3, 7, 14, 30]
public let RECENT_DEFAULT_DAYS = 7
public func recentPeriod(_ days: Int?) -> Int { days.flatMap { RECENT_PERIODS.contains($0) ? $0 : nil } ?? RECENT_DEFAULT_DAYS }
private let DAY_MS: Int64 = 86_400_000

/// A workspace passes "Recent" when its last activity is at most `recentDays` before `now` (the boundary counts as
/// recent), or when it needs the person or has a running agent, however old.
public func passesRecent(_ query: BoardQuery, _ f: Family, _ w: BoardWorkspace) -> Bool {
    guard query.filters.recent else { return true }
    if w.lastAt >= query.now - Int64(query.filters.recentDays) * DAY_MS { return true }
    return w.agents.contains { agentNeedsMe(f, $0, w) || agentRunning(f, $0, w) }
}

public enum AgentFilterKey: String, CaseIterable, Sendable { case needsMe, running, unread
    public var label: String { switch self { case .needsMe: L("Needs you"); case .running: L("Running"); case .unread: L("Unread") } }
    public var filterKey: FilterKey { FilterKey(rawValue: rawValue)! }
    public func test(_ f: Family, _ a: BoardAgent, _ w: BoardWorkspace) -> Bool {
        if w.staleSince != nil { return false }
        switch self {
        case .needsMe: return agentNeedsMe(f, a, w)
        case .running: return agentRunning(f, a, w)
        case .unread: return agentUnread(a, w)
        }
    }
}

public struct BoardQuery: Equatable, Sendable {
    public var view: ViewName = .list
    public var host = ""
    public var q = ""
    public var filters = Filters()
    /// The clock the "Recent" cut-off counts from, ms since 1970 (the app's `store.now`; tests pass their own).
    public var now: Int64 = 0
    /// The active profile's members (`profileScope`); nil is "All".
    public var profile: Set<String>?
    public init(view: ViewName = .list, host: String = "", q: String = "", filters: Filters = Filters(), now: Int64 = 0,
                profile: Set<String>? = nil) {
        self.view = view; self.host = host; self.q = q; self.filters = filters; self.now = now; self.profile = profile
    }
}

public func inScope(_ query: BoardQuery, _ f: Family, _ w: BoardWorkspace) -> Bool {
    if !inProfile(query.profile, w) { return false }
    if !query.host.isEmpty && w.host != query.host { return false }
    if query.view == .list && query.filters.hideChildren && hiddenAsChild(f, w) { return false }
    if query.filters.main && !w.isMain && !w.isBot && !w.floating { return false }
    return passesRecent(query, f, w)
}

/// "Hide bot homes" leaves this chat out: a bot's Home Chat, also when it needs the person.
func hiddenAsBotHome(_ query: BoardQuery, _ a: BoardAgent, _ w: BoardWorkspace) -> Bool { query.filters.hideBotHomes && w.isBot && a.home }

public struct VisibleWorkspace: Identifiable, Equatable, Sendable {
    public var ws: BoardWorkspace
    /// Only the agents that pass the filters and search.
    public var agents: [BoardAgent]
    public var allAgents: [BoardAgent]
    public var id: String { ws.id }
}

public func visibleWorkspaces(_ snap: BoardSnapshot, _ f: Family, _ query: BoardQuery) -> [VisibleWorkspace] {
    let q = query.q.trimmingCharacters(in: .whitespaces).lowercased()
    let active = AgentFilterKey.allCases.filter { query.filters[$0.filterKey] }
    var out: [VisibleWorkspace] = []
    for w in snap.workspaces {
        if !inScope(query, f, w) { continue }
        let wsText = [snap.projects[w.project] ?? "", w.repo, w.name, w.branch].joined(separator: " ").lowercased()
        let agents = w.agents.filter { a in
            if hiddenAsBotHome(query, a, w) { return false }
            for x in active where !x.test(f, a, w) { return false }
            if !q.isEmpty {
                let text = [a.title, a.last, a.prompt].map { $0 ?? "" }.joined(separator: " ").lowercased()
                if !(wsText.contains(q) || text.contains(q)) { return false }
            }
            return true
        }
        let filtering = !active.isEmpty || !q.isEmpty
        if agents.isEmpty && (filtering || query.filters.hideIdle || !w.agents.isEmpty) { continue }
        out.append(VisibleWorkspace(ws: w, agents: agents, allAgents: w.agents))
    }
    return out
}

public struct FilterCounts: Equatable, Sendable { public var needsMe = 0, running = 0, unread = 0; public init() {} }

public func filterCounts(_ snap: BoardSnapshot, _ f: Family, _ query: BoardQuery) -> FilterCounts {
    var c = FilterCounts()
    for w in snap.workspaces where inScope(query, f, w) {
        for a in w.agents where !hiddenAsBotHome(query, a, w) {
            if AgentFilterKey.needsMe.test(f, a, w) { c.needsMe += 1 }
            if AgentFilterKey.running.test(f, a, w) { c.running += 1 }
            if AgentFilterKey.unread.test(f, a, w) { c.unread += 1 }
        }
    }
    return c
}

/// The menu bar count: the List's "Needs me" chip with the default filters, on every host.
public func needsMeCount(_ snap: BoardSnapshot) -> Int {
    filterCounts(snap, family(snap.workspaces), BoardQuery()).needsMe
}

// MARK: Views

public struct ListItem: Identifiable, Equatable, Sendable {
    public var agent: BoardAgent
    public var ws: VisibleWorkspace
    public var id: String { agent.id }
}

public func listItems(_ ws: [VisibleWorkspace]) -> [ListItem] {
    ws.flatMap { w in w.agents.map { ListItem(agent: $0, ws: w) } }.sorted { $0.agent.updatedAt > $1.agent.updatedAt }
}

public struct TreeNode: Identifiable, Equatable, Sendable {
    public var ws: VisibleWorkspace
    public var depth: Int
    /// Label of a parent drawn elsewhere (another project, or filtered out).
    public var foreignParent: String?
    public var id: String { ws.id }
}

public func wsLabel(_ snap: BoardSnapshot, _ w: BoardWorkspace) -> String {
    w.floating ? L("Floating workspace") : "\(nonEmpty(snap.projects[w.project]) ?? w.repo)/\(w.name)"
}
private func nonEmpty(_ s: String?) -> String? { (s?.isEmpty ?? true) ? nil : s }

/// Depth-first: roots newest first, each followed by its children (newest first).
public func treeOf(_ snap: BoardSnapshot, _ f: Family, _ list: [VisibleWorkspace]) -> [TreeNode] {
    let ids = Set(list.map(\.id))
    var byParent: [String: [VisibleWorkspace]] = [:]
    var roots: [VisibleWorkspace] = []
    for w in list {
        if let p = w.ws.parentId, ids.contains(p) { byParent[p, default: []].append(w) } else { roots.append(w) }
    }
    var out: [TreeNode] = []
    var seen = Set<String>()
    func walk(_ w: VisibleWorkspace, _ depth: Int) {
        if seen.contains(w.id) { return }
        seen.insert(w.id)
        var foreign: String?
        if depth == 0, let p = w.ws.parentId, !ids.contains(p), let parent = f.byId[p] { foreign = wsLabel(snap, parent) }
        out.append(TreeNode(ws: w, depth: depth, foreignParent: foreign))
        for c in (byParent[w.id] ?? []).sorted(by: { $0.ws.lastAt > $1.ws.lastAt }) { walk(c, depth + 1) }
    }
    for r in roots.sorted(by: { $0.ws.lastAt > $1.ws.lastAt }) { walk(r, 0) }
    return out
}

public struct ProjectGroup: Identifiable, Equatable, Sendable {
    public var key: String
    public var name: String
    public var hosts: [String]
    public var lastAt: Int64
    /// Workspaces with an agent that needs the person.
    public var attention: Int
    /// Agents of the group's visible workspaces by card status (the same status the cards show).
    public var statusCounts: StatusCounts
    public var nodes: [TreeNode]
    public var id: String { key }
}

public struct StatusCounts: Equatable, Sendable {
    public var waiting = 0, failed = 0, working = 0, unread = 0, done = 0
    public init() {}
    public subscript(_ s: CardStatus) -> Int {
        get { switch s { case .waiting: waiting; case .failed: failed; case .working: working; case .unread: unread; case .done: done } }
        set { switch s { case .waiting: waiting = newValue; case .failed: failed = newValue; case .working: working = newValue; case .unread: unread = newValue; case .done: done = newValue } }
    }
    public var total: Int { waiting + failed + working + unread + done }
    /// The statuses with at least one agent, in the order the header shows them.
    public var shown: [(status: CardStatus, count: Int)] {
        [CardStatus.working, .waiting, .failed, .unread, .done].compactMap { self[$0] > 0 ? ($0, self[$0]) : nil }
    }
}

public func statusCounts(_ list: [VisibleWorkspace]) -> StatusCounts {
    var c = StatusCounts()
    for w in list { for a in w.agents { c[cardStatus(a, w.ws).status] += 1 } }
    return c
}

public func projectGroups(_ snap: BoardSnapshot, _ f: Family, _ list: [VisibleWorkspace]) -> [ProjectGroup] {
    projectGroupsUnsorted(snap, f, list).sorted { $0.lastAt > $1.lastAt }
}

private func projectGroupsUnsorted(_ snap: BoardSnapshot, _ f: Family, _ list: [VisibleWorkspace]) -> [ProjectGroup] {
    var order: [String] = []
    var groups: [String: [VisibleWorkspace]] = [:]
    for w in list {
        if groups[w.ws.project] == nil { order.append(w.ws.project) }
        groups[w.ws.project, default: []].append(w)
    }
    return order.map { key in
        let ws = groups[key]!
        var hosts: [String] = []
        for w in ws where !hosts.contains(w.ws.host) { hosts.append(w.ws.host) }
        return ProjectGroup(
            key: key,
            name: nonEmpty(snap.projects[key]) ?? nonEmpty(ws.first?.ws.repo) ?? key,
            hosts: hosts,
            lastAt: ws.map(\.ws.lastAt).max() ?? 0,
            attention: ws.filter { w in w.agents.contains { agentNeedsMe(f, $0, w.ws) } }.count,
            statusCounts: statusCounts(ws),
            nodes: key == BOTS_PROJECT ? botNodes(f, ws) : treeOf(snap, f, ws))
    }
}

// MARK: Bots

/// The one project every bot's home workspace belongs to, on every host (they have no Git remote to merge by).
public let BOTS_PROJECT = "orca:bots"
public let BOTS_NAME = "Bots"

/// A bot's home workspace: Orca marks it with `botHome: true` and the bot's name in `bot`. The Git worktrees a bot
/// works in also carry `bot`, but not `botHome`: they stay in their own projects.
public func botNameOf(_ w: JSON) -> String? {
    guard w["botHome"].isTrue, let name = w["bot"].optString, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
    return name
}

/// A bot chat's card title: the chat's own title, as in Orca's sidebar (`activity.title` in `worktree ps`).
/// "Home" or an empty title is the bot's Home Chat. Without an `activity` title (an older Orca) it keeps `fallback`.
public func botChatTitle(activityTitle: String?, fallback: String?) -> String? {
    guard let t = activityTitle?.trimmingCharacters(in: .whitespacesAndNewlines) else { return fallback }
    return t.isEmpty || t == "Home" ? L("Home Chat") : t
}

/// One block per bot, no worktree trees: bots that need the person first, then by last activity.
public func botNodes(_ f: Family, _ list: [VisibleWorkspace]) -> [TreeNode] {
    func needs(_ w: VisibleWorkspace) -> Bool { w.agents.contains { agentNeedsMe(f, $0, w.ws) } }
    return list.sorted { a, b in
        let na = needs(a), nb = needs(b)
        if na != nb { return na }
        return a.ws.lastAt > b.ws.lastAt
    }.map { TreeNode(ws: $0, depth: 0, foreignParent: nil) }
}

/// How many chats a bot block shows before "Show N more".
public let BOT_CHAT_LIMIT = 3

/// The key a bot's expanded state is remembered by: host and bot name, so one name on two hosts does not collide.
public func botKey(_ w: BoardWorkspace) -> String { "\(w.host)|\(w.bot ?? w.name)" }

public struct BotChats: Equatable, Sendable {
    /// The chats to draw: the Home Chat first (when the bot has one and it passes the filters), then the others
    /// newest first.
    public var shown: [BoardAgent]
    /// How many chats the collapsed block leaves out (0: no "Show more / Show less" row).
    public var hidden: Int
    public init(shown: [BoardAgent], hidden: Int) { self.shown = shown; self.hidden = hidden }
}

/// A bot block's chats: its Home Chat first, whatever its age, then the `limit` newest others plus every other chat
/// that needs the person or is running, in their order. Expanded, or while searching, every chat shows; `hidden`
/// still says what collapsing would leave out (0 when searching). The Home Chat obeys the filters like any chat
/// (it is in `w.agents` only when it passes them) and never counts against the limit.
public func botChats(_ f: Family, _ w: VisibleWorkspace, limit: Int = BOT_CHAT_LIMIT, expanded: Bool, searching: Bool) -> BotChats {
    if !w.ws.isBot { return BotChats(shown: w.agents, hidden: 0) }
    let home = w.agents.filter(\.home)
    let others = w.agents.filter { !$0.home }
    if searching { return BotChats(shown: home + others, hidden: 0) }
    let collapsed = others.enumerated().filter { i, a in
        i < limit || agentNeedsMe(f, a, w.ws) || agentRunning(f, a, w.ws)
    }.map(\.element)
    let hidden = others.count - collapsed.count
    return BotChats(shown: home + (expanded ? others : collapsed), hidden: hidden)
}

/// The key a bot's sub-group is collapsed by in `closedGroups` (next to the project keys).
public func botGroupKey(_ w: BoardWorkspace) -> String { "bot:" + botKey(w) }

/// What the board draws for one view. With `pinBots` the Bots group is taken out of the regular content and
/// drawn on top in every view; `visible` still has every workspace, for the counts row.
public struct BoardContent: Equatable, Sendable {
    public var visible: [VisibleWorkspace] = []
    public var pinned: ProjectGroup?
    public var list: [ListItem] = []
    public var tree: [TreeNode] = []
    public var projects: [ProjectGroup] = []
    /// The groups the Collapse all button acts on: the pinned Bots group first, the Projects groups, and every
    /// bot's sub-group in the Bots group.
    public var groupKeys: [String] {
        let groups = (pinned.map { [$0] } ?? []) + projects
        return groups.map(\.key) + groups.filter { $0.key == BOTS_PROJECT }.flatMap { $0.nodes.map { botGroupKey($0.ws.ws) } }
    }
}

/// The board's keyboard stops (`navStops`) with each bot's sub-group: a header stop before the bot's chats, and no
/// chats while the sub-group is collapsed.
public func boardStops(_ content: BoardContent, view: ViewName, f: Family, closed: Set<String>, expandedBots: Set<String>,
                       searching: Bool) -> [NavStop] {
    let stops = navStops(content, view: view, f: f, closed: closed, expandedBots: expandedBots, searching: searching)
    let bots = ((content.pinned.map { [$0] } ?? []) + content.projects).first { $0.key == BOTS_PROJECT }
    guard let bots, !closed.contains(BOTS_PROJECT) else { return stops }
    var botOfWs: [String: BoardWorkspace] = [:]
    for n in bots.nodes { botOfWs[n.ws.ws.id] = n.ws.ws }
    var out: [NavStop] = []
    var inBots = false
    var lastBot: String?
    for s in stops {
        switch s {
        case .group(let k):
            inBots = k == BOTS_PROJECT
            lastBot = nil
            out.append(s)
            if inBots {
                // Bots with no chat shown still get their header (in the order the group draws them).
                for n in bots.nodes where !stops.contains(where: { if case .card(_, let ws) = $0 { return ws == n.ws.ws.id } else { return false } }) {
                    out.append(.group(botGroupKey(n.ws.ws)))
                }
            }
        case .card(_, let ws):
            guard inBots, let w = botOfWs[ws] else { out.append(s); continue }
            let key = botGroupKey(w)
            if lastBot != key { out.append(.group(key)); lastBot = key }
            if !closed.contains(key) { out.append(s) }
        }
    }
    return out
}

public func boardContent(_ snap: BoardSnapshot, _ f: Family, _ query: BoardQuery, pinBots: Bool) -> BoardContent {
    var c = BoardContent()
    c.visible = visibleWorkspaces(snap, f, query)
    var rest = c.visible
    if pinBots && query.view != .runs {
        let bots = c.visible.filter { $0.ws.project == BOTS_PROJECT }
        rest = c.visible.filter { $0.ws.project != BOTS_PROJECT }
        c.pinned = projectGroupsUnsorted(snap, f, bots).first
    }
    switch query.view {
    case .list: c.list = listItems(rest)
    case .tree: c.tree = treeOf(snap, f, rest)
    case .projects: c.projects = projectGroups(snap, f, rest)
    case .runs: break
    }
    return c
}

// MARK: Project names

public struct RepoRow: Equatable, Sendable {
    public var host: String, id: String, path: String
    public var displayName: String?
    public var canonicalKey: String?
    public init(host: String, id: String, path: String, displayName: String? = nil, canonicalKey: String? = nil) {
        self.host = host; self.id = id; self.path = path; self.displayName = displayName; self.canonicalKey = canonicalKey
    }
}

public func folderOf(_ path: String) -> String {
    var p = Substring(path)
    while let l = p.last, l == "/" || l == "\\" { p = p.dropLast() }
    return String(p.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? Substring(path))
}

public func projectKeyOf(_ r: RepoRow) -> String {
    if let k = r.canonicalKey, !k.isEmpty { return k }
    return folderKeyOf(r)
}

/// The key of a repository without a Git remote.
func folderKeyOf(_ r: RepoRow) -> String { "\(r.host):\(r.path)" }

/// A name the person set in Orca (one that differs from the folder name) wins on any host; else this computer's.
public func projectNames(_ repos: [RepoRow], localHost: String = LOCAL_HOST) -> [String: String] {
    var best: [String: (name: String, custom: Bool, local: Bool)] = [:]
    for r in repos {
        let key = projectKeyOf(r)
        let display = (r.displayName ?? "")
        let name = display.isEmpty ? folderOf(r.path) : display
        let custom = !display.isEmpty && display != folderOf(r.path)
        let local = r.host == localHost
        if let prev = best[key] {
            if (custom && !prev.custom) || (custom == prev.custom && local && !prev.local) { best[key] = (name, custom, local) }
        } else { best[key] = (name, custom, local) }
    }
    return best.mapValues(\.name)
}

// MARK: Parent line

public struct ParentRef: Equatable, Sendable {
    public var parent: BoardWorkspace
    public var label: String
    public var otherHost: String?
    public var chat: String?
}

public func parentRef(_ snap: BoardSnapshot, _ f: Family, _ w: BoardWorkspace) -> ParentRef? {
    guard let pid = w.parentId, let p = f.byId[pid] else { return nil }
    let a = latestOf(p)
    let chat = nonEmpty(a?.title) ?? nonEmpty(a?.prompt)
    return ParentRef(parent: p, label: wsLabel(snap, p), otherHost: p.host != w.host ? p.host : nil, chat: chat)
}

/// `child of web-shop/main on Local · Checkout redesign`
public func parentLineText(_ r: ParentRef) -> String {
    let who = r.otherHost.map { L("%@ on %@", r.label, $0) } ?? r.label
    return L("child of %@", who) + (r.chat.map { " · \($0)" } ?? "")
}

/// The parent line in three parts, so a view can draw the bot's avatar before a bot parent's name:
/// `child of ` · `Bots/Researcher` · ` · Compare plans` (the words around the name follow the language).
public func parentLineParts(_ r: ParentRef) -> (before: String, label: String, after: String) {
    let full = parentLineText(r)
    guard let at = full.range(of: r.label) else { return (full, "", "") }
    return (String(full[..<at.lowerBound]), r.label, String(full[at.upperBound...]))
}

// MARK: Fork line

public struct ForkRef: Equatable, Sendable {
    /// The source chat's title, or nil when it is not on the board.
    public var title: String?
    /// The source chat's last activity (ms since 1970), when it is on the board.
    public var updatedAt: Int64?
}

/// Where a forked chat came from: the source chat on the same host, when the board has it. Nil when the chat is
/// not a fork (or its host is read through the CLI, which does not say).
public func forkRef(_ f: Family, _ a: BoardAgent, _ w: BoardWorkspace) -> ForkRef? {
    guard let src = a.forkedFrom, !src.isEmpty else { return nil }
    guard let hit = f.bySession["\(w.host)|\(src)"] else { return ForkRef(title: nil, updatedAt: nil) }
    let t = nonEmpty(hit.agent.title) ?? nonEmpty(hit.agent.prompt) ?? L("(untitled)")
    return ForkRef(title: t, updatedAt: hit.agent.updatedAt == 0 ? nil : hit.agent.updatedAt)
}

/// `forked from Checkout redesign · 2h`, or `forked from another chat`.
public func forkLineText(_ r: ForkRef, now: Int64) -> String {
    guard let t = r.title else { return L("forked from another chat") }
    return L("forked from %@", t) + (r.updatedAt.map { " · \(ago($0, now: now))" } ?? "")
}

// MARK: Card elements

public enum CardElement: String, CaseIterable, Codable, Sendable {
    case project, host, parent, reply, status, children, agent, time, subagents, terminal, pr, fork
    public var label: String {
        switch self {
        case .project: L("Project / workspace"); case .host: L("Machine"); case .parent: L("Parent"); case .reply: L("Last reply")
        case .status: L("Status label"); case .children: L("Children summary"); case .agent: L("Agent kind"); case .time: L("Time")
        case .subagents: L("Background tasks"); case .terminal: L("Terminal tag"); case .pr: L("Pull requests"); case .fork: L("Fork source")
        }
    }
}

/// What the person hid. Stored as hidden rather than shown, so an element added later shows by default.
public typealias HiddenElements = Set<CardElement>
public func hiddenCount(_ h: HiddenElements) -> Int { h.count }
public func elementsTooltip(_ h: HiddenElements) -> String { h.isEmpty ? L("Card elements") : L("Card elements (%d hidden)", h.count) }

// MARK: Card actions

public let ORCA_SESSION_PREFIX = "orca_session_id:"
public var NO_ORCA_SESSION: String { L("This agent has no Orca session id yet") }

/// `orca_session_id:<id>`, never with the prefix twice; nil when the agent has none.
public func orcaSessionRef(_ a: BoardAgent) -> String? {
    guard let id = a.orcaSessionId?.trimmingCharacters(in: .whitespaces), !id.isEmpty else { return nil }
    return id.hasPrefix(ORCA_SESSION_PREFIX) ? id : ORCA_SESSION_PREFIX + id
}

public func canMarkRead(_ a: BoardAgent, _ w: BoardWorkspace) -> Bool {
    !w.floating && w.selector != nil && (w.unread || cardStatus(a, w).status == .unread)
}
public func canCopyPath(_ w: BoardWorkspace) -> Bool { !w.floating && !w.path.isEmpty }

/// "now", "5m", "3h", "2d"; "—" for no time.
public func ago(_ ms: Int64, now: Int64) -> String {
    if ms == 0 { return "—" }
    let s = max(0, Double(now - ms) / 1000)
    if s < 60 { return L("now") }
    if s < 3600 { return L("%dm", Int(s / 60)) }
    if s < 86400 { return L("%dh", Int(s / 3600)) }
    return L("%dd", Int(s / 86400))
}

/// Collapse/expand all in Projects. `keys` are the groups visible now; groups hidden by a filter keep their state.
/// True when no visible group is open (and there is at least one group).
public func allCollapsed(keys: [String], closed: Set<String>) -> Bool {
    !keys.isEmpty && keys.allSatisfy { closed.contains($0) }
}

/// The new set of closed groups after pressing the button: collapse every visible group unless all are already collapsed.
public func toggleAll(keys: [String], closed: Set<String>) -> Set<String> {
    allCollapsed(keys: keys, closed: closed) ? closed.subtracting(keys) : closed.union(keys)
}
