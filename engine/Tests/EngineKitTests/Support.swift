import AgentBoardCore
import AgentBoardLink
import Foundation
@testable import EngineKit

/// A fixed clock: 2026-12-13 12:00 UTC.
let NOW: Int64 = 1_797_163_200_000

/// Shared test setup: English strings, UTC (the health tooltips print clock times).
let testSetup: Void = {
    Localization.lookup = { $0 }
    NSTimeZone.default = TimeZone(identifier: "UTC")!
    setenv("TZ", "UTC", 1)
}()

/// This run's folder in the temporary one, removed when the tests end.
private let runDir: String = {
    atexit { try? FileManager.default.removeItem(atPath: runDir) }
    return NSTemporaryDirectory() + "engine-tests-" + UUID().uuidString
}()

func tempDir() -> String {
    let d = "\(runDir)/\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    return d
}

func testPaths(_ dir: String) -> EnginePaths {
    EnginePaths(config: "\(dir)/config/agent-board", cache: "\(dir)/cache/agent-board", logs: "\(dir)/state/agent-board")
}

/// The demo board (Core's invented data: two hosts, bots, a fork, children), with a fixed set of inputs.
func demoInputs(view: ViewName, dir: String = tempDir()) -> BoardInputs {
    _ = testSetup
    var i = BoardInputs()
    i.snapshot = demoSnapshot(now: NOW)
    i.snapshot.health = [HostHealth(host: LOCAL_HOST), HostHealth(host: "Build server")]
    var t = HealthTracker()
    t.record(HostFetch(host: LOCAL_HOST, at: NOW, durationMs: 120, via: .link))
    t.record(HostFetch(host: "Build server", at: NOW, durationMs: 9_000, via: .cli))
    i.snapshot.health = t.ordered(i.snapshot.hosts)
    i.view = view
    i.now = NOW
    i.loaded = true
    i.prs = demoPrStatuses()
    i.runs = mergeRuns(demoRuns(now: NOW))
    i.runsLoaded = true
    i.runsAt = NOW
    i.prefs.profiles = demoProfiles()
    i.userName = "dev"
    var local = LinkStatus(key: "local", label: LOCAL_HOST, address: "127.0.0.1", phase: .connected)
    local.rename = true
    i.links = [local, LinkStatus(key: "env-1", label: "Build server", address: "build.local", phase: .unpaired)]
    i.hiddenEnvironments = ["Mac"]
    i.cliResolved = "/usr/local/bin/orca"
    let cache = AvatarCache(dir: "/cache/agent-board/avatars")
    i.avatarFile = { key, _ in cache.path(key) }
    return i
}

/// Answers the CLI calls a read makes from small canned answers: one local workspace with a waiting chat, a working
/// chat in a child, and a terminal agent.
func fakeCli(ps: String = fakePs) -> CliRunner {
    CliRunner(fake: { args in
        switch Array(args.prefix(2)) {
        case ["environment", "list"]: return .result(JSON.parse(Data(#"{"environments":[]}"#.utf8))!)
        case ["repo", "list"]: return .result(JSON.parse(Data(#"{"repos":[{"id":"r1","path":"/src/shop","displayName":"shop","gitRemoteIdentity":{"canonicalKey":"github.com/acme/shop"}}]}"#.utf8))!)
        case ["worktree", "ps"]: return .result(JSON.parse(Data(ps.utf8))!)
        case ["worktree", "set"]: return .result(JSON.parse(Data("{}".utf8))!)
        default: return .failure("unexpected \(args)")
        }
    })
}

let fakePs = """
{"worktrees":[
 {"worktreeId":"r1::/src/shop","repoId":"r1","repo":"shop","identity":{"key":"wt2:local:main"},"address":{"environment":"local","worktree":"identity:wt2:local:main"},
  "path":"/src/shop","branch":"refs/heads/main","displayName":"main","isMainWorktree":true,"unread":true,"lastActivityAt":\(NOW - 60_000),
  "agents":[{"paneKey":"structured-agent-session-s1:leaf-s1","address":"orca_session_id:s1","orcaSessionId":"s1","agentType":"claude","state":"waiting",
             "conversationName":"Pick a provider","lastAssistantMessage":"Which one?","updatedAt":\(NOW - 60_000),"children":[],"interrupted":false,"activity":{"unread":false}}]},
 {"worktreeId":"r1::/src/wt/cart","repoId":"r1","repo":"shop","identity":{"key":"wt2:local:cart"},"address":{"environment":"local","worktree":"identity:wt2:local:cart"},
  "path":"/src/wt/cart","branch":"refs/heads/cart","displayName":"cart","lastActivityAt":\(NOW - 120_000),"parent":{"selector":"identity:wt2:local:main"},
  "agents":[{"paneKey":"tab-1:leaf-1","address":"term_abc","agentType":"codex","state":"working","updatedAt":\(NOW - 120_000),"children":[]}]}]}
"""

/// Records the opening calls and answers them as told.
final class FakeOpener: OrcaOpening, @unchecked Sendable {
    let lock = NSLock()
    var calls: [String] = []
    var tab: TabSelectOutcome = .selected
    var reveal: RevealOutcome = .navigated
    var activate = true
    func reveal(_ target: RevealTarget) async -> RevealOutcome { lock.withLock { calls.append("reveal \(target.worktreeId)") }; return reveal }
    func selectTab(_ request: ChatTabRequest, in w: BoardWorkspace) async -> TabSelectOutcome {
        lock.withLock { calls.append("tab \(request.tabId)") }; return tab
    }
    func activateWorktree(env: String, selector: String) async -> Bool { lock.withLock { calls.append("activate \(selector)") }; return activate }
    var readError: String?
    func readChats(_ request: ChatReadRequest, in w: BoardWorkspace) async -> String? {
        lock.withLock { calls.append("read \(request.paneKeys.joined(separator: ","))") }; return readError
    }
}

/// Collects what the engine sends.
final class Sink: @unchecked Sendable {
    let lock = NSLock()
    var lines: [String] = []
    func send(_ l: String) { lock.withLock { lines.append(l) } }
    var messages: [WireValue] { lock.withLock { lines.compactMap { WireValue.parse(Data($0.utf8)) } } }
    func of(_ type: String) -> [WireValue] { messages.filter { $0["type"]?.string == type } }
    func reply(_ id: String) -> WireValue? { of("reply").first { $0["id"]?.string == id } }
}

@MainActor
func makeEngine(prefs: [String: PrefValue] = [PrefKey.floatingChats: .bool(false)], opener: FakeOpener = FakeOpener(),
                ps: String = fakePs) -> (Engine, Sink, MemoryPrefsStorage) {
    _ = testSetup
    let sink = Sink()
    let storage = MemoryPrefsStorage(prefs)
    var o = Engine.Options()
    o.paths = testPaths(tempDir())
    o.cli = fakeCli(ps: ps)
    o.opener = opener
    o.pullRequests = false
    o.poll = false
    return (Engine(storage: storage, send: sink.send, options: o), sink, storage)
}

/// Waits (up to 5 s) until the reply with this id arrives.
@MainActor
func awaitReply(_ sink: Sink, _ id: String) async -> WireValue? {
    for _ in 0..<500 {
        if let r = sink.reply(id) { return r }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return nil
}
