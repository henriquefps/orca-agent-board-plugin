import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct HostHealthTests {
    func ok(_ host: String = "Winboat", at: Int64 = NOW, ms: Int = 400, partial: String? = nil) -> HostFetch {
        HostFetch(host: host, at: at, durationMs: ms, partialError: partial)
    }
    func fail(_ why: String = "no output", host: String = "Winboat", at: Int64 = NOW) -> HostFetch {
        HostFetch(host: host, at: at, durationMs: 900, error: why)
    }

    @Test func unreadHostIsUnknown() {
        #expect(HealthTracker().health("Winboat").state == .unknown)
    }

    @Test func goodFetchIsOnline() {
        var t = HealthTracker()
        t.record(ok())
        let h = t.health("Winboat")
        #expect(h.state == .online && h.failures == 0 && h.lastOkAt == NOW && h.statusText(now: NOW) == "")
    }

    @Test func twoFailuresInARowMakeItOffline() {
        var t = HealthTracker()
        t.record(ok(at: NOW))
        t.record(fail("no output", at: NOW + MIN))
        #expect(t.health("Winboat").state == .degraded && t.health("Winboat").failures == 1)
        t.record(fail("no output", at: NOW + 2 * MIN))
        let h = t.health("Winboat")
        #expect(h.state == .offline && h.failures == 2)
        // The age counts from the first failure, not the last.
        #expect(h.firstFailureAt == NOW + MIN && h.statusText(now: NOW + 5 * MIN) == "offline · 4m")
    }

    @Test func connectErrorOrTimeoutIsOfflineAtOnce() {
        for why in ["timed out", "connect ECONNREFUSED 100.1.2.3:6768", "WebSocket closed"] {
            var t = HealthTracker()
            t.record(fail(why))
            #expect(t.health("Winboat").state == .offline, "\(why)")
        }
    }

    @Test func authErrorSaysSoAndOneOfThemIsNotOffline() {
        var t = HealthTracker()
        t.record(fail("401 unauthorized"))
        #expect(t.health("Winboat").state == .degraded && t.health("Winboat").statusText(now: NOW) == "error · auth")
        t.record(fail("401 unauthorized"))
        #expect(t.health("Winboat").state == .offline && t.health("Winboat").statusText(now: NOW) == "error · auth")
    }

    @Test func recoveryClearsEverything() {
        var t = HealthTracker()
        t.record(fail("timed out"))
        t.record(fail("timed out", at: NOW + MIN))
        #expect(t.health("Winboat").state == .offline)
        t.record(ok(at: NOW + 3 * MIN))
        let h = t.health("Winboat")
        #expect(h.state == .online && h.failures == 0 && h.firstFailureAt == nil && h.lastOkAt == NOW + 3 * MIN)
    }

    @Test func slowFetchIsDegradedOnlyOverTheThreshold() {
        var t = HealthTracker()
        #expect(t.policy.slowMs == 8_000)
        t.record(ok(ms: 8_000))
        #expect(t.health("Winboat").state == .online)
        t.record(ok(ms: 12_400))
        let h = t.health("Winboat")
        #expect(h.state == .degraded && h.statusText(now: NOW) == "slow · 12s")
        t.record(ok(ms: 500))
        #expect(t.health("Winboat").state == .online)
    }

    @Test func partialFailureIsDegraded() {
        var t = HealthTracker()
        t.record(ok(partial: "repo list: timed out"))
        #expect(t.health("Winboat").state == .degraded && t.health("Winboat").statusText(now: NOW) == "partial")
    }

    @Test func hostsAreIndependentAndTooltipHasNoAddress() {
        var t = HealthTracker()
        t.record(fail("timed out", host: "CachyOS"))
        t.record(ok("Winboat"), endpoint: "WebSocket")
        #expect(t.health("CachyOS").state == .offline && t.health("Winboat").state == .online)
        let tip = t.health("Winboat").tooltip(now: NOW)
        #expect(tip.contains("Endpoint: WebSocket") && tip.contains("Last successful fetch:") && !tip.contains("ws://"))
        #expect(t.ordered(["Winboat", "Local"]).map(\.state) == [.online, .unknown])
    }

    @Test func endpointNameIsTheLabelNotTheAddress() {
        let e = json(#"{"name":"W","endpoints":[{"id":"a","label":"Other","endpoint":"ws://1.2.3.4:1"},{"id":"b","label":"WebSocket","endpoint":"ws://100.1.1.1:6768"}],"preferredEndpointId":"b"}"#)
        #expect(endpointNameOf(environment: e) == "WebSocket")
    }

    // MARK: Stale data

    func data(_ label: String, env: String, fresh: Bool = true, agentState: String = "waiting") -> CliHostData {
        let host = CliHost(env: env, label: label)
        if !fresh { return CliHostData(host: host, error: "timed out") }
        let ps = json("""
        {"worktrees":[{"worktreeId":"w-\(label)","repo":"r","displayName":"\(label)-ws","agents":[\(chat("a-\(label)", state: agentState, title: "T", updated: NOW))]}]}
        """)
        return CliHostData(host: host, ps: ps)
    }

    @Test func offlineHostKeepsItsLastDataMarkedStale() {
        var t = HealthTracker(), cache = StaleCache()
        t.record(ok("Local")); t.record(ok("Winboat"))
        _ = mergeStale([data("Local", env: "local"), data("Winboat", env: "Winboat")], tracker: t, cache: &cache, now: NOW)
        t.record(ok("Local", at: NOW + MIN)); t.record(fail("timed out", at: NOW + MIN))
        let merged = mergeStale([data("Local", env: "local"), data("Winboat", env: "Winboat", fresh: false)],
                                tracker: t, cache: &cache, now: NOW + MIN)
        let snap = snapshotFromCli(merged)
        let w = snap.workspaces.first { $0.host == "Winboat" }
        #expect(w?.staleSince == NOW + MIN)
        #expect(snap.workspaces.first { $0.host == "Local" }?.staleSince == nil)
        #expect(snap.errors.isEmpty)
        #expect(staleHosts(snap) == ["Winboat"])
        #expect(staleTooltip(host: "Winboat", since: NOW + MIN).hasPrefix("Winboat offline since "))
    }

    @Test func staleAgentsAreNotCounted() {
        var t = HealthTracker(), cache = StaleCache()
        t.record(ok("Local")); t.record(ok("Winboat"))
        let live = [data("Local", env: "local"), data("Winboat", env: "Winboat")]
        #expect(needsMeCount(snapshotFromCli(mergeStale(live, tracker: t, cache: &cache, now: NOW))) == 2)
        t.record(fail("timed out", at: NOW + MIN))
        let snap = snapshotFromCli(mergeStale([live[0], data("Winboat", env: "Winboat", fresh: false)], tracker: t, cache: &cache, now: NOW + MIN))
        #expect(snap.workspaces.count == 2)
        #expect(needsMeCount(snap) == 1)
        let c = filterCounts(snap, family(snap.workspaces), BoardQuery())
        #expect(c.needsMe == 1 && c.running == 0 && c.unread == 0)
        #expect(staleCountNote(snap)?.contains("Winboat") == true)
        #expect(staleCountNote(snapshotFromCli(live)) == nil)
    }

    @Test func staleDataGoesAfterTheCap() {
        var t = HealthTracker(), cache = StaleCache()
        t.record(ok("Winboat"))
        _ = mergeStale([data("Winboat", env: "Winboat")], tracker: t, cache: &cache, now: NOW)
        t.record(fail("timed out", at: NOW))
        let cap = t.policy.staleCapMs
        #expect(cap == 30 * MIN)
        let before = mergeStale([data("Winboat", env: "Winboat", fresh: false)], tracker: t, cache: &cache, now: NOW + cap - 1)
        #expect(before[0].staleSince != nil && before[0].ps != nil)
        let after = mergeStale([data("Winboat", env: "Winboat", fresh: false)], tracker: t, cache: &cache, now: NOW + cap)
        #expect(after[0].staleSince == nil && after[0].ps == nil && after[0].error != nil)
        #expect(!cache.has("Winboat"))
        // Offline only, no workspaces.
        #expect(snapshotFromCli(after).workspaces.isEmpty)
    }

    @Test func recoveryReplacesStaleDataWithLiveData() {
        var t = HealthTracker(), cache = StaleCache()
        t.record(ok("Winboat"))
        _ = mergeStale([data("Winboat", env: "Winboat")], tracker: t, cache: &cache, now: NOW)
        t.record(fail("timed out", at: NOW + MIN))
        #expect(mergeStale([data("Winboat", env: "Winboat", fresh: false)], tracker: t, cache: &cache, now: NOW + MIN)[0].staleSince != nil)
        t.record(ok(at: NOW + 2 * MIN))
        let back = mergeStale([data("Winboat", env: "Winboat", agentState: "working")], tracker: t, cache: &cache, now: NOW + 2 * MIN)
        let snap = snapshotFromCli(back)
        #expect(snap.workspaces[0].staleSince == nil && snap.workspaces[0].agents[0].state == .working)
    }

    @Test func hostNeverSeenHasNothingStale() {
        var t = HealthTracker(), cache = StaleCache()
        t.record(fail("timed out", at: NOW))
        let m = mergeStale([data("Winboat", env: "Winboat", fresh: false)], tracker: t, cache: &cache, now: NOW)
        #expect(m[0].staleSince == nil && m[0].error != nil)
    }

    @Test func staleChildDoesNotMakeItsParentNeedYou() {
        var parent = BoardWorkspace(id: "L|p", host: "Local", worktreeId: "p",
                                    agents: [BoardAgent(id: "p1", state: .done)])
        var kid = BoardWorkspace(id: "W|k", host: "Winboat", worktreeId: "k", agents: [BoardAgent(id: "k1", state: .waiting)])
        kid.parentId = parent.id
        parent.parentMissing = false
        var snap = BoardSnapshot(); snap.workspaces = [parent, kid]
        // The child is hidden in the List; its waiting chat makes the parent's latest chat need you.
        #expect(needsMeCount(snap) == 1)
        snap.workspaces[1].staleSince = NOW
        #expect(needsMeCount(snap) == 0)
    }

    @Test func demoOutageUsesTheSameParts() {
        let d = demoHostData(now: NOW, third: true)
        #expect(d.map(\.host.label) == ["Local", "Build server", "Home server"])
    }

    @Test func linkPathAndReconnecting() {
        var t = HealthTracker()
        t.record(HostFetch(host: "CachyOS", at: NOW, durationMs: 30, via: .link))
        #expect(t.health("CachyOS").state == .online && t.health("CachyOS").tooltip(now: NOW).contains("via OrcaLink"))
        t.record(HostFetch(host: "CachyOS", at: NOW + 1, durationMs: 600, via: .cli, linkDown: true, linkReason: "socket closed"))
        let h = t.health("CachyOS")
        #expect(h.state == .degraded && h.reconnecting && h.statusText(now: NOW) == "reconnecting")
        #expect(h.tooltip(now: NOW).contains("via CLI") && h.tooltip(now: NOW).contains("socket closed"))
        t.record(HostFetch(host: "CachyOS", at: NOW + 2, durationMs: 25, via: .link))
        #expect(t.health("CachyOS").state == .online && !t.health("CachyOS").reconnecting)
    }

    @Test func linkDownAndCliFailedIsOfflineAtOnce() {
        var t = HealthTracker()
        t.record(HostFetch(host: "Winboat", at: NOW, durationMs: 900, error: "Orca CLI error", via: .cli, linkDown: true))
        #expect(t.health("Winboat").state == .offline)
        var u = HealthTracker()
        u.record(HostFetch(host: "Winboat", at: NOW, durationMs: 900, error: "Orca CLI error", via: .cli))
        #expect(u.health("Winboat").state == .degraded)
    }
}
