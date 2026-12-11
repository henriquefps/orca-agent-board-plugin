import SwiftUI
import AppKit
import AgentBoardCore

typealias AgentBoardStatus = CardStatus

/// What the last reads learned, to skip slow calls (repo list, floating chats) on most polls.
final class ReadCache: @unchecked Sendable {
    var repos: [String: (at: Date, repos: [RepoRow])] = [:]
    var floating: (at: Date, ws: BoardWorkspace?)?
}

struct CloseSheetRequest: Identifiable {
    let id = UUID()
    var rows: [CloseRow]
    /// Opened from one workspace header.
    var single: Bool
}

/// One "Close" run: the confirmed ids in order, the one being removed, and what happened to each.
struct ClosingRun: Equatable {
    var ids: [String]
    var current: String?
    var outcomes: [String: CloseOutcome] = [:]
    var finished = false
    var summary: String {
        let v = outcomes.values
        return closeSummaryText(closed: v.filter { $0 == .closed }.count,
                                skipped: v.filter { if case .skipped = $0 { true } else { false } }.count,
                                failed: v.filter { if case .failed = $0 { true } else { false } }.count)
    }
}

struct Toast: Equatable, Identifiable { let id = UUID(); var text: String; var tone: Tone
    enum Tone { case info, success, warning, danger } }

@MainActor
final class BoardStore: ObservableObject {
    static let shared = BoardStore()
    let prefs = Prefs.shared

    @Published private(set) var snapshot = BoardSnapshot()
    @Published private(set) var fam = Family(byId: [:], kids: [:])
    @Published private(set) var loaded = false
    @Published private(set) var refreshing = false
    @Published private(set) var now = Int64(Date().timeIntervalSince1970 * 1000)
    @Published var toast: Toast?
    @Published var view: ViewName
    @Published var search = ""
    /// The last reveal reply, for the About line in Settings and for tests.
    @Published private(set) var lastReveal: String?
    /// The board's keyboard selection: a card or a Projects group header. Nil until a key or a click sets it.
    @Published var selection: NavStop?
    /// Bumped by ⌘F: the search field takes the focus.
    @Published var focusSearch = 0

    /// Pull request states from `gh` (open and draft ones refreshed at most every 60 s, merged and closed kept).
    @Published private(set) var prCache = PrCache()
    /// The uncommitted check of the close candidates, by workspace id, and when it ran.
    @Published private(set) var dirty: [String: DirtyState] = [:]
    private var dirtyAt: [String: Int64] = [:]
    /// The "Close merged worktrees" sheet, when open, and the run it started.
    @Published var closeSheet: CloseSheetRequest?
    @Published private(set) var closing: ClosingRun?

    private var gh: GitHubClient?
    private var ghCheckedAt: Date?
    private var ghLogged = false
    private var prBusy = false
    private var dirtyBusy = false
    private var demoRemoved: Set<String> = []

    private let cache = ReadCache()
    private var pollTask: Task<Void, Never>?
    private var clock: Timer?
    private let reveal = RevealClient()
    private var runner: CliRunner?
    private var toastTask: Task<Void, Never>?

    init() { view = Prefs.shared.defaultView }

    /// `AGENTBOARD_DEMO=1`: invented data instead of Orca's, for screenshots without anyone's real chats.
    static let demo = ProcessInfo.processInfo.environment["AGENTBOARD_DEMO"] == "1"

    /// `AGENTBOARD_ONLY=<text>`: only workspaces whose name or path contains the text, for checks on a throwaway
    /// worktree (the close sheet then can only ever list that one).
    static let only = ProcessInfo.processInfo.environment["AGENTBOARD_ONLY"].flatMap { $0.isEmpty ? nil : $0 }

    var needsMe: Int { needsMeCount(snapshot) }
    var query: BoardQuery { BoardQuery(view: view, host: prefs.host, q: search, filters: prefs.filters, now: now) }

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let secs = self?.prefs.refreshSeconds ?? 15
                try? await Task.sleep(for: .seconds(secs))
            }
        }
        clock = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Int64(Date().timeIntervalSince1970 * 1000) }
        }
    }

    // MARK: Reading Orca

    func refresh() async {
        if refreshing { return }
        refreshing = true
        defer { refreshing = false }
        let t0 = Date()
        if Self.demo {
            var s = demoSnapshot(now: Int64(Date().timeIntervalSince1970 * 1000))
            s.workspaces.removeAll { demoRemoved.contains($0.id) }
            s.tookMs = 42
            apply(s); return
        }
        guard let cmd = OrcaCLI.resolve(override: prefs.cliPath) else {
            var s = BoardSnapshot(); s.notices = [NOTICE_NO_CLI]
            apply(s); return
        }
        let run = CliRunner(command: cmd)
        runner = run
        var snap = await Self.read(run, floating: prefs.floatingChats, cache: cache)
        if let only = Self.only { snap.workspaces.removeAll { !$0.name.contains(only) && !$0.path.contains(only) } }
        snap.at = Int64(Date().timeIntervalSince1970 * 1000)
        snap.tookMs = Int(Date().timeIntervalSince(t0) * 1000)
        apply(snap)
    }

    private func apply(_ s: BoardSnapshot) {
        snapshot = s
        fam = family(s.workspaces)
        now = Int64(Date().timeIntervalSince1970 * 1000)
        loaded = true
        if !prefs.host.isEmpty && !s.hosts.isEmpty && !s.hosts.contains(prefs.host) { prefs.host = "" }
        Task { await refreshPullRequests() }
    }

    // MARK: Pull requests and the uncommitted check

    func prStatus(_ pr: BoardPr) -> PrStatus? { prCache.status(pr) }
    /// No PR read or uncommitted check running (for the self-tests).
    var prIdle: Bool { !prBusy && !dirtyBusy }

    /// Rows for the close sheet: eligible worktrees and the ones that can't be verified.
    var closeRowsNow: [CloseRow] { closeRows(snapshot, status: { [prCache] in prCache.status($0) }, dirty: dirty) }
    var closableCount: Int { closeRowsNow.filter(\.eligible).count }
    func closeRow(_ w: BoardWorkspace) -> CloseRow? { closeRowsNow.first { $0.id == w.id } }

    /// Asks `gh` for the PRs that are due (never more than once a minute each, merged and closed ones once), then
    /// checks the close candidates for uncommitted changes. Runs beside the agent polling and never holds it up:
    /// without `gh`, or signed out, it logs once and shows nothing.
    func refreshPullRequests() async {
        if Self.demo {
            prCache = demoPrStatuses()
            dirty = demoDirtyStates(snapshot)
            return
        }
        if prBusy { return }
        prBusy = true
        defer { prBusy = false }
        if gh == nil || ghCheckedAt.map({ Date().timeIntervalSince($0) > 600 }) == true {
            ghCheckedAt = Date()
            let client = GitHubClient()
            let why = await Task.detached { client.unavailableReason() }.value
            if let why {
                gh = nil
                if !ghLogged { ghLogged = true; NSLog("agent-board: pull request status off: %@", why) }
                return
            }
            gh = client
        }
        guard let gh else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let due = prCache.due(prRefs(snapshot.workspaces), now: now)
        if !due.isEmpty {
            let answers: [(String, String, [Int], [Int: PrStatus]?)] = await withTaskGroup(of: (String, String, [Int], [Int: PrStatus]?).self) { group in
                var out: [(String, String, [Int], [Int: PrStatus]?)] = []
                var started = 0
                for d in due {
                    if started >= 4, let r = await group.next() { out.append(r) }
                    group.addTask { (d.owner, d.name, d.numbers, gh.fetch(owner: d.owner, name: d.name, numbers: d.numbers)) }
                    started += 1
                }
                for await r in group { out.append(r) }
                return out
            }
            var c = prCache
            for (owner, name, asked, answer) in answers { c.store(owner: owner, name: name, asked: asked, answer: answer ?? [:], at: now) }
            prCache = c
        }
        await refreshDirty()
    }

    /// Runs the uncommitted check for close candidates not checked in the last minute (or `only`, now).
    func refreshDirty(only: [String]? = nil) async {
        if Self.demo { dirty = demoDirtyStates(snapshot); return }
        if dirtyBusy && only == nil { return }
        dirtyBusy = true
        defer { dirtyBusy = false }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let cands = snapshot.workspaces.filter { w in
            if let only { return only.contains(w.id) }
            return isCloseCandidate(w, status: { [prCache] in prCache.status($0) }) && now - (dirtyAt[w.id] ?? 0) >= 60_000
        }
        if cands.isEmpty { return }
        let result = await Task.detached { DirtyChecker().check(cands) }.value
        for (id, st) in result { dirty[id] = st; dirtyAt[id] = now }
    }

    // MARK: Closing merged worktrees

    /// Opens the confirmation sheet: every row, or only `only` (a header's "Close worktree…"). The candidates are
    /// checked again first, so the sheet never offers a worktree on an old answer.
    func openCloseSheet(only: String? = nil) async {
        let ids = closeRowsNow.map(\.id).filter { only == nil || $0 == only }
        await refreshDirty(only: ids)
        let rows = closeRowsNow.filter { only == nil || $0.id == only }
        guard !rows.isEmpty else { say(L("No merged worktree to close."), .info); return }
        closing = nil
        closeSheet = CloseSheetRequest(rows: rows, single: only != nil)
    }

    /// Removes the confirmed worktrees, one at a time. Before any removal it reads Orca and runs the uncommitted
    /// check again, and removes only confirmed ids that are still eligible; nothing outside `ids` is ever touched.
    func closeConfirmed(_ ids: [String]) async {
        guard closing == nil || closing?.finished == true, !ids.isEmpty else { return }
        var run = ClosingRun(ids: ids)
        closing = run
        if !Self.demo { await refresh() }
        await refreshDirty(only: ids)
        let check = recheck(confirmed: ids, snapshot, status: { [prCache] in prCache.status($0) }, dirty: dirty)
        for (id, why) in check.skipped { run.outcomes[id] = .skipped(why) }
        closing = run
        for w in check.go {
            run.current = w.id
            closing = run
            if Self.demo {
                try? await Task.sleep(for: .milliseconds(700))
                demoRemoved.insert(w.id)
                run.outcomes[w.id] = .closed
            } else if let args = removeArgs(w), let cli = runner {
                let r = await cli.run(args, timeout: 180)
                run.outcomes[w.id] = r.error.map { .failed($0) } ?? .closed
            } else {
                run.outcomes[w.id] = .failed(L("Orca CLI not found"))
            }
            if run.outcomes[w.id] == .closed { dirty[w.id] = nil; dirtyAt[w.id] = nil }
            closing = run
        }
        run.current = nil
        run.finished = true
        closing = run
        let n = run.outcomes.values.filter { $0 == .closed }.count
        say(run.summary, n == ids.count ? .success : .warning)
        await refresh()
    }

    nonisolated static func read(_ run: CliRunner, floating: Bool, cache: ReadCache) async -> BoardSnapshot {
        let envs = await run.run(["environment", "list"])
        let hosts = hostsFromEnvironments(envs.json ?? .null)
        let cached = cache.repos
        let results: [(CliHostData, [RepoRow]?)] = await withTaskGroup(of: (Int, CliHostData, [RepoRow]?).self) { group in
            for (i, h) in hosts.enumerated() {
                group.addTask {
                    var repos = cached[h.env]?.repos ?? []
                    var fresh: [RepoRow]?
                    if let c = cached[h.env], Date().timeIntervalSince(c.at) < 60 {} else {
                        let r = await run.run(["repo", "list", "--environment", h.env])
                        if let j = r.json { repos = reposFromCli(host: h.label, j); fresh = repos }
                    }
                    let ps = await run.run(["worktree", "ps", "--limit", "10000", "--environment", h.env])
                    let data = ps.json != nil ? CliHostData(host: h, ps: ps.json, repos: repos) : CliHostData(host: h, repos: repos, error: ps.error ?? "no answer")
                    return (i, data, fresh)
                }
            }
            var out: [(Int, CliHostData, [RepoRow]?)] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
        }
        for (d, fresh) in results { if let fresh { cache.repos[d.host.env] = (Date(), fresh) } }

        var extra: BoardWorkspace?
        if floating {
            if let c = cache.floating, Date().timeIntervalSince(c.at) < 20 { extra = c.ws } else {
                if let ids = await Task.detached(operation: { FloatingStore.read() }).value, !ids.isEmpty {
                    var shows: [JSON] = []
                    for id in ids { if let j = await run.run(["agent", "show", id], timeout: 10).json { shows.append(j) } }
                    extra = floatingWorkspace(shows)
                }
                cache.floating = (Date(), extra)
            }
        }
        var snap = snapshotFromCli(results.map(\.0), extra: extra.map { [$0] } ?? [])
        if envs.error != nil, hosts.count == 1 { snap.notices.append(L("Could not list paired servers: %@", envs.error ?? "")) }
        return snap
    }

    // MARK: Opening an agent in this Mac's Orca window

    /// Opens the agent (or the workspace's newest agent) in this Mac's Orca window. `bringToFront` overrides the
    /// setting (the switcher's ⌘Enter). Returns whether Orca opened it; the toast says what happened either way.
    @discardableResult
    func open(_ a: BoardAgent?, in w: BoardWorkspace, bringToFront: Bool? = nil) async -> Bool {
        let front = bringToFront ?? prefs.bringOrcaToFront
        if Self.demo { say(L("Demo data: nothing to open in Orca"), .info); return false }
        if let target = revealTarget(workspace: w, agent: a) {
            let out = await reveal.reveal(target)
            lastReveal = out.summary
            if out.ok {
                say(L("Opened in Orca: %@", w.floating ? L("floating workspace") : "\(w.repo)/\(w.name)"), .success)
                if front { Self.activateOrca() }
                return true
            }
            if w.env == "local", w.selector != nil, await activateLocal(w, front: front) { return true }
            say(L("Could not open %@ agent in this window: %@", w.host, out.summary), .danger)
            return false
        }
        if w.env == "local", w.selector != nil, await activateLocal(w, front: front) { return true }
        say(w.env == "local" ? L("Orca could not open this workspace.") : L("%@ workspace: open one of its agents to show it here.", w.host), .warning)
        return false
    }

    private func activateLocal(_ w: BoardWorkspace, front: Bool) async -> Bool {
        guard let sel = w.selector, let run = runner else { return false }
        let r = await run.run(["worktree", "activate", "--environment", w.env, "--worktree", sel])
        if r.error == nil {
            lastReveal = "worktree activate"
            say(L("Opened in Orca: %@", "\(w.repo)/\(w.name)"), .success)
            if front { Self.activateOrca() }
            return true
        }
        return false
    }

    static func activateOrca() {
        let url = URL(fileURLWithPath: "/Applications/Orca.app")
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }

    func agent(orcaSession id: String) -> (BoardAgent, BoardWorkspace)? {
        for w in snapshot.workspaces { for a in w.agents where orcaSessionRef(a) == id || a.orcaSessionId == id { return (a, w) } }
        return nil
    }

    // MARK: Keyboard navigation

    var searching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The selectable stops of the current view, exactly as the board draws them.
    var stops: [NavStop] {
        let content = boardContent(snapshot, fam, query, pinBots: prefs.showBotsBoard)
        return navStops(content, view: view, f: fam, closed: prefs.closedGroups, expandedBots: prefs.expandedBots, searching: searching)
    }

    func moveSelection(by delta: Int) {
        selection = AgentBoardCore.moveSelection(stops, from: selection, by: delta)
    }

    /// The selected card's agent and workspace (with all its agents), when the selection is a card still on the board.
    var selectedCard: (BoardAgent, BoardWorkspace)? {
        guard case .card(let aid, let wid) = selection, let w = fam.byId[wid], let a = w.agents.first(where: { $0.id == aid }) else { return nil }
        return (a, w)
    }

    /// Enter: opens the selected card, or toggles the selected group.
    func activateSelection() {
        if let (a, w) = selectedCard { Task { await open(a, in: w) }; return }
        if case .group(let k) = selection { setGroup(k, open: prefs.closedGroups.contains(k)) }
    }

    /// R: marks the selected card's workspace read, when the card menu would offer it.
    func markSelectionRead() {
        guard let (a, w) = selectedCard, canMarkRead(a, w) else { return }
        Task { await markRead(w) }
    }

    /// ← / →: on a group header, collapse or expand it; on a card in a Projects group, ← collapses its group and
    /// selects the header.
    @discardableResult
    func collapseOrExpand(open: Bool) -> Bool {
        guard let sel = selection, let key = groupOf(sel, in: stops) else { return false }
        if !sel.isGroup && open { return false }
        setGroup(key, open: open)
        selection = .group(key)
        return true
    }

    func setGroup(_ key: String, open: Bool) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if open { prefs.closedGroups.remove(key) } else { prefs.closedGroups.insert(key) }
        }
    }

    // MARK: Card actions

    func copy(_ text: String, what: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        say(L("Copied %@", what), .success)
    }

    func markRead(_ w: BoardWorkspace) async {
        guard let sel = w.selector, let run = runner else { return }
        let r = await run.run(["worktree", "set", "--environment", w.env, "--worktree", sel, "--read"])
        if let e = r.error { say(L("Could not mark %@ read: %@", "\(w.repo)/\(w.name)", e), .danger); return }
        say(L("Marked %@ read", "\(w.repo)/\(w.name)"), .success)
        await refresh()
    }

    func say(_ text: String, _ tone: Toast.Tone = .info) {
        let t = Toast(text: text, tone: tone)
        withAnimation(.easeOut(duration: 0.15)) { toast = t }
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(tone == .danger ? 6 : 3))
            if !Task.isCancelled { withAnimation { if self?.toast?.id == t.id { self?.toast = nil } } }
        }
    }
}
