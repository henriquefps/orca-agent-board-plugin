import Foundation

// The board's read cycle: the host list, each host through OrcaLink first and the CLI as fallback, the floating
// workspace, the health record of every fetch, and the snapshot built from it with each away host's last good
// answer. The connection layer sits behind `BoardLinkReads`, so the cycle runs (and is tested) without OrcaLink.

/// What the read cycle needs from the connection layer, one long-lived link per host. The Mac app adapts its
/// `LinkManager`; nil means no OrcaLink at all (every host through the CLI).
public protocol BoardLinkReads: AnyObject, Sendable {
    /// At least one host is connected over OrcaLink.
    var anyConnected: Bool { get }
    /// Makes the links match `orca environment list` (called only when the list answered).
    func sync(environments: JSON)
    /// The host's data over OrcaLink when that is its path; else no data, whether its link should be up and is not
    /// (the health strip shows it degraded), and why.
    func read(label: String) async -> (data: CliHostData?, linkDown: Bool, error: String?)
    /// Why the host's link is down, when it should be up.
    func downReason(label: String) -> String?
    /// The floating workspace over this computer's link; `ok` false when the link cannot say (the CLI reads it).
    func floating() async -> (ok: Bool, ws: BoardWorkspace?)
}

/// What the last reads learned, to skip slow calls (repo list, floating chats) on most polls.
public final class ReadCache: @unchecked Sendable {
    public var repos: [String: (at: Date, repos: [RepoRow])] = [:]
    public var floating: (at: Date, ws: BoardWorkspace?)?
    /// `orca environment list`, reused for up to 60 s while OrcaLink serves the reads.
    public var envs: (at: Date, json: JSON, error: String?)?
    /// Each host's last answer (good or failed), reused by refreshes that read only some hosts.
    public var lastData: [String: CliHostData] = [:]
    public init() {}
}

/// What one poll learned: each host's answer, its fetch record, and the floating workspace.
public struct HostRead {
    public var hosts: [CliHost] = []
    public var data: [CliHostData] = []
    public var fetches: [HostFetch] = []
    public var endpoints: [String: String] = [:]
    public var extra: BoardWorkspace?
    public var envError: String?
    /// Hosts OrcaLink read this time.
    public var linkHosts: [String] = []
    public init(hosts: [CliHost] = [], data: [CliHostData] = [], fetches: [HostFetch] = [], endpoints: [String: String] = [:],
                extra: BoardWorkspace? = nil, envError: String? = nil, linkHosts: [String] = []) {
        self.hosts = hosts; self.data = data; self.fetches = fetches; self.endpoints = endpoints; self.extra = extra
        self.envError = envError; self.linkHosts = linkHosts
    }
}

public enum BoardRead {
    /// One host through the CLI: `repo list` (cached 60 s) and `worktree ps`, as before 0.8.0.
    public static func cliRead(_ run: CliRunner, _ h: CliHost, cached: (at: Date, repos: [RepoRow])?, freshRepos: Bool = false)
        async -> (data: CliHostData, fresh: [RepoRow]?, partial: String?) {
        var repos = cached?.repos ?? []
        var fresh: [RepoRow]?
        var partial: String?
        if !freshRepos, let c = cached, Date().timeIntervalSince(c.at) < 60 {} else {
            let r = await run.run(["repo", "list", "--environment", h.env])
            if let j = r.json { repos = reposFromCli(host: h.label, j); fresh = repos } else { partial = r.error ?? "repo list: no answer" }
        }
        let ps = await run.run(["worktree", "ps", "--limit", "10000", "--environment", h.env])
        let data = ps.json != nil ? CliHostData(host: h, ps: ps.json, repos: repos) : CliHostData(host: h, repos: repos, error: ps.error ?? "no answer")
        return (data, fresh, partial)
    }

    /// The floating workspace through the CLI: chat ids from Orca's session store, then `orca agent show` each.
    public static func cliFloating(_ run: CliRunner) async -> BoardWorkspace? {
        guard let ids = await Task.detached(operation: { FloatingStore.read() }).value, !ids.isEmpty else { return nil }
        var shows: [JSON] = []
        for id in ids { if let j = await run.run(["agent", "show", id], timeout: 10).json { shows.append(j) } }
        return floatingWorkspace(shows)
    }

    /// One read of every host (or with `only`, just those hosts, the others keeping their last answer).
    /// `localName` names this computer's endpoint in the health strip ("this Mac"). `offline` hosts fail with a
    /// simulated connect error (a test switch).
    public static func fetch(_ run: CliRunner, floating: Bool, cache: ReadCache, fallback: [CliHost], offline: Set<String>,
                             links: BoardLinkReads? = nil, only: Set<String>? = nil, localName: String) async -> HostRead {
        // The host list. While OrcaLink serves reads it is reused for up to 60 s, so a pushed change never waits
        // for a CLI process; without OrcaLink it is read every cycle, as before.
        let linkUp = links?.anyConnected ?? false
        let envJSON: JSON, envError: String?
        if let c = cache.envs, only != nil || linkUp, Date().timeIntervalSince(c.at) < 60 {
            envJSON = c.json; envError = c.error
        } else {
            let envs = await run.run(["environment", "list"])
            envJSON = envs.json ?? .null; envError = envs.error
            cache.envs = (Date(), envJSON, envError)
            // A failed list would drop the paired servers' links: keep them until the list answers again.
            if envs.error == nil { links?.sync(environments: envJSON) }
        }
        var hosts = hostsFromEnvironments(envJSON)
        // The list itself failed: keep asking the hosts known so far, so none of them vanishes.
        if envError != nil, hosts.count == 1, fallback.count > 1 { hosts = fallback }
        var endpoints: [String: String] = [LOCAL_HOST: localName]
        for e in envJSON["environments"].array { if let n = endpointNameOf(environment: e) { endpoints[e["name"].string] = n } }
        let cached = cache.repos
        let last = cache.lastData
        typealias Row = (Int, CliHostData, [RepoRow]?, HostFetch?)
        let results: [(CliHostData, [RepoRow]?, HostFetch?)] = await withTaskGroup(of: Row.self) { group in
            for (i, h) in hosts.enumerated() {
                group.addTask {
                    // Not asked this time: the last answer stands (and the health strip keeps its record).
                    if let only, !only.contains(h.label), let prev = last[h.label] { return (i, prev, nil, nil) }
                    let t0 = Date()
                    func ms() -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
                    func stamp() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
                    if offline.contains(h.label) {
                        let why = "connect ECONNREFUSED (simulated by AGENTBOARD_FAKE_OFFLINE)"
                        return (i, CliHostData(host: h, repos: cached[h.env]?.repos ?? [], error: why), nil,
                                HostFetch(host: h.label, at: stamp(), durationMs: 0, error: why))
                    }
                    var linkDown = false
                    var linkReason: String?
                    if let links {
                        let r = await links.read(label: h.label)
                        if var d = r.data {
                            d.host = h
                            return (i, d, d.repos, HostFetch(host: h.label, at: stamp(), durationMs: ms(), via: .link))
                        }
                        linkDown = r.linkDown
                        linkReason = r.error ?? links.downReason(label: h.label)
                    }
                    let c = await cliRead(run, h, cached: cached[h.env])
                    let fetch = HostFetch(host: h.label, at: stamp(), durationMs: ms(), error: c.data.error,
                                          partialError: c.data.error == nil ? c.partial : nil, via: .cli, linkDown: linkDown, linkReason: linkReason)
                    return (i, c.data, c.fresh, fetch)
                }
            }
            var out: [Row] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2, $0.3) }
        }
        for (d, fresh, fetch) in results {
            if fetch != nil, let fresh { cache.repos[d.host.env] = (Date(), fresh) }
            cache.lastData[d.host.label] = d
        }

        var extra: BoardWorkspace?
        if floating {
            if let only, !only.contains(LOCAL_HOST) {
                extra = cache.floating?.ws
            } else {
                let viaLink: (ok: Bool, ws: BoardWorkspace?) = await links?.floating() ?? (false, nil)
                if viaLink.ok {
                    extra = viaLink.ws
                    cache.floating = (Date(), extra)
                } else if let c = cache.floating, Date().timeIntervalSince(c.at) < 20 {
                    extra = c.ws
                } else {
                    extra = await cliFloating(run)
                    cache.floating = (Date(), extra)
                }
            }
        }
        let linkHosts = results.compactMap { $0.2?.via == .link ? $0.2?.host : nil }
        return HostRead(hosts: hosts, data: results.map(\.0), fetches: results.compactMap(\.2), endpoints: endpoints, extra: extra,
                        envError: envError, linkHosts: linkHosts)
    }
}

/// What the board keeps between reads (memory only): each host's health and last good answer, the hosts known so
/// far, and when the last read of every host began.
public struct BoardReadState {
    public var tracker = HealthTracker()
    public var staleCache = StaleCache()
    /// The hosts of the last read that listed any, asked again when the host list fails.
    public var lastHosts: [CliHost] = []
    public var lastFullRead = Date.distantPast
    public init() {}

    /// A read begins: a full one (or the first) restarts the 60 s safety poll.
    public mutating func began(only: Set<String>?, loaded: Bool, at t: Date) {
        if only == nil || !loaded { lastFullRead = t }
    }

    /// What one poll tick reads (`PollPolicy`): nil every host, else only these (empty: nothing).
    public func pollDue(hosts: [String], pushed: Set<String>, now: Date) -> Set<String>? {
        PollPolicy.due(hosts: hosts, pushed: pushed, sinceFull: now.timeIntervalSince(lastFullRead))
    }

    /// Records the fetches, swaps in the last good answer of each failed host (stale), and builds the snapshot.
    public mutating func snapshot(_ fr: HostRead, now: Int64) -> BoardSnapshot {
        if !fr.hosts.isEmpty { lastHosts = fr.hosts }
        for f in fr.fetches { tracker.record(f, endpoint: fr.endpoints[f.host]) }
        let merged = mergeStale(fr.data, tracker: tracker, cache: &staleCache, now: now)
        var snap = snapshotFromCli(merged, extra: fr.extra.map { [$0] } ?? [])
        // The strip says which host is away; the banner would only repeat it.
        snap.errors = []
        snap.health = tracker.ordered(snap.hosts)
        if let e = fr.envError, fr.hosts.count == 1 { snap.notices.append(L("Could not list paired servers: %@", e)) }
        return snap
    }

    /// The hosts the Runs read asks: the board's hosts (this computer alone before the first read), less the ones
    /// the health strip has offline (they would only time out; their last Runs stay).
    public func runsHosts(only: String? = nil) -> (ask: [CliHost], all: [CliHost]) {
        var hosts = lastHosts.isEmpty ? [CliHost(env: "local", label: LOCAL_HOST)] : lastHosts
        if let only { hosts = hosts.filter { $0.label == only || $0.env == only } }
        let away = Set(hosts.map(\.label).filter { tracker.health($0).state == .offline })
        return (hosts.filter { !away.contains($0.label) }, hosts)
    }
}

/// Each host's Runs: the fresh answer when it is good, else the host's last good one (kept while it is away). The
/// errors read "<host>: <error>". `lastGood` is updated.
public func mergeRunsAnswers(hosts: [CliHost], fresh: [RunsHostData], lastGood: inout [String: RunsHostData])
    -> (data: [RunsHostData], errors: [String]) {
    var data: [RunsHostData] = []
    for h in hosts {
        if let d = fresh.first(where: { $0.host.label == h.label }), d.error == nil { lastGood[h.label] = d; data.append(d) }
        else if let old = lastGood[h.label] { data.append(old) }
    }
    return (data, fresh.compactMap { d in d.error.map { "\(d.host.label): \($0)" } })
}
