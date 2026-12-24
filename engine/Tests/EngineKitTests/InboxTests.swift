import AgentBoardCore
import AgentBoardLink
import Foundation
import NIOEmbedded
import NIOWebSocket
import Testing
@testable import EngineKit

/// The phone's Inbox: turn ends from the board's snapshots, answered by itself, kept on disk, sent to the browsers.
@MainActor
@Suite struct InboxTests {
    static let m: Int64 = 60_000

    func snap(_ agents: [BoardAgent], main: Bool = true, branch: String = "main") -> BoardSnapshot {
        var s = BoardSnapshot()
        s.hosts = [LOCAL_HOST]
        s.projects = ["shop": "Shop"]
        s.workspaces = [BoardWorkspace(id: "Local|w1", worktreeId: "w1", project: "shop", repo: "shop", name: main ? "main" : "feature",
                                       branch: branch, isMain: main, agents: agents)]
        return s
    }

    func agent(_ state: AgentState, at: Int64, last: String?, prompt: String? = "Fix the cart", outcome: String? = nil) -> BoardAgent {
        BoardAgent(id: "Local|w1|s1", sessionId: "s1", orcaSessionId: "s1", paneKey: "structured-agent-session-s1:leaf", state: state,
                   outcome: outcome, title: "Cart", prompt: prompt, last: last, updatedAt: at)
    }

    var row: (Inbox) -> InboxRow? { { $0.rows["\(LOCAL_HOST)|s1"] } }

    @Test func statesWithoutAI() {
        #expect(classifyTurn(agent(.waiting, at: 0, last: "Which?")) == .question)
        #expect(classifyTurn(agent(.blocked, at: 0, last: "x")) == .blocked)
        #expect(classifyTurn(agent(.done, at: 0, last: "x", outcome: "failure")) == .blocked)
        var interrupted = agent(.done, at: 0, last: "x"); interrupted.interrupted = true
        #expect(classifyTurn(interrupted) == .blocked)
        #expect(classifyTurn(agent(.done, at: 0, last: "x")) == .finished)
    }

    @Test func turnEndsNotifyAfterTheFirstReadAndAreAnsweredByANewPrompt() throws {
        _ = testSetup
        let inbox = Inbox(store: nil)
        // The first read seeds the row and never notifies.
        #expect(inbox.observe(snap([agent(.done, at: NOW - 5 * Self.m, last: "Done.")]), now: NOW).notes.isEmpty)
        #expect(row(inbox)?.turns.map(\.state) == [.finished])
        // Working, then a prompt: a question waits on the person and notifies once.
        inbox.observe(snap([agent(.working, at: NOW + Self.m, last: "Done.", prompt: "Now the totals")]), now: NOW + Self.m)
        #expect(row(inbox)?.turns.first?.answeredAt == NOW + Self.m)
        let q = inbox.observe(snap([agent(.waiting, at: NOW + 2 * Self.m, last: "Which rounding?", prompt: "Now the totals")]), now: NOW + 2 * Self.m)
        #expect(q.notes.count == 1 && q.notes.first?.inbox == "\(LOCAL_HOST)|s1" && q.notes.first?.kind == .needsYou)
        #expect(inbox.observe(snap([agent(.waiting, at: NOW + 2 * Self.m, last: "Which rounding?", prompt: "Now the totals")]), now: NOW + 3 * Self.m).notes.isEmpty)
        let r = try #require(row(inbox))
        #expect(r.turns.map(\.state) == [.question, .finished] && r.turns.first?.waiting == true && r.turns.first?.answeredAt == nil)
        // Leaving the prompt answers it.
        inbox.observe(snap([agent(.working, at: NOW + 4 * Self.m, last: "Which rounding?", prompt: "Now the totals")]), now: NOW + 4 * Self.m)
        #expect(row(inbox)?.turns.first?.answeredAt == NOW + 4 * Self.m)
    }

    @Test func anotherAgentsMailIsNotAnAnswer() {
        _ = testSetup
        let inbox = Inbox(store: nil)
        inbox.observe(snap([agent(.done, at: NOW, last: "Failed.", outcome: "failure")]), now: NOW)
        inbox.observe(snap([agent(.working, at: NOW + Self.m, last: "Failed.", prompt: "──── From: W (w) (worker_done) ────\nSubject: done")]), now: NOW + Self.m)
        #expect(row(inbox)?.turns.first?.answeredAt == nil)
        // A message sent from the phone answers it.
        inbox.sent(cardId: "Local|w1|s1", now: NOW + 2 * Self.m)
        #expect(row(inbox)?.turns.first?.answeredAt == NOW + 2 * Self.m)
    }

    @Test func onlyTheDefaultBranchUnlessAllBranches() {
        _ = testSetup
        let inbox = Inbox(store: nil)
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")], main: false, branch: "feature"), now: NOW)
        #expect(inbox.rows.isEmpty)
        inbox.setAllBranches(true)
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")], main: false, branch: "feature"), now: NOW)
        #expect(inbox.rows.count == 1)
        // A worktree that is not the main checkout but sits on main counts as main.
        #expect(inboxScope(BoardWorkspace(id: "x", branch: "master"), allBranches: false))
    }

    @Test func keepsTwentyTurnsComesBackFromTheArchiveAndDropsOldRows() {
        _ = testSetup
        let inbox = Inbox(store: nil)
        for i in 0..<25 { inbox.observe(snap([agent(.done, at: NOW + Int64(i) * Self.m, last: "Reply \(i)")]), now: NOW + Int64(i) * Self.m) }
        #expect(row(inbox)?.turns.count == Inbox.maxTurns && row(inbox)?.turns.first?.text == "Reply 24")
        #expect(inbox.archive("\(LOCAL_HOST)|s1", on: true, now: NOW + 30 * Self.m))
        #expect(row(inbox)?.archivedAt != nil)
        inbox.observe(snap([agent(.done, at: NOW + 31 * Self.m, last: "Reply 25")]), now: NOW + 31 * Self.m)
        #expect(row(inbox)?.archivedAt == nil)
        inbox.observe(BoardSnapshot(), now: NOW + 31 * 86_400_000)
        #expect(inbox.rows.isEmpty)
    }

    @Test func rowsLiveInPrivateFiles() throws {
        _ = testSetup
        let dir = tempDir() + "/inbox"
        let inbox = Inbox(store: InboxStore(dir: dir))
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW)
        inbox.setAllBranches(true)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir)
        #expect(files.count == 2 && !files.contains { $0.hasSuffix(".tmp") })
        for f in files { #expect((try FileManager.default.attributesOfItem(atPath: "\(dir)/\(f)")[.posixPermissions] as? Int) == 0o600) }
        #expect((try FileManager.default.attributesOfItem(atPath: dir)[.posixPermissions] as? Int) == 0o700)
        let again = Inbox(store: InboxStore(dir: dir))
        #expect(again.allBranches && again.rows == inbox.rows)
        // Read again, the same turn end is not a new one.
        again.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW + Self.m)
        #expect(again.rows["\(LOCAL_HOST)|s1"]?.turns.count == 1)
    }

    @Test func theWholeMessageReplacesThePreview() async {
        _ = testSetup
        let inbox = Inbox(store: nil)
        inbox.readWhole = { _, sid in sid == "s1" ? ("The whole reply, longer than the board's preview.", "a9") : nil }
        inbox.observe(snap([agent(.done, at: NOW, last: "The whole reply, longer…")]), now: NOW)
        for _ in 0..<100 where row(inbox)?.turns.first?.whole != true { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(row(inbox)?.turns.first?.text == "The whole reply, longer than the board's preview.")
        #expect(row(inbox)?.turns.first?.itemId == "a9")
    }

    @Test func theDemoHasEveryState() {
        _ = testSetup
        let rows = Inbox.demoRows(demoSnapshot(now: NOW), now: NOW)
        let turns = rows.flatMap(\.turns)
        #expect(Set(turns.map(\.state)).isSuperset(of: [.decision, .plan, .question, .action, .blocked, .finished]))
        // Briefs on what waits (an optional ask, a stale bot), a go-ahead, and a row whose agent is gone (no chat).
        #expect(rows.filter { $0.turns.first?.waiting == true && $0.turns.first?.answeredAt == nil && $0.archivedAt == nil }.allSatisfy { $0.brief?.at == $0.turns.first?.at })
        #expect(rows.contains { $0.brief?.optional == true && $0.turns.first?.waiting == true } && rows.contains { $0.brief?.stale == true })
        #expect(rows.contains { $0.turns.first?.goAhead == true && $0.turns.first?.waiting == true } && turns.allSatisfy { $0.summary == nil })
        // The plan: now, later and clear, on the rows that wait.
        let plan = Inbox.demoPlan(rows, now: NOW)
        #expect(Set(plan.order.map(\.group)) == [.now, .later, .clear] && plan.order.allSatisfy { e in rows.contains { $0.key == e.row && $0.turns.first?.waiting == true } })
        #expect(rows.contains { r in !r.cardId.isEmpty && findAgent(id: r.cardId, in: demoSnapshot(now: NOW)) == nil })
        #expect(rows.contains { $0.archivedAt != nil })
        #expect(rows.contains { $0.turns.first?.answeredAt != nil } && rows.contains { $0.turns.first?.waiting == true && $0.turns.first?.answeredAt == nil })
    }

    // MARK: The browsers

    /// The lines a browser got, once `until` holds for them (or after 5 s).
    func lines(_ ch: EmbeddedChannel, until: ([WireValue]) -> Bool = { _ in false }) async throws -> [WireValue] {
        var out: [WireValue] = []
        for _ in 0..<50 {
            try await Task.sleep(nanoseconds: 100_000_000)
            while let f = try ch.readOutbound(as: WebSocketFrame.self) {
                if let v = WireValue.parse(Data(String(buffer: f.data).utf8)) { out.append(v) }
            }
            if until(out) { break }
        }
        return out
    }
    func line(_ ch: EmbeddedChannel, _ match: @escaping (WireValue) -> Bool) async throws -> WireValue? {
        try await lines(ch) { $0.contains(where: match) }.first(where: match)
    }

    @Test func browsersGetTheirProfilesRowsAndUpdates() async throws {
        _ = testSetup
        var o = Engine.Options()
        o.paths = testPaths(tempDir())
        o.demo = true
        o.poll = false
        let box = ServerBox()
        let e = Engine(storage: MemoryPrefsStorage([:]), send: { line in Task { @MainActor in box.server?.route(line) } }, options: o)
        let s = Server(engine: e)
        box.server = s
        e.inputs.mobileLinks = true
        e.fanout = { full in s.fanout(full: full) }
        await e.refresh()
        let inbox = Inbox(store: nil, rows: Inbox.demoRows(e.inputs.snapshot, now: NOW))
        inbox.plan = Inbox.demoPlan(Array(inbox.rows.values), now: NOW)
        inbox.onChange = { e.changed() }
        s.inbox = inbox
        let a = EmbeddedChannel(), b = EmbeddedChannel()
        let ia = s.open(a), ib = s.open(b)
        s.receive(ia, #"{"type":"client.hello"}"#)
        // Personal: the notes and the Researcher bot.
        s.receive(ib, #"{"type":"client.hello","view":{"profile":"demo-personal"}}"#)
        let all = try #require(try await line(a) { $0["type"]?.string == "inbox" })
        let some = try #require(try await line(b) { $0["type"]?.string == "inbox" })
        #expect(all["full"] == .bool(true) && all["rows"]?.array?.count == inbox.rows.count)
        #expect(some["rows"]?.array?.count == inbox.rows.values.filter { $0.member == profileBotKey("Researcher") }.count)
        let first = try #require(all["rows"]?.array?.first { $0["turn"]?["waiting"] == .bool(true) && $0["turn"]?["answeredAt"] == nil })
        #expect(first["chat"] == .bool(true) && first["turn"]?["text"]?.string?.isEmpty == false)
        #expect(all["ai"]?["on"] == .bool(true) && all["ai"]?["missing"] == .array([]))
        // The brief on the rows that have one, the plan on the rows this browser gets, the models in the AI settings.
        #expect(all["rows"]?.array?.contains { $0["brief"]?["ask"]?.string?.isEmpty == false && $0["brief"]?["effort"] != nil } == true)
        #expect(all["plan"]?["order"]?.array?.count == inbox.plan?.order.count && all["ai"]?["models"]?["brief"]?.string == "claude-haiku-5-5")
        let someRows = Set(some["rows"]?.array?.compactMap { $0["key"]?.string } ?? [])
        #expect(some["plan"]?["order"]?.array?.allSatisfy { someRows.contains($0["row"]?.string ?? "") } == true)
        s.receive(ia, #"{"id":"m","type":"inbox.setModel","part":"plan","model":"claude-sonnet-5-5"}"#)
        #expect(try await line(b) { $0["type"]?.string == "inbox" && $0["ai"]?["models"]?["plan"]?.string == "claude-sonnet-5-5" } != nil)
        // The AI switch is the computer's: every browser hears it.
        s.receive(ia, #"{"id":"0","type":"inbox.setAI","on":false}"#)
        #expect(try await line(b) { $0["type"]?.string == "inbox" && $0["ai"]?["on"] == .bool(false) } != nil)
        // Archiving sends that row again.
        let key = try #require(first["key"]?.string)
        s.receive(ia, #"{"id":"1","type":"inbox.archive","row":"\#(key)"}"#)
        let archived: (WireValue) -> Bool = { $0["type"]?.string == "inbox" && $0["full"] == .bool(false) && $0["rows"]?.array?.first?["archived"] == .bool(true) }
        #expect(try await line(a, archived) != nil)
        s.receive(ia, #"{"id":"3","type":"inbox.archive","row":"gone"}"#)
        #expect(try await line(a) { $0["id"]?.string == "3" }?["ok"] == .bool(false))
        // Go ahead: `chat.send` to a chat the browser has not open answers the row.
        e.chatPortOverride = DemoChat()
        e.onSent = { inbox.sent(cardId: $0, now: NOW) }
        let card = try #require(first["cardId"]?.string)
        s.receive(ia, #"{"id":"4","type":"chat.send","key":"\#(card)","text":"Go ahead"}"#)
        #expect(try await line(a) { $0["id"]?.string == "4" }?["ok"] == .bool(true))
        #expect(inbox.rows[key]?.turns.first?.answeredAt == NOW)
    }

    /// Settings › Inbox, off from one browser: the other follows, a turn that ends makes no AI call and still notifies with
    /// the reply's words, from the board; on again, the rows and the analysis are back.
    @Test func offTheBoardNotifiesAndNothingIsAnalysed() async throws {
        _ = testSetup
        final class Ps: @unchecked Sendable { var state = "working", last = "", at: Int64 = 0 }
        let ps = Ps()
        var o = Engine.Options()
        o.paths = testPaths(tempDir())
        o.pullRequests = false
        o.poll = false
        o.cli = CliRunner(fake: { args in
            switch Array(args.prefix(2)) {
            case ["environment", "list"]: return .result(JSON.parse(Data(#"{"environments":[]}"#.utf8))!)
            case ["repo", "list"]: return .result(JSON.parse(Data(#"{"repos":[{"id":"r1","path":"/src/shop","displayName":"shop"}]}"#.utf8))!)
            case ["worktree", "ps"]: return .result(JSON.parse(Data("""
                {"worktrees":[{"worktreeId":"r1::/src/shop","repoId":"r1","repo":"shop","path":"/src/shop","branch":"refs/heads/main","displayName":"main",
                 "isMainWorktree":true,"agents":[{"paneKey":"structured-agent-session-s1:leaf-s1","address":"orca_session_id:s1","orcaSessionId":"s1",
                 "agentType":"claude","state":"\(ps.state)","conversationName":"Cart","lastAssistantMessage":"\(ps.last)","updatedAt":\(ps.at),
                 "children":[],"interrupted":false,"activity":{"unread":true}}]}]}
                """.utf8))!)
            default: return .failure("unexpected")
            }
        })
        let e = Engine(storage: MemoryPrefsStorage([PrefKey.floatingChats: .bool(false)]), send: { _ in }, options: o)
        let s = Server(engine: e), t = RecordingTransport(), phone = PushReceiver()
        e.fanout = { s.fanout(full: $0) }
        let file = PushSubscriberFile(path: tempDir() + "/subs.json")
        file.save([PushSubscriber(endpoint: "https://push.example.net/a", p256dh: phone.p256dh, auth: phone.authSecret, prefs: PushPrefs(finished: true), addedAt: 0)])
        let push = PushCenter(vapid: VAPID(), file: file, transport: t)
        let store = InboxStore(dir: tempDir() + "/inbox"), judge = FakeJudge(answer: InboxJudgment(state: .question, goAhead: 0)), writer = FakeWriter()
        let inbox = aiInbox(judge, writer, store: store)
        inbox.clock = { Engine.clock }
        inbox.onChange = { e.changed() }
        s.inbox = inbox
        e.onSnapshot = { push.observe($0, inbox: inbox.observe($0, now: Engine.clock).notes) }
        func read(_ state: String, _ last: String) async {
            (ps.state, ps.last, ps.at) = (state, last, max(ps.at + 1, Engine.clock))
            await e.refresh()
            await settle(inbox)
            for _ in 0..<200 where push.inFlight > 0 { try? await Task.sleep(nanoseconds: 10_000_000) }
        }
        await read("done", "Ready.")
        #expect(inbox.rows.count == 1)
        let a = EmbeddedChannel(), b = EmbeddedChannel()
        let ia = s.open(a), ib = s.open(b)
        s.receive(ia, #"{"type":"client.hello"}"#); s.receive(ib, #"{"type":"client.hello"}"#)
        #expect(try await line(b) { $0["type"]?.string == "inbox" && $0["on"] == .bool(true) && $0["rows"]?.array?.count == 1 } != nil)

        s.receive(ia, #"{"id":"1","type":"inbox.setOn","on":false}"#)
        #expect(try await line(b) { $0["type"]?.string == "inbox" && $0["on"] == .bool(false) && $0["removed"]?.array?.count == 1 } != nil)
        await read("working", "Ready.")
        await read("done", "The totals round per line now.")
        #expect(judge.calls.count == 0 && writer.briefCount == 0 && writer.planCount == 0)
        #expect(t.requests.count == 1)
        let body = try phone.open(try #require(t.requests.last?.httpBody))
        let n = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect((n["body"] as? String)?.hasSuffix("The totals round per line now.") == true && n["inbox"] == nil)
        // Kept for the next start, beside the AI switch's own value.
        let kept = Inbox(store: store)
        #expect(!kept.on && kept.aiSetting)

        s.receive(ia, #"{"id":"2","type":"inbox.setOn","on":true}"#)
        #expect(try await line(b) { $0["type"]?.string == "inbox" && $0["rows"]?.array?.first?["turn"]?["text"]?.string == "The totals round per line now." } != nil)
        #expect(judge.calls.count == 0 && t.requests.count == 1, "what came meanwhile fills the rows, no more")
        await read("working", "")
        await read("done", "Should I round per order too?")
        #expect(judge.calls.count == 1 && writer.briefCount == 1)
    }

    @Test func theInboxsNoteReplacesTheBoardsForTheSameCard() async throws {
        _ = testSetup
        let t = RecordingTransport()
        let file = PushSubscriberFile(path: tempDir() + "/subs.json")
        let phone = PushReceiver()
        file.save([PushSubscriber(endpoint: "https://push.example.net/a", p256dh: phone.p256dh, auth: phone.authSecret, prefs: PushPrefs(), addedAt: 0)])
        let center = PushCenter(vapid: VAPID(), file: file, transport: t)
        center.observe(snap([agent(.done, at: NOW, last: "Done.")]))
        let note = PushNote(cardId: "Local|w1|s1", kind: .needsYou, title: "Cart", body: "b", inbox: "\(LOCAL_HOST)|s1")
        center.observe(snap([agent(.waiting, at: NOW + Self.m, last: "Which?")]), inbox: [note])
        for _ in 0..<200 where center.inFlight > 0 { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(t.requests.count == 1)
        let body = try phone.open(try #require(t.requests.first?.httpBody))
        let o = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(o["inbox"] as? String == "\(LOCAL_HOST)|s1" && o["id"] as? String == "Local|w1|s1" && o["chat"] as? Bool == true)
        // A chat that does not open on the phone: the tap opens the Inbox tab.
        center.opensChat = { _ in false }
        let tab = try #require(try JSONSerialization.jsonObject(with: center.payload(note)) as? [String: Any])
        #expect(tab["chat"] as? Bool == false)
    }
}
