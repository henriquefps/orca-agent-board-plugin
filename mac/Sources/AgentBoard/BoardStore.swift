import SwiftUI
import AppKit
import AgentBoardCore

typealias AgentBoardStatus = CardStatus

/// What the last reads learned, to skip slow calls (repo list, floating chats) on most polls.
final class ReadCache: @unchecked Sendable {
    var repos: [String: (at: Date, repos: [RepoRow])] = [:]
    var floating: (at: Date, ws: BoardWorkspace?)?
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

    private let cache = ReadCache()
    private var pollTask: Task<Void, Never>?
    private var clock: Timer?
    private let reveal = RevealClient()
    private var runner: CliRunner?
    private var toastTask: Task<Void, Never>?

    init() { view = Prefs.shared.defaultView }

    /// `AGENTBOARD_DEMO=1`: invented data instead of Orca's, for screenshots without anyone's real chats.
    static let demo = ProcessInfo.processInfo.environment["AGENTBOARD_DEMO"] == "1"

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

    func open(_ a: BoardAgent?, in w: BoardWorkspace) async {
        if Self.demo { say(L("Demo data: nothing to open in Orca"), .info); return }
        if let target = revealTarget(workspace: w, agent: a) {
            let out = await reveal.reveal(target)
            lastReveal = out.summary
            if out.ok {
                say(L("Opened in Orca: %@", w.floating ? L("floating workspace") : "\(w.repo)/\(w.name)"), .success)
                if prefs.bringOrcaToFront { Self.activateOrca() }
                return
            }
            if w.env == "local", w.selector != nil, await activateLocal(w) { return }
            say(L("Could not open %@ agent in this window: %@", w.host, out.summary), .danger)
            return
        }
        if w.env == "local", w.selector != nil, await activateLocal(w) { return }
        say(w.env == "local" ? L("Orca could not open this workspace.") : L("%@ workspace: open one of its agents to show it here.", w.host), .warning)
    }

    private func activateLocal(_ w: BoardWorkspace) async -> Bool {
        guard let sel = w.selector, let run = runner else { return false }
        let r = await run.run(["worktree", "activate", "--environment", w.env, "--worktree", sel])
        if r.error == nil {
            lastReveal = "worktree activate"
            say(L("Opened in Orca: %@", "\(w.repo)/\(w.name)"), .success)
            if prefs.bringOrcaToFront { Self.activateOrca() }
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
