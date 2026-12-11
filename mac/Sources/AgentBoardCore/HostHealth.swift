import Foundation

// Machine health: one state per host (this Mac and every paired Orca server), worked out from the board's own
// polling, plus the stale-data merge that keeps a host's last good answer on the board while it is away.
// Pure: no Orca, no UI, no clock of its own (every call takes `now`).

public enum HostState: String, Sendable, Equatable { case unknown, online, degraded, offline }

/// What went wrong, in the three kinds the strip tells apart.
public enum HostProblem: String, Sendable, Equatable { case connect, auth, other }

/// The thresholds. A fetch slower than `slowMs`, or one that lost its repository list, is degraded; a host is
/// offline after `offlineAfterFailures` failed fetches in a row, or at once on a connect error or a timeout; its
/// stale data goes after `staleCapMs`.
public struct HealthPolicy: Equatable, Sendable {
    public var slowMs = 8_000
    public var offlineAfterFailures = 2
    public var staleCapMs: Int64 = 30 * 60_000
    public init() {}
}

/// Which path read a host: OrcaLink (Orca's pairing protocol) or the Orca CLI.
public enum FetchVia: String, Sendable, Equatable { case link, cli }

/// What one poll learned about one host.
public struct HostFetch: Equatable, Sendable {
    public var host: String
    /// Ms since 1970 when the fetch ended.
    public var at: Int64
    public var durationMs: Int
    /// `worktree ps` failed: the host gave nothing.
    public var error: String?
    /// The host answered but a part failed (its repository list): degraded.
    public var partialError: String?
    /// The path that read it (nil: not said, as before 0.8.0).
    public var via: FetchVia?
    /// The host is paired over OrcaLink but its connection is down, so the CLI read it: degraded.
    public var linkDown = false
    /// Why the link is down, for the tooltip.
    public var linkReason: String?
    public init(host: String, at: Int64, durationMs: Int, error: String? = nil, partialError: String? = nil,
                via: FetchVia? = nil, linkDown: Bool = false, linkReason: String? = nil) {
        self.host = host; self.at = at; self.durationMs = durationMs; self.error = error; self.partialError = partialError
        self.via = via; self.linkDown = linkDown; self.linkReason = linkReason
    }
}

/// Sorts a CLI error text into a connect problem (timeouts, refused or unreachable connections), an auth one, or other.
public func classifyHostError(_ text: String) -> HostProblem {
    let t = text.lowercased()
    for k in ["unauthor", "forbidden", "authenticat", "auth ", "auth:", "token", "pairing", "denied", "401", "403"] where t.contains(k) { return .auth }
    for k in ["timed out", "timeout", "econnrefused", "enotfound", "ehostunreach", "enetunreach", "unreachable", "refused",
              "connect", "network", "websocket", "socket", "offline", "no route", "closed"] where t.contains(k) { return .connect }
    return .other
}

public struct HostHealth: Equatable, Sendable, Identifiable {
    public var host: String
    public var state: HostState = .unknown
    public var failures = 0
    /// The last fetch that gave data, and the first failure of the current run of failures.
    public var lastOkAt: Int64?
    public var firstFailureAt: Int64?
    public var lastError: String?
    public var problem: HostProblem?
    public var lastDurationMs = 0
    /// The last fetch gave nothing (its data on the board, if any, is stale).
    public var lastFetchFailed = false
    /// Why the host is degraded: slow, or partial.
    public var slow = false
    public var partial = false
    /// Paired over OrcaLink, connection down, read through the CLI.
    public var reconnecting = false
    public var linkReason: String?
    /// The path of the last fetch that gave data.
    public var via: FetchVia?
    /// A name for the endpoint, never an address ("WebSocket").
    public var endpoint: String?
    public var id: String { host }
    public init(host: String) { self.host = host }

    /// The strip's short text after the name: "offline · 4m", "slow · 12s", "error · auth", "partial", "" when online.
    public func statusText(now: Int64) -> String {
        switch state {
        case .unknown, .online: return ""
        case .offline:
            if problem == .auth { return L("error · auth") }
            return L("offline · %@", ageText(now - (firstFailureAt ?? now)))
        case .degraded:
            if lastFetchFailed { return problem == .auth ? L("error · auth") : L("error · failed") }
            if slow { return L("slow · %@", ageText(Int64(lastDurationMs))) }
            if reconnecting { return L("reconnecting") }
            return L("partial")
        }
    }

    /// The tooltip: what is known, in plain lines.
    public func tooltip(now: Int64) -> String {
        var lines: [String] = []
        switch state {
        case .unknown: lines.append(L("%@: not read yet", host))
        case .online: lines.append(L("%@: online", host))
        case .degraded: lines.append(L("%@: degraded", host))
        case .offline: lines.append(L("%@: offline", host))
        }
        lines.append(L("Last successful fetch: %@", lastOkAt.map(clockText) ?? L("never")))
        if let e = lastError, !e.isEmpty { lines.append(L("Last error: %@", e)) }
        if let via { lines.append(via == .link ? L("via OrcaLink") : L("via CLI")) }
        if reconnecting { lines.append(L("OrcaLink reconnecting (%@): read through the CLI", linkReason ?? L("connection lost"))) }
        if let endpoint { lines.append(L("Endpoint: %@", endpoint)) }
        if lastDurationMs > 0 { lines.append(L("Last fetch took %@", ageText(Int64(lastDurationMs)))) }
        return lines.joined(separator: "\n")
    }
}

/// "12s" under a minute, else "4m" (ms in).
public func ageText(_ ms: Int64) -> String {
    let s = max(0, ms) / 1000
    if s < 60 { return L("%ds", Int(s)) }
    return L("%dm", Int(s / 60))
}

/// "14:32", in the person's time zone.
public func clockText(_ ms: Int64) -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
}

/// The health of every host, updated one fetch at a time.
public struct HealthTracker: Equatable, Sendable {
    public var policy: HealthPolicy
    public private(set) var hosts: [String: HostHealth] = [:]
    public init(policy: HealthPolicy = HealthPolicy()) { self.policy = policy }

    public func health(_ host: String) -> HostHealth { hosts[host] ?? HostHealth(host: host) }

    public mutating func record(_ f: HostFetch, endpoint: String? = nil) {
        var h = health(f.host)
        h.lastDurationMs = f.durationMs
        if let endpoint { h.endpoint = endpoint }
        h.reconnecting = f.linkDown
        h.linkReason = f.linkDown ? f.linkReason : nil
        if let err = f.error {
            h.failures += 1
            h.lastFetchFailed = true
            h.lastError = err
            h.firstFailureAt = h.firstFailureAt ?? f.at
            let kind = classifyHostError(err)
            h.problem = kind
            h.slow = false; h.partial = false
            // A paired host whose OrcaLink is down and whose CLI read failed too is offline at once.
            h.state = (kind == .connect || f.linkDown || h.failures >= policy.offlineAfterFailures) ? .offline : .degraded
        } else {
            h.failures = 0
            h.lastFetchFailed = false
            h.firstFailureAt = nil
            h.lastOkAt = f.at
            h.slow = f.durationMs > policy.slowMs
            h.partial = f.partialError != nil
            h.lastError = f.partialError
            h.problem = f.partialError.map(classifyHostError)
            h.via = f.via
            h.state = (h.slow || h.partial || f.linkDown) ? .degraded : .online
        }
        hosts[f.host] = h
    }

    /// Health in the order of `names`, hosts never read as unknown.
    public func ordered(_ names: [String]) -> [HostHealth] { names.map(health) }
}

// MARK: Stale data

/// Every host's last good answer, in memory only.
public struct StaleCache {
    var good: [String: CliHostData] = [:]
    public init() {}
    public func has(_ host: String) -> Bool { good[host] != nil }
    public mutating func drop(_ host: String) { good[host] = nil }
}

/// Replaces each failed host's answer with its last good one, marked stale since the first failure, until the cap;
/// after the cap the cached data is dropped and the host shows only as offline. Good answers refresh the cache.
public func mergeStale(_ fresh: [CliHostData], tracker: HealthTracker, cache: inout StaleCache, now: Int64) -> [CliHostData] {
    fresh.map { d in
        let key = d.host.label
        if d.error == nil, d.ps != nil {
            cache.good[key] = d
            return d
        }
        guard var old = cache.good[key] else { return d }
        let since = tracker.health(key).firstFailureAt ?? now
        if now - since >= tracker.policy.staleCapMs { cache.good[key] = nil; return d }
        // Keep the paired server's id and endpoint from this read; the data is the old one.
        old.host = d.host
        old.staleSince = since
        return old
    }
}

/// Hosts with stale workspaces on the board, in host order.
public func staleHosts(_ snap: BoardSnapshot) -> [String] {
    snap.hosts.filter { h in snap.workspaces.contains { $0.host == h && $0.staleSince != nil } }
}

/// The name of a paired server's preferred endpoint ("WebSocket"), never its address.
public func endpointNameOf(environment e: JSON) -> String? {
    let eps = e["endpoints"].array
    let pref = e["preferredEndpointId"].string
    let ep = eps.first { $0["id"].string == pref } ?? eps.first
    return ep.flatMap { $0["label"].optString ?? $0["kind"].optString }
}

/// "Winboat offline since 14:32, last seen data" (a stale card's or workspace's tooltip).
public func staleTooltip(host: String, since: Int64) -> String {
    L("%@ offline since %@, last seen data", host, clockText(since))
}

/// The note under a count that leaves stale agents out, or nil when nothing is stale.
public func staleCountNote(_ snap: BoardSnapshot) -> String? {
    let hosts = staleHosts(snap)
    return hosts.isEmpty ? nil : L("Not counted: %@ is offline and its agents are stale.", hosts.joined(separator: ", "))
}
