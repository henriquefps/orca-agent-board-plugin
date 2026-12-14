import AgentBoardCore
import Foundation
import Testing
@testable import EngineKit

/// A send route that takes every message.
final class TakeAll: ReplySending, @unchecked Sendable {
    let lock = NSLock()
    var sent: [[String]] = []
    func send(_ args: [String], to a: BoardAgent) async -> SendResult { lock.withLock { sent.append(args) }; return .accepted(requestId: "", queued: true) }
    func wait(_ args: [String], timeout: Int) async -> WaitResult? { nil }
    var follows: Bool { false }
}

/// Replies, the switcher's copy-path key, close merged and Recent's period through `Engine.handle`.
@MainActor
@Suite struct ReplyCloseTests {
    func state(_ e: Engine) -> WireValue { WireValue.parse(Data((e.emit(full: true) ?? "{}").utf8)) ?? .null }
    func card(_ s: WireValue, _ id: String) -> WireValue? {
        s["board"]?["items"]?.array?.first { $0["id"]?.string == id }
    }

    @Test func typedReplyFromTheCard() async throws {
        _ = testSetup
        let sink = Sink()
        let route = TakeAll()
        var o = Engine.Options()
        o.paths = testPaths(tempDir()); o.cli = fakeCli(); o.opener = FakeOpener(); o.pullRequests = false; o.poll = false
        o.replySender = route
        let e = Engine(storage: MemoryPrefsStorage([PrefKey.floatingChats: .bool(false)]), send: sink.send, options: o)
        await e.refresh()
        let id = try #require(e.inputs.snapshot.workspaces.flatMap(\.agents).first { $0.orcaSessionId == "s1" }?.id)
        var c = try #require(card(state(e), id))
        #expect(c["canReply"] == .bool(true) && c["answerInOrca"] == .bool(true) && c["draft"] == nil)
        e.handle(#"{"id":"1","type":"reply.open","agentId":"\#(id)"}"#)
        #expect(sink.reply("1")?["result"]?["opened"] == .bool(true))
        c = try #require(card(state(e), id))
        #expect(c["answerInOrca"] == .bool(false), "the field replaces the quiet action")
        #expect(c["draft"]?["focus"] != nil && c["draft"]?["canSend"] == .bool(false) && c["draft"]?["queueNote"] != nil)
        e.handle(#"{"type":"reply.setText","agentId":"\#(id)","text":"Stripe"}"#)
        e.handle(#"{"id":"2","type":"reply.send","agentId":"\#(id)"}"#)
        let r = await awaitReply(sink, "2")
        #expect(r?["result"]?["sent"] == .bool(true) && r?["result"]?["queued"] == .bool(true))
        #expect(route.sent == [["agent", "send", "--id=orca_session_id:s1", "--text=Stripe"]])
        c = try #require(card(state(e), id))
        #expect(c["draft"] == nil && c["mark"]?["queued"] == .bool(true))
        // A terminal agent takes no reply.
        let term = try #require(e.inputs.snapshot.workspaces.flatMap(\.agents).first { $0.kind == .terminal }?.id)
        e.handle(#"{"id":"3","type":"reply.open","agentId":"\#(term)"}"#)
        #expect(sink.reply("3")?["result"]?["opened"] == .bool(false))
        e.handle(#"{"id":"4","type":"reply.send","agentId":"nope"}"#)
        #expect(await awaitReply(sink, "4")?["error"]?["code"] == .string("not_found"))
    }

    func demoEngine() -> (Engine, Sink) {
        _ = testSetup
        let sink = Sink()
        var o = Engine.Options()
        o.paths = testPaths(tempDir()); o.demo = true; o.poll = false
        return (Engine(storage: MemoryPrefsStorage([:]), send: sink.send, options: o), sink)
    }

    @Test func suggestionsAndTheSwitcherCopyPathKey() async throws {
        let (e, sink) = demoEngine()
        await e.refresh()
        let book = demoSuggestions(now: 0)
        let all = e.inputs.snapshot.workspaces.flatMap { w in w.agents.map { (w, $0) } }
        let (w, a) = try #require(all.first { book.suggestion($0.1.orcaSessionId) != nil && showsSuggestionLine($0.1, $0.0, suggestion: book.suggestion($0.1.orcaSessionId), replyOpen: false) })
        let s = book.suggestion(a.orcaSessionId)!
        #expect(card(state(e), a.id)?["suggestion"] == .string(s.text))
        e.handle(#"{"type":"reply.open","agentId":"\#(a.id)","prefill":true}"#)
        let c = try #require(card(state(e), a.id))
        #expect(c["suggestion"] == nil && c["draft"]?["text"] == .string(s.text) && c["draft"]?["selectAll"] == .bool(true))
        e.handle(#"{"type":"reply.cancel","agentId":"\#(a.id)"}"#)
        // Opened empty: the suggestion is ghost text, Tab takes it.
        e.handle(#"{"type":"reply.open","agentId":"\#(a.id)"}"#)
        #expect(card(state(e), a.id)?["draft"]?["ghost"] == .string(s.text))
        e.handle(#"{"id":"2","type":"reply.acceptGhost","agentId":"\#(a.id)"}"#)
        #expect(sink.reply("2")?["result"]?["accepted"] == .bool(true))
        #expect(card(state(e), a.id)?["draft"]?["text"] == .string(s.text))
        e.handle(#"{"id":"3","type":"switcher.copyPath","key":"agent:\#(a.id)"}"#)
        #expect(sink.reply("3")?["result"]?["path"] == .string(w.path) && sink.reply("3")?["result"]?["danger"] == .bool(false))
        e.handle(#"{"id":"4","type":"switcher.copyPath","key":"nope"}"#)
        #expect(sink.reply("4")?["error"] != nil)
    }

    @Test func closeMergedFromTheEngine() async throws {
        let (e, sink) = demoEngine()
        await e.refresh()
        await e.refreshPullRequests()
        var st = state(e)
        #expect(st["close"]?["open"] == .bool(false))
        let n = try #require(st["board"]?["closeMerged"]?["count"]?.int)
        #expect(n == 3 && st["board"]?["closeMerged"]?["text"] == .string("Close 3 merged"))
        e.handle(#"{"id":"1","type":"close.open"}"#)
        #expect(await awaitReply(sink, "1")?["result"]?["opened"] == .bool(true))
        st = state(e)
        let ready = try #require(st["close"]?["ready"]?.array)
        #expect(ready.count == 3 && st["close"]?["blocked"]?.array?.count == 1 && st["close"]?["title"] == .string("Close merged worktrees"))
        let blocked = st["close"]!["blocked"]!.array![0]["id"]!.string!
        let first = ready[0]["id"]!.string!
        e.handle(#"{"id":"2","type":"close.confirm","ids":["\#(first)","\#(blocked)"]}"#)
        let r = await awaitReply(sink, "2")
        #expect(r?["result"]?["closed"] == .int(1) && r?["result"]?["skipped"] == .int(0), "a row the confirmation did not offer is never sent")
        #expect(!e.inputs.snapshot.workspaces.contains { $0.id == first } && e.inputs.snapshot.workspaces.contains { $0.id == blocked })
        st = state(e)
        #expect(st["close"]?["finished"] == .bool(true) && st["close"]?["summary"] == .string("1 worktree closed"))
        e.handle(#"{"type":"close.dismiss"}"#)
        #expect(state(e)["close"]?["open"] == .bool(false))
    }

    @Test func recentPeriodFromSettingsOnlySetsThePeriod() async {
        let (e, sink, _) = makeEngine()
        e.handle(#"{"type":"settings.set","key":"recentDays","value":14}"#)
        #expect(e.prefs.filters.recentDays == 14 && !e.prefs.filters.recent)
        #expect(state(e)["settings"]?["values"]?["recentDays"] == .int(14))
        e.handle(#"{"id":"1","type":"settings.set","key":"recentDays","value":5}"#)
        #expect(sink.reply("1")?["error"]?["code"] == .string("bad_request"))
        e.handle(#"{"type":"board.setRecentDays","days":3}"#)
        #expect(e.prefs.filters.recent && e.prefs.filters.recentDays == 3, "the pill's menu picks and turns it on")
    }
}
