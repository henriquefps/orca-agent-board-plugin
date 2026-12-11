import Foundation
import Testing
@testable import AgentBoard
import AgentBoardCore
import AgentBoardLink

/// The board's read cycle with OrcaLink first and the CLI as fallback, per host: a fake CLI and a fake connection
/// layer, the real `BoardStore.fetch` and health tracker.
@Suite struct FetchFallbackTests {
    static let envs = #"{"environments":[{"id":"e1","name":"CachyOS","runtimeId":"r1","endpoints":[{"id":"p","kind":"websocket","label":"WebSocket","endpoint":"ws://10.0.0.2:6768"}],"preferredEndpointId":"p"},{"id":"e2","name":"Winboat","runtimeId":"r2","endpoints":[]}]}"#

    static func ps(_ id: String, title: String) -> String {
        #"{"worktrees":[{"worktreeId":"\#(id)","repoId":"rp","repo":"shop","displayName":"\#(id)","path":"/w/\#(id)","branch":"refs/heads/main","agents":[{"paneKey":"structured-agent-session-s\#(id):l","orcaSessionId":"s\#(id)","agentType":"claude","state":"working","conversationName":"\#(title)","updatedAt":5}]}]}"#
    }

    /// Answers like the Orca CLI; `failing` hosts answer with a connect error. Records every call.
    final class FakeCli: @unchecked Sendable {
        let lock = NSLock()
        var calls: [[String]] = []
        var failing: Set<String>
        init(failing: Set<String> = []) { self.failing = failing }
        var runner: CliRunner {
            CliRunner(fake: { [self] args in
                lock.withLock { calls.append(args) }
                let env = args.firstIndex(of: "--environment").map { args[$0 + 1] } ?? "local"
                if args.first == "environment" { return .result(JSON.parse(Data(FetchFallbackTests.envs.utf8))!) }
                if lock.withLock({ failing.contains(env) }) { return .failure("connect ECONNREFUSED 10.0.0.3:6768") }
                if args.first == "repo" { return .result(JSON.parse(Data(#"{"repos":[{"id":"rp","path":"/w","displayName":"shop"}]}"#.utf8))!) }
                if args.first == "worktree" { return .result(JSON.parse(Data(FetchFallbackTests.ps("wt-\(env)", title: "cli").utf8))!) }
                return .failure("unexpected \(args)")
            })
        }
        func count(_ verb: String, env: String? = nil) -> Int {
            lock.withLock { calls.filter { $0.first == verb && (env == nil || $0.contains(env!)) }.count }
        }
    }

    /// Stands in for OrcaLink: each host's source, and what a link read gives.
    final class FakeLinks: LinkReading, @unchecked Sendable {
        var sources: [String: ReadSource]
        var failRead: Set<String> = []
        var synced: [[LinkTarget]] = []
        var floatingAnswer: (ok: Bool, ws: BoardWorkspace?) = (false, nil)
        init(_ sources: [String: ReadSource]) { self.sources = sources }
        var anyConnected: Bool { sources.values.contains(.link) }
        func sync(_ targets: [LinkTarget]) { synced.append(targets) }
        func read(label: String) async -> (data: CliHostData?, source: ReadSource, error: String?) {
            let s = sources[label] ?? .cli(.notPaired)
            guard s == .link else { return (nil, s, nil) }
            if failRead.contains(label) { return (nil, .cli(.readFailed), "runtime_timeout: Timed out waiting for worktree.ps.") }
            let h = CliHost(env: label, label: label)
            return (CliHostData(host: h, ps: JSON.parse(Data(FetchFallbackTests.ps("wt-\(label)", title: "link").utf8)),
                                repos: [RepoRow(host: label, id: "rp", path: "/w", displayName: "shop", canonicalKey: nil)]), .link, nil)
        }
        func downReason(label: String) -> String? { sources[label] == .cli(.reconnecting) ? "socket closed" : nil }
        func floating() async -> (ok: Bool, ws: BoardWorkspace?) { floatingAnswer }
    }

    static func health(_ fr: BoardStore.HostRead) -> HealthTracker {
        var t = HealthTracker()
        for f in fr.fetches { t.record(f, endpoint: fr.endpoints[f.host]) }
        return t
    }

    @Test func eachHostTakesItsOwnPath() async {
        let cli = FakeCli()
        let links = FakeLinks(["CachyOS": .link, LOCAL_HOST: .cli(.notPaired), "Winboat": .cli(.reconnecting)])
        let fr = await BoardStore.fetch(cli.runner, floating: false, cache: ReadCache(), fallback: [], offline: [], links: links)
        #expect(fr.hosts.map(\.label) == [LOCAL_HOST, "CachyOS", "Winboat"])
        #expect(fr.linkHosts == ["CachyOS"])
        #expect(fr.fetches.map(\.via) == [.cli, .link, .cli])
        #expect(fr.fetches.map(\.linkDown) == [false, false, true])
        #expect(cli.count("worktree", env: "CachyOS") == 0 && cli.count("worktree", env: "Winboat") == 1 && cli.count("worktree", env: "local") == 1)
        // The same model code builds the cards: CachyOS's came over OrcaLink.
        let snap = snapshotFromCli(fr.data)
        #expect(snap.workspaces.first { $0.host == "CachyOS" }?.agents.first?.title == "link")
        #expect(snap.workspaces.first { $0.host == "Winboat" }?.agents.first?.title == "cli")
        // Links follow the environment list.
        #expect(links.synced.last?.map(\.key) == ["local", "e1", "e2"])
        #expect(links.synced.last?[1].address == "10.0.0.2" && links.synced.last?[1].runtimeId == "r1")

        let t = Self.health(fr)
        #expect(t.health("CachyOS").state == .online && t.health("CachyOS").tooltip(now: 0).contains("via OrcaLink"))
        #expect(t.health(LOCAL_HOST).state == .online && t.health(LOCAL_HOST).tooltip(now: 0).contains("via CLI"))
        // Paired, link down, CLI fine: degraded ("reconnecting").
        #expect(t.health("Winboat").state == .degraded && t.health("Winboat").statusText(now: 0) == "reconnecting")
        #expect(t.health("Winboat").tooltip(now: 0).contains("socket closed"))
    }

    @Test func linkDownAndCliFailingIsOffline() async {
        let cli = FakeCli(failing: ["Winboat"])
        let links = FakeLinks(["Winboat": .cli(.reconnecting)])
        let fr = await BoardStore.fetch(cli.runner, floating: false, cache: ReadCache(), fallback: [], offline: [], links: links)
        let t = Self.health(fr)
        #expect(t.health("Winboat").state == .offline)
        // An unpaired host whose CLI read fails once is degraded first, as before 0.8.0 (unless a connect error).
        #expect(t.health(LOCAL_HOST).state == .online)
    }

    @Test func aFailedLinkReadFallsBackInTheSameCycle() async {
        let cli = FakeCli()
        let links = FakeLinks(["CachyOS": .link])
        links.failRead = ["CachyOS"]
        let fr = await BoardStore.fetch(cli.runner, floating: false, cache: ReadCache(), fallback: [], offline: [], links: links)
        let d = fr.data.first { $0.host.label == "CachyOS" }
        #expect(d?.error == nil && d?.ps != nil)
        #expect(cli.count("worktree", env: "CachyOS") == 1)
        let f = fr.fetches.first { $0.host == "CachyOS" }
        #expect(f?.via == .cli && f?.linkDown == true && f?.linkReason?.contains("worktree.ps") == true)
        #expect(Self.health(fr).health("CachyOS").state == .degraded)
    }

    @Test func aPushRefreshReadsOnlyThatHost() async {
        let cli = FakeCli()
        let links = FakeLinks(["CachyOS": .link])
        let cache = ReadCache()
        _ = await BoardStore.fetch(cli.runner, floating: false, cache: cache, fallback: [], offline: [], links: links)
        let before = cli.calls.count
        let fr = await BoardStore.fetch(cli.runner, floating: false, cache: cache, fallback: [], offline: [], links: links, only: ["CachyOS"])
        // No CLI process at all: the host list is reused and the other hosts keep their last answer.
        #expect(cli.calls.count == before)
        #expect(fr.fetches.map(\.host) == ["CachyOS"])
        #expect(fr.data.count == 3 && fr.data.allSatisfy { $0.ps != nil })
    }

    @Test func withoutOrcaLinkEveryCycleIsTheCliAsBefore() async {
        let cli = FakeCli()
        let cache = ReadCache()
        _ = await BoardStore.fetch(cli.runner, floating: false, cache: cache, fallback: [], offline: [], links: nil)
        _ = await BoardStore.fetch(cli.runner, floating: false, cache: cache, fallback: [], offline: [], links: nil)
        #expect(cli.count("environment") == 2 && cli.count("worktree") == 6 && cli.count("repo") == 3)
        let links = FakeLinks([:])
        let fr = await BoardStore.fetch(cli.runner, floating: false, cache: cache, fallback: [], offline: [], links: links)
        #expect(cli.count("environment") == 3 && fr.linkHosts.isEmpty && fr.fetches.allSatisfy { $0.via == .cli && !$0.linkDown })
    }

    @Test func floatingChatsComeOverThisMacsLink() async {
        let cli = FakeCli()
        let links = FakeLinks([LOCAL_HOST: .link])
        let ws = floatingWorkspace([JSON.parse(Data(#"{"orcaSessionId":"f1","places":[{"paneKey":"structured-agent-session-f1:l","title":"Scratch","state":"waiting","updatedAt":7}]}"#.utf8))!])
        links.floatingAnswer = (true, ws)
        let fr = await BoardStore.fetch(cli.runner, floating: true, cache: ReadCache(), fallback: [], offline: [], links: links)
        #expect(fr.extra?.agents.first?.title == "Scratch")
        #expect(cli.count("agent") == 0)
    }
}
