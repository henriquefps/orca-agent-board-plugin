import Foundation
import Testing
@testable import AgentBoardCore

/// The read cycle and refresh cadence (moved from the Mac app's BoardStore in 0.10.5).
@Suite struct ReadCycleTests {
    static let envs = #"{"environments":[{"id":"e1","name":"CachyOS","runtimeId":"r1","endpoints":[{"id":"p","kind":"websocket","label":"WebSocket","endpoint":"ws://10.0.0.2:6768"}],"preferredEndpointId":"p"}]}"#
    static let ps = #"{"worktrees":[{"worktreeId":"w1","repoId":"rp","repo":"shop","displayName":"w1","path":"/w/w1","branch":"refs/heads/main","agents":[{"paneKey":"structured-agent-session-s1:l","orcaSessionId":"s1","agentType":"claude","state":"working","conversationName":"t","updatedAt":5}]}]}"#

    static func cli() -> CliRunner {
        CliRunner(fake: { args in
            if args.first == "environment" { return .result(json(envs)) }
            if args.first == "repo" { return .result(json(#"{"repos":[{"id":"rp","path":"/w","displayName":"shop"}]}"#)) }
            if args.first == "worktree" { return .result(json(ps)) }
            return .failure("unexpected \(args)")
        })
    }

    final class FakeLinks: BoardLinkReads, @unchecked Sendable {
        var synced: [JSON] = []
        var anyConnected: Bool { false }
        func sync(environments: JSON) { synced.append(environments) }
        func read(label: String) async -> (data: CliHostData?, linkDown: Bool, error: String?) { (nil, label == "CachyOS", nil) }
        func downReason(label: String) -> String? { label == "CachyOS" ? "socket closed" : nil }
        func floating() async -> (ok: Bool, ws: BoardWorkspace?) { (false, nil) }
    }

    @Test func fetchNamesThisComputerAndPassesLinkDown() async {
        let links = FakeLinks()
        let fr = await BoardRead.fetch(Self.cli(), floating: false, cache: ReadCache(), fallback: [], offline: [], links: links, localName: "this computer")
        #expect(fr.endpoints[LOCAL_HOST] == "this computer" && fr.endpoints["CachyOS"] == "WebSocket")
        #expect(links.synced.count == 1)
        let f = fr.fetches.first { $0.host == "CachyOS" }
        #expect(f?.via == .cli && f?.linkDown == true && f?.linkReason == "socket closed")
        #expect(fr.fetches.first { $0.host == LOCAL_HOST }?.linkDown == false)
    }

    @Test func offlineSwitchFailsTheHost() async {
        let fr = await BoardRead.fetch(Self.cli(), floating: false, cache: ReadCache(), fallback: [], offline: ["CachyOS"], localName: "x")
        #expect(fr.data.first { $0.host.label == "CachyOS" }?.error?.contains("simulated") == true)
    }

    @Test func snapshotRecordsHealthAndKeepsAwayHostsStale() {
        var st = BoardReadState()
        let now = NOW
        let fresh = demoHostData(now: now, third: true)
        let hosts = fresh.map(\.host)
        let good = HostRead(hosts: hosts, data: fresh, fetches: hosts.map { HostFetch(host: $0.label, at: now, durationMs: 300) })
        let s1 = st.snapshot(good, now: now)
        #expect(st.lastHosts == hosts)
        #expect(s1.health.count == hosts.count && s1.errors.isEmpty)
        let away = hosts[1]
        var data = fresh
        data[1] = CliHostData(host: away, repos: data[1].repos, error: "connect ECONNREFUSED")
        let bad = HostRead(hosts: hosts, data: data, fetches: [HostFetch(host: away.label, at: now + MIN, durationMs: 30_000, error: "connect ECONNREFUSED")])
        let s2 = st.snapshot(bad, now: now + MIN)
        let awayWs = s2.workspaces.filter { $0.host == away.label }
        #expect(!awayWs.isEmpty && awayWs.allSatisfy { $0.staleSince != nil })
        #expect(s2.errors.isEmpty, "the health strip says it; no banner")
    }

    @Test func aFailedHostListAddsANotice() {
        var st = BoardReadState()
        let fr = HostRead(hosts: [CliHost(env: "local", label: LOCAL_HOST)], data: [], envError: "boom")
        #expect(st.snapshot(fr, now: NOW).notices == ["Could not list paired servers: boom"])
    }

    @Test func pollCadenceFollowsTheLastFullRead() {
        var st = BoardReadState()
        let t0 = Date(timeIntervalSince1970: 1_000)
        st.began(only: nil, loaded: true, at: t0)
        #expect(st.pollDue(hosts: ["Local", "CachyOS"], pushed: ["CachyOS"], now: t0.addingTimeInterval(15)) == ["Local"])
        // A partial read does not restart the safety poll; the first read does.
        st.began(only: ["CachyOS"], loaded: true, at: t0.addingTimeInterval(30))
        #expect(st.pollDue(hosts: ["Local", "CachyOS"], pushed: ["CachyOS"], now: t0.addingTimeInterval(60)) == nil)
        st.began(only: ["CachyOS"], loaded: false, at: t0.addingTimeInterval(70))
        #expect(st.lastFullRead == t0.addingTimeInterval(70))
    }

    @Test func runsAskOnlineHostsAndKeepTheLastGoodAnswer() {
        var st = BoardReadState()
        #expect(st.runsHosts().ask.map(\.label) == [LOCAL_HOST], "this computer before the first read")
        let a = CliHost(env: "local", label: LOCAL_HOST), b = CliHost(env: "e1", label: "B")
        st.lastHosts = [a, b]
        st.tracker.record(HostFetch(host: "B", at: NOW - 4 * MIN, durationMs: 30_000, error: "connect ECONNREFUSED"))
        st.tracker.record(HostFetch(host: "B", at: NOW, durationMs: 30_000, error: "connect ECONNREFUSED"))
        #expect(st.tracker.health("B").state == .offline)
        let h = st.runsHosts()
        #expect(h.ask == [a] && h.all == [a, b])
        #expect(st.runsHosts(only: "e1").all == [b])

        var last: [String: RunsHostData] = [:]
        var m = mergeRunsAnswers(hosts: [a, b], fresh: [RunsHostData(host: a), RunsHostData(host: b)], lastGood: &last)
        #expect(m.data.count == 2 && m.errors.isEmpty && last.count == 2)
        m = mergeRunsAnswers(hosts: [a, b], fresh: [RunsHostData(host: a, error: "timeout")], lastGood: &last)
        #expect(m.data.map(\.host.label) == [LOCAL_HOST, "B"], "both kept from the last good answers")
        #expect(m.errors == ["Local: timeout"])
    }

    @Test func refreshQueueRunsOneAtATime() {
        var q = RefreshQueue()
        var started = q.begin(only: nil)
        #expect(started)
        let queuedA = q.begin(only: ["A"]), queuedB = q.begin(only: ["B"])
        #expect(!queuedA && !queuedB)
        var next = q.end()
        #expect(next == .only(["A", "B"]))
        started = q.begin(only: ["A"])
        let partial = q.begin(only: ["B"]), full = q.begin(only: nil)
        #expect(started && !partial && !full)
        next = q.end()
        #expect(next == .all, "a full refresh wins over partial ones")
        started = q.begin(only: nil)
        next = q.end()
        #expect(started && next == .none && !q.running)
    }
}
