import AgentBoardCore
import Foundation
import Testing
@testable import EngineKit

/// `--demo`: Core's invented board, served over the same protocol; nothing real is opened, renamed or paired.
@MainActor
@Suite struct DemoTests {
    func demoEngine() async -> (Engine, Sink) {
        _ = testSetup
        let sink = Sink()
        var o = Engine.Options()
        o.paths = testPaths(tempDir())
        o.demo = true
        o.poll = false
        let e = Engine(storage: MemoryPrefsStorage([:]), send: sink.send, options: o)
        await e.refresh()
        return (e, sink)
    }

    @Test func servesTheDemoBoardWithProfilesAndMachines() async throws {
        let (e, _) = await demoEngine()
        let line = try #require(e.emit(full: true))
        let s = try #require(WireValue.parse(Data(line.utf8)))
        #expect((s["board"]?["items"]?.array?.count ?? 0) > 10)
        #expect((s["profiles"]?["list"]?.array?.count ?? 0) == demoProfiles().count)
        #expect(s["machines"]?["hosts"]?.array?.map { $0["label"]?.string ?? "" } == [LOCAL_HOST, "Build server"])
        // The demo's waiting chat offers Answer in Orca; a bot card carries its avatar.
        let cards = s["board"]?["items"]?.array ?? []
        #expect(cards.contains { $0["answerInOrca"] == .bool(true) })
        #expect(cards.contains { $0["avatar"] != nil && $0["profileKey"]?.string?.hasPrefix("bot:") == true })
    }

    @Test func openAndRenameAnswerWithoutTouchingOrca() async throws {
        let (e, sink) = await demoEngine()
        let w = try #require(e.inputs.snapshot.workspaces.first { $0.host == LOCAL_HOST && $0.agents.contains { $0.kind == .chat } })
        let a = try #require(w.agents.first { $0.kind == .chat })
        e.handle(#"{"id":"1","type":"agent.open","workspaceId":"\#(w.id)","agentId":"\#(a.id)"}"#)
        e.handle(#"{"id":"2","type":"agent.rename","agentId":"\#(a.id)","title":"Renamed in the demo"}"#)
        e.handle(#"{"id":"3","type":"machines.pair","key":"env-1"}"#)
        let r1 = try #require(await awaitReply(sink, "1"))
        #expect(r1["result"]?["opened"] == .bool(true))
        let r2 = try #require(await awaitReply(sink, "2"))
        #expect(r2["result"]?["sent"] == .bool(true))
        #expect(e.inputs.snapshot.workspaces.flatMap(\.agents).contains { $0.id == a.id && $0.title == "Renamed in the demo" })
        let r3 = try #require(await awaitReply(sink, "3"))
        #expect(r3["ok"] == .bool(false))
    }
}
