import AgentBoardCore
import Foundation
import Testing
@testable import EngineKit

/// What the fakes were asked, and how many ran at once.
final class AICalls: @unchecked Sendable {
    let lock = NSLock()
    var inputs: [InboxAIInput] = []
    var running = 0, most = 0
    func begin(_ i: InboxAIInput) { lock.lock(); inputs.append(i); running += 1; most = max(most, running); lock.unlock() }
    func end() { lock.lock(); running -= 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return inputs.count }
}

struct FakeJudge: InboxClassifier {
    var answer: InboxJudgment?
    let calls = AICalls()
    func classify(_ i: InboxAIInput) async throws -> InboxJudgment {
        calls.begin(i); defer { calls.end() }
        try await Task.sleep(nanoseconds: 20_000_000)
        guard let answer else { throw InboxAIError(description: "HTTP 500") }
        return answer
    }
}

/// The brief and the plan, faked: what each call got, and its answers (nil: the call fails).
final class FakeWriter: InboxWriter, @unchecked Sendable {
    let lock = NSLock()
    var answer: InboxBrief?
    var planAnswer: [InboxPlanEntry]?
    var failPlan = false
    /// The errors the next brief calls fail with, one per call, before the answers.
    var failures: [String] = []
    var usage: InboxUsage?
    private(set) var briefs: [(input: InboxBriefInput, model: String)] = []
    private(set) var plans: [(items: [InboxPlanItem], model: String)] = []
    init(_ answer: InboxBrief? = InboxBrief(about: "a", status: "s", ask: "Decide the rounding."), plan: [InboxPlanEntry]? = nil) {
        self.answer = answer; planAnswer = plan
    }
    var briefCount: Int { lock.lock(); defer { lock.unlock() }; return briefs.count }
    var planCount: Int { lock.lock(); defer { lock.unlock() }; return plans.count }
    func brief(_ i: InboxBriefInput, model: String) async throws -> InboxBriefAnswer {
        let (a, u, f) = lock.withLock { briefs.append((i, model)); return (answer, usage, failures.isEmpty ? nil : failures.removeFirst()) }
        if let f { throw InboxAIError(description: f, usage: u) }
        guard var a else { throw InboxAIError(description: "timeout") }
        try await Task.sleep(nanoseconds: 5_000_000)
        a.model = model
        return InboxBriefAnswer(brief: a, usage: u)
    }
    func plan(_ items: [InboxPlanItem], model: String) async throws -> InboxPlanAnswer {
        let (a, failPlan) = lock.withLock { plans.append((items, model)); return (planAnswer, self.failPlan) }
        // By default: every item now, in the order given.
        if failPlan { throw InboxAIError(description: "HTTP 529") }
        let order = a ?? items.map { InboxPlanEntry(row: $0.id, group: .now, reason: "r") }
        return InboxPlanAnswer(order: order)
    }
}

/// Stage 2 and v4: the AI analysis behind the switch (Jev's state, the brief, the plan). No test calls the real APIs.
extension InboxTests {
    static let long = String(repeating: "I changed the cart totals and the rounding. ", count: 10) + "Should I round per line or per order?"
    static let key = "\(LOCAL_HOST)|s1"

    func aiInbox(_ judge: FakeJudge?, _ writer: FakeWriter?, store: InboxStore? = nil, rows: [InboxRow] = []) -> Inbox {
        let inbox = Inbox(store: store, rows: rows)
        inbox.classifier = judge
        inbox.writer = writer
        inbox.clock = { NOW + 10 * Self.m }
        return inbox
    }

    func settle(_ inbox: Inbox) async {
        for _ in 0..<300 where inbox.aiRunning > 0 || !inbox.aiQueue.isEmpty || inbox.planRunning || !inbox.briefing.isEmpty {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// A row that waits on the person (a question at `at`), with a brief when `briefed`.
    func waitingRow(_ i: Int, at: Int64, briefed: Bool = false, project: String = "Shop") -> InboxRow {
        InboxRow(key: "\(LOCAL_HOST)|s\(i)", cardId: "Local|w1|s\(i)", title: "T\(i)", project: project, workspace: "main", branch: "main",
                 machine: LOCAL_HOST, member: "m", touchedAt: at, turns: [InboxTurn(id: "t\(i)", text: "Which one? \(i)", at: at, state: .question)],
                 brief: briefed ? InboxBrief(about: "a\(i)", status: "s", ask: "Pick \(i).", at: at, model: "claude-haiku-5-5") : nil)
    }

    @Test func offSendsNothingAndTurnedOnBackfillsOnlyWhatWaits() async {
        _ = testSetup
        let judge = FakeJudge(answer: InboxJudgment(state: .question, goAhead: 0.9)), writer = FakeWriter()
        let inbox = aiInbox(judge, writer)
        // The first read fills the rows and is never analysed (a finished turn end gets no backfill either).
        inbox.observe(snap([agent(.done, at: NOW, last: Self.long)]), now: NOW)
        await settle(inbox)
        #expect(judge.calls.count == 0 && writer.briefCount == 0 && writer.planCount == 0)
        // Off: a new turn end gets the states without AI and nothing is sent, no brief and no plan.
        inbox.setAI(false)
        inbox.observe(snap([agent(.waiting, at: NOW + Self.m, last: Self.long + " (2)")]), now: NOW + Self.m)
        inbox.clock = { NOW + 60 * Self.m }
        inbox.planCheck()
        await settle(inbox)
        #expect(judge.calls.count == 0 && writer.briefCount == 0 && writer.planCount == 0)
        #expect(row(inbox)?.turns.first?.state == .question && row(inbox)?.brief == nil)
        // Back on: the row that waits without a brief gets one (the backfill: no Jev); the next turn end is analysed once.
        inbox.setAI(true)
        await settle(inbox)
        #expect(judge.calls.count == 0 && writer.briefCount == 1 && row(inbox)?.brief?.at == NOW + Self.m)
        inbox.observe(snap([agent(.done, at: NOW + 3 * Self.m, last: Self.long + " (3)")]), now: NOW + 3 * Self.m)
        await settle(inbox)
        #expect(judge.calls.count == 1 && writer.briefCount == 2)
        #expect(inbox.todayCounts == (2, 0))
    }

    @Test func theFirstBriefReadsTheTranscriptAndLandsOnTheRow() async throws {
        _ = testSetup
        let judge = FakeJudge(answer: InboxJudgment(state: .decision, goAhead: 0.2))
        let writer = FakeWriter(InboxBrief(about: "Fix the cart totals.", status: "The totals are fixed.", ask: "Decide whether to round per line or per order.",
                                           effort: .decide, minutes: 3, unblocks: "The agent finishes the totals."))
        let inbox = aiInbox(judge, writer)
        var notes: [PushNote] = []
        inbox.onNote = { notes.append($0) }
        var asked: [String] = []
        inbox.readTranscript = { machine, sid in
            asked.append("\(machine)|\(sid)")
            return [InboxLine(agent: false, text: "Fix the cart"), InboxLine(agent: true, text: String(repeating: "x", count: 5000)),
                    InboxLine(agent: false, text: String(repeating: "y", count: 3000)), InboxLine(agent: true, text: Self.long)]
        }
        inbox.observe(snap([agent(.done, at: NOW, last: "Earlier reply.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: Self.long)]), now: NOW + Self.m)
        await settle(inbox)
        let r = try #require(row(inbox))
        #expect(r.turns.first?.state == .decision && r.turns.first?.summary == nil)
        #expect(r.brief?.ask == "Decide whether to round per line or per order." && r.brief?.at == NOW + Self.m && r.brief?.model == "claude-haiku-5-5")
        // Moved into Waiting on you by the analysis: the note says the brief's ask.
        #expect(notes.count == 1 && notes.first?.inbox == Self.key && notes.first?.body.contains("Decide whether to round") == true)
        // The brief read the chat's history (the message it is for goes apart, last), each message clipped.
        let i = try #require(writer.briefs.first?.input)
        #expect(asked == ["\(LOCAL_HOST)|s1"] && i.previous == nil && i.message == Self.long && i.project == "Shop" && i.title == "Cart")
        #expect(i.transcript.map(\.agent) == [false, true, false] && i.transcript[1].text.count == InboxAI.agentChars && i.transcript[2].text.count == InboxAI.userChars)
        // Jev gets the message, the earlier turn ends and the project; nothing else.
        #expect(judge.calls.inputs.first == InboxAIInput(message: Self.long, earlier: ["Earlier reply."], project: "Shop"))
    }

    @Test func withoutHistoryTheFirstBriefReadsTheStoredTurnEnds() async throws {
        _ = testSetup
        let writer = FakeWriter()
        let inbox = aiInbox(nil, writer)
        inbox.readTranscript = { _, _ in nil } // a CLI machine, a terminal agent, a failed read
        inbox.setAI(false)
        inbox.observe(snap([agent(.done, at: NOW, last: "First.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: "Second.")]), now: NOW + Self.m)
        inbox.setAI(true)
        inbox.observe(snap([agent(.done, at: NOW + 2 * Self.m, last: "Third.", prompt: "And the totals")]), now: NOW + 2 * Self.m)
        await settle(inbox)
        let i = try #require(writer.briefs.first?.input)
        #expect(i.transcript == [InboxLine(agent: true, text: "First."), InboxLine(agent: true, text: "Second."), InboxLine(agent: false, text: "And the totals")])
        #expect(i.message == "Third.")
    }

    @Test func laterTurnEndsUpdateThePreviousBrief() async throws {
        _ = testSetup
        let writer = FakeWriter()
        let inbox = aiInbox(nil, writer)
        let huge = String(repeating: "z", count: 20_000)
        inbox.observe(snap([agent(.done, at: NOW, last: "One.")]), now: NOW)
        for (n, text) in ["Two.", String(repeating: "w", count: 900), "Four.", huge].enumerated() {
            let at = NOW + Int64(n + 1) * Self.m
            inbox.observe(snap([agent(.done, at: at, last: text, prompt: n == 3 ? String(repeating: "p", count: 3000) : "Go on \(n)")]), now: at)
            await settle(inbox)
        }
        #expect(writer.briefCount == 4 && writer.briefs[0].input.previous == nil)
        let last = try #require(writer.briefs.last?.input)
        // The previous brief, the person's last prompt, the 3 earlier turn ends and the new message, each clipped.
        #expect(last.previous?.ask == "Decide the rounding." && last.previous?.at == NOW + 3 * Self.m && last.transcript.isEmpty)
        #expect(last.prompt.count == InboxAI.promptChars && last.message.count == InboxAI.messageChars)
        #expect(last.earlier.count == 3 && last.earlier[0] == "Four." && last.earlier[1].count == InboxAI.earlierChars && last.earlier[2] == "Two.")
        #expect(row(inbox)?.brief?.at == NOW + 4 * Self.m)
    }

    @Test func failuresLeaveWhatWasThere() async {
        _ = testSetup
        let writer = FakeWriter()
        let inbox = aiInbox(FakeJudge(answer: nil), writer)
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: Self.long)]), now: NOW + Self.m)
        await settle(inbox)
        let first = row(inbox)?.brief
        #expect(first?.at == NOW + Self.m)
        // Both fail: the state without AI, the previous brief.
        writer.answer = nil
        inbox.observe(snap([agent(.done, at: NOW + 2 * Self.m, last: Self.long, outcome: "failure")]), now: NOW + 2 * Self.m)
        await settle(inbox)
        #expect(row(inbox)?.turns.first?.state == .blocked && row(inbox)?.turns.first?.waiting == true && row(inbox)?.brief == first)
        #expect(inbox.todayCounts == (2, 3))
    }

    @Test func atMostTwoAtOnce() async {
        _ = testSetup
        let judge = FakeJudge(answer: InboxJudgment(state: .finished, goAhead: 0.1))
        let inbox = aiInbox(judge, nil)
        inbox.observe(BoardSnapshot(), now: NOW)
        var s = snap([])
        s.workspaces[0].agents = (1...5).map { i in
            BoardAgent(id: "Local|w1|s\(i)", sessionId: "s\(i)", orcaSessionId: "s\(i)", state: .done, title: "T", prompt: "p", last: "Reply \(i)", updatedAt: NOW)
        }
        inbox.observe(s, now: NOW)
        await settle(inbox)
        #expect(judge.calls.count == 5 && judge.calls.most == 2)
    }

    @Test func theBackfillBriefsWhatWaitsAtMostThirtyAndOnce() async {
        _ = testSetup
        let writer = FakeWriter()
        let now = NOW + 10 * Self.m
        var rows = (1...36).map { waitingRow($0, at: now - Int64($0) * Self.m) }
        rows.append(waitingRow(40, at: now - 8 * 86_400_000))                                     // older than 7 days
        var archived = waitingRow(41, at: now); archived.archivedAt = now; rows.append(archived)
        var answered = waitingRow(42, at: now); answered.turns[0].answeredAt = now; rows.append(answered)
        var finished = waitingRow(43, at: now); finished.turns[0].state = .finished; rows.append(finished)
        rows.append(waitingRow(44, at: now, briefed: true))                                         // has one
        let inbox = aiInbox(nil, writer, rows: rows)
        // The first read, with s1's workspace on a branch: out of scope (All branches is off).
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")], main: false, branch: "feature"), now: now)
        await settle(inbox)
        let briefed = Set(writer.briefs.map(\.input.title))
        #expect(writer.briefCount == 30 && briefed == Set((2...31).map { "T\($0)" }), "the 30 newest in scope")
        #expect(writer.briefs.allSatisfy { $0.input.previous == nil })
        // Turned off and on: the rest, never one twice.
        inbox.setAI(false); inbox.setAI(true)
        await settle(inbox)
        #expect(writer.briefCount == 35 && Set(writer.briefs.map(\.input.title)).count == 35)
        writer.answer = nil
        inbox.setAI(false); inbox.setAI(true)
        await settle(inbox)
        #expect(writer.briefCount == 35)
    }

    @Test func thePlanWaitsForQuietAndKeepsItsPace() async throws {
        _ = testSetup
        let writer = FakeWriter()
        var now = NOW
        let inbox = aiInbox(nil, writer, rows: [waitingRow(2, at: NOW - Self.m, briefed: true), waitingRow(3, at: NOW - 2 * Self.m, briefed: true)])
        inbox.clock = { now }
        inbox.observe(BoardSnapshot(), now: now)
        // 60 s after the change, not before.
        now += 59_000; inbox.planCheck(); await settle(inbox)
        #expect(writer.planCount == 0 && inbox.plan == nil)
        now += 1000; inbox.planCheck(); await settle(inbox)
        #expect(writer.planCount == 1)
        let p = try #require(inbox.plan)
        #expect(p.order.map(\.row) == ["\(LOCAL_HOST)|s2", "\(LOCAL_HOST)|s3"] && p.model == "claude-haiku-5-5" && p.at == now)
        // The call reads each row's id, project, age and brief.
        let items = try #require(writer.plans.first?.items)
        #expect(items.map(\.id) == ["r1", "r2"] && items[0].project == "Shop" && abs(items[1].hours - 3.0 / 60) < 1e-9 && items[0].brief?.ask == "Pick 2.")
        // Nothing changed: no call.
        now += 10 * Self.m; inbox.planCheck(); await settle(inbox)
        #expect(writer.planCount == 1)
        // A new waiting row is not in the plan yet (the phone shows it on top of Now); a brief still in flight holds the plan.
        now += Self.m
        inbox.observe(snap([agent(.waiting, at: now, last: "Which rounding?")]), now: now)
        #expect(inbox.plan?.order.count == 2 && inbox.planRows().contains { $0.key == Self.key } && !inbox.briefing.isEmpty)
        await settle(inbox)
        now += 60_000; inbox.planCheck(); await settle(inbox)
        #expect(writer.planCount == 2 && inbox.plan?.order.count == 3)
        // At most once every 5 minutes: a changed brief waits for the pace.
        inbox.observe(snap([agent(.waiting, at: now + 1, last: "Which rounding, then?")]), now: now + 1)
        await settle(inbox)
        now += 2 * Self.m; inbox.planCheck(); await settle(inbox)
        #expect(writer.planCount == 2)
        now += 3 * Self.m; inbox.planCheck(); await settle(inbox)
        #expect(writer.planCount == 3)
        // Answered or archived: out of the plan at once, with no call.
        #expect(inbox.archive("\(LOCAL_HOST)|s2", on: true, now: now))
        inbox.sent(cardId: "Local|w1|s1", now: now)
        #expect(inbox.plan?.order.map(\.row) == ["\(LOCAL_HOST)|s3"] && writer.planCount == 3)
        now += 10 * Self.m; inbox.planCheck(); await settle(inbox)
        #expect(writer.planCount == 3)
    }

    @Test func aFailedPlanKeepsTheLastOneAndPlansAreKept() async throws {
        _ = testSetup
        let dir = tempDir() + "/inbox"
        let writer = FakeWriter(plan: [InboxPlanEntry(row: "r2", group: .later, reason: "Can wait."), InboxPlanEntry(row: "r9", group: .now, reason: "x"),
                                       InboxPlanEntry(row: "r1", group: .now, reason: "Unblocks it.")])
        var now = NOW
        let inbox = aiInbox(nil, writer, store: InboxStore(dir: dir), rows: [waitingRow(2, at: NOW, briefed: true), waitingRow(3, at: NOW - Self.m, briefed: true)])
        inbox.clock = { now }
        inbox.observe(BoardSnapshot(), now: now)
        now += 60_000; inbox.planCheck(); await settle(inbox)
        let p = try #require(inbox.plan)
        #expect(p.order == [InboxPlanEntry(row: "\(LOCAL_HOST)|s3", group: .later, reason: "Can wait."), InboxPlanEntry(row: "\(LOCAL_HOST)|s2", group: .now, reason: "Unblocks it.")])
        // plan.json, 0600, read back by a new engine.
        #expect((try FileManager.default.attributesOfItem(atPath: "\(dir)/plan.json")[.posixPermissions] as? Int) == 0o600)
        #expect(Inbox(store: InboxStore(dir: dir)).plan == p)
        // A failed call: the previous plan stays.
        writer.failPlan = true
        inbox.observe(snap([agent(.waiting, at: now, last: "Which?")]), now: now)
        await settle(inbox)
        now += 5 * Self.m; inbox.planCheck(); await settle(inbox)
        #expect(writer.planCount == 2 && inbox.plan == p && inbox.todayCounts.failed == 1)
    }

    @Test func theModelsAreTheComputersSetting() async throws {
        _ = testSetup
        let dir = tempDir() + "/inbox"
        let writer = FakeWriter()
        var now = NOW
        let inbox = aiInbox(nil, writer, store: InboxStore(dir: dir))
        inbox.clock = { now }
        #expect(inbox.models == ("claude-haiku-5-5", "claude-haiku-5-5"))
        inbox.setModel(part: "brief", model: "claude-sonnet-5-5")
        inbox.setModel(part: "plan", model: "gpt-9")           // not offered: ignored
        inbox.setModel(part: "summary", model: "claude-sonnet-5-5")
        #expect(inbox.models == ("claude-sonnet-5-5", "claude-haiku-5-5"))
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: now)
        inbox.observe(snap([agent(.waiting, at: NOW + Self.m, last: "Which?")]), now: now)
        await settle(inbox)
        #expect(writer.briefs.first?.model == "claude-sonnet-5-5" && row(inbox)?.brief?.model == "claude-sonnet-5-5")
        inbox.setModel(part: "plan", model: "claude-sonnet-5-5")
        now += 60_000; inbox.planCheck(); await settle(inbox)
        #expect(writer.plans.first?.model == "claude-sonnet-5-5" && inbox.plan?.model == "claude-sonnet-5-5")
        let again = Inbox(store: InboxStore(dir: dir))
        #expect(again.models == ("claude-sonnet-5-5", "claude-sonnet-5-5"))
    }

    @Test func orcasFactsWinAndTheStateDecidesWaiting() {
        let done = InboxTurn(id: "t", text: "x", at: 0, state: .finished)
        var failed = done; failed.state = .blocked
        var prompt = done; prompt.state = .question; prompt.onPrompt = true
        // A failed turn stays blocked; a pending prompt stays a question, a decision or a plan (never finished).
        #expect(decideTurn(failed, InboxJudgment(state: .finished, goAhead: 0)) == .blocked)
        #expect(decideTurn(prompt, InboxJudgment(state: .plan, goAhead: 0)) == .plan)
        #expect(decideTurn(prompt, InboxJudgment(state: .finished, goAhead: 0)) == .question)
        // Otherwise Jev's state; it waits on the person unless finished.
        #expect(decideTurn(done, InboxJudgment(state: .action, goAhead: 0)) == .action)
        #expect(decideTurn(done, InboxJudgment(state: .finished, goAhead: 0.9)) == .finished)
        for s in [InboxState.decision, .plan, .question, .action, .blocked] { var t = done; t.state = s; #expect(t.waiting) }
        #expect(!done.waiting)
    }

    @Test func oldRowsStillDecode() throws {
        // Stored before one state decided the group: `waiting` and `options` in the file are read past.
        let old = #"{"id":"t","text":"x","at":0,"state":"finished","waiting":true,"whole":false,"onPrompt":false,"options":["A"]}"#
        let t = try JSONDecoder().decode(InboxTurn.self, from: Data(old.utf8))
        #expect(!t.waiting && t.goAhead == nil)
        // A v3 row with a summary: read (the phone shows it while the row has no brief), and no brief.
        let v3 = #"{"key":"k","cardId":"c","title":"T","project":"P","workspace":"main","branch":"main","machine":"m","member":"x","touchedAt":1,"seen":"","turns":[{"id":"t","text":"x","at":1,"state":"decision","whole":true,"onPrompt":false,"summary":"Needs a pick.","goAhead":true}]}"#
        let r = try JSONDecoder().decode(InboxRow.self, from: Data(v3.utf8))
        #expect(r.brief == nil && r.turns.first?.summary == "Needs a pick." && r.turns.first?.goAhead == true)
    }

    @Test func goAheadOnlyWhenAPlainYesAnswersIt() async throws {
        _ = testSetup
        let inbox = aiInbox(FakeJudge(answer: InboxJudgment(state: .question, goAhead: InboxAI.goAheadFrom)), nil)
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: "PR ready: merge it?")]), now: NOW + Self.m)
        await settle(inbox)
        #expect(row(inbox)?.turns.first?.goAhead == true)
        // Finished, or on a pending prompt (the chat has its buttons): no Go ahead.
        let done = aiInbox(FakeJudge(answer: InboxJudgment(state: .finished, goAhead: 0.95)), nil)
        done.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW)
        done.observe(snap([agent(.done, at: NOW + Self.m, last: "Merged.")]), now: NOW + Self.m)
        let onPrompt = aiInbox(FakeJudge(answer: InboxJudgment(state: .question, goAhead: 0.95)), nil)
        onPrompt.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW)
        onPrompt.observe(snap([agent(.waiting, at: NOW + Self.m, last: "Run the migration?")]), now: NOW + Self.m)
        await settle(done); await settle(onPrompt)
        #expect(row(done)?.turns.first?.goAhead == nil && row(onPrompt)?.turns.first?.goAhead == nil)
    }

    @Test func theAPIsAnswersAreRead() throws {
        let jev = #"{"model":"jev-1.14.0","answers":{"state":{"type":"choice","choice":"action","confidence":0.8,"probabilities":{"action":0.9}},"goAhead":{"type":"noul","noul":0.12}},"usage":{"input_tokens":300,"output_tokens":2}}"#
        #expect(try JevClassifier.parse(Data(jev.utf8)) == InboxJudgment(state: .action, goAhead: 0.12))
        #expect(throws: InboxAIError.self) { try JevClassifier.parse(Data(#"{"answers":{"state":{"choice":"maybe"}}}"#.utf8)) }
        let claude = { (o: [String: Any]) in
            try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "thinking", "thinking": ""],
                ["type": "text", "text": String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self)]]])
        }
        let brief: [String: Any] = ["about": "Fix  the\ncart.", "status": "Done.", "ask": "Answer whether it can merge.", "optional": false, "effort": "quick",
                                    "minutes": 1, "unblocks": "", "stale": false]
        let b = try ClaudeWriter.parseBrief(claude(brief), model: "claude-sonnet-5-5").brief
        #expect(b == InboxBrief(about: "Fix the cart.", status: "Done.", ask: "Answer whether it can merge.", effort: .quick, minutes: 1, model: "claude-sonnet-5-5"))
        var bad = brief; bad["effort"] = "huge"
        #expect(throws: InboxAIError.self) { try ClaudeWriter.parseBrief(claude(bad), model: "m") }
        #expect(throws: InboxAIError.self) { try ClaudeWriter.parseBrief(Data(#"{"stop_reason":"max_tokens","content":[]}"#.utf8), model: "m") }
        // The plan: only the ids asked about, each once, in the model's order.
        let plan = try ClaudeWriter.parsePlan(claude(["order": [["id": "r2", "group": "now", "reason": "Quick."], ["id": "r7", "group": "now", "reason": "?"],
                                                                 ["id": "r2", "group": "later", "reason": "again"], ["id": "r1", "group": "clear", "reason": "Stale."]]]),
                                              ids: ["r1", "r2"])
        #expect(plan.order == [InboxPlanEntry(row: "r2", group: .now, reason: "Quick."), InboxPlanEntry(row: "r1", group: .clear, reason: "Stale.")])
        #expect(throws: InboxAIError.self) { try ClaudeWriter.parsePlan(claude(["order": []]), ids: ["r1"]) }
        // Keys from the environment; each missing one is named.
        #expect(InboxAI.clients([:]).missing == ["TYPESAFE_API_KEY", "ANTHROPIC_API_KEY"])
        let both = InboxAI.clients(["TYPESAFE_API_KEY": "k", "ANTHROPIC_API_KEY": "k"])
        #expect(both.missing.isEmpty && both.classifier != nil && both.writer != nil)
    }

    /// A row without a brief whose turn end `observe` just saw, and a retry delay that runs `during` (what happens in the 30 s).
    func retryInbox(_ writer: FakeWriter, during: @escaping @MainActor (Inbox) -> Void = { _ in }) -> Inbox {
        let inbox = aiInbox(nil, writer)
        inbox.retryDelay = { [unowned inbox] in await MainActor.run { during(inbox) }; try? await Task.sleep(nanoseconds: 5_000_000) }
        inbox.observe(snap([agent(.done, at: NOW, last: "Earlier reply.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: Self.long)]), now: NOW + Self.m)
        return inbox
    }

    @Test func aFailedBriefIsTriedOnceMoreAndThenKept() async {
        _ = testSetup
        for error in ["bad answer (fields)", "timeout", "not reached", "HTTP 429", "HTTP 529"] {
            let writer = FakeWriter(); writer.failures = [error]
            let inbox = retryInbox(writer)
            await settle(inbox)
            #expect(writer.briefCount == 2 && row(inbox)?.brief?.at == NOW + Self.m, "\(error)")
            #expect(inbox.todayCounts == (2, 1))
        }
        // A second failure stays failed: two calls, no brief, both counted (a billed bad answer twice).
        let writer = FakeWriter(); writer.failures = ["bad answer (fields)", "bad answer (fields)"]
        writer.usage = InboxUsage(provider: "anthropic", model: "claude-haiku-5-5", input: 100, output: 20)
        let inbox = retryInbox(writer)
        await settle(inbox)
        #expect(writer.briefCount == 2 && row(inbox)?.brief == nil && inbox.todayCounts == (2, 2) && inbox.briefing.isEmpty)
        #expect(inbox.costs.records.count == 2)
    }

    @Test func thePlanWaitsWhileARetryIsPending() async {
        _ = testSetup
        let writer = FakeWriter(); writer.failures = ["timeout"]
        var plansDuring = -1
        let inbox = retryInbox(writer) { _ in plansDuring = writer.planCount }
        await settle(inbox)
        #expect(plansDuring == 0 && row(inbox)?.brief != nil)
    }

    @Test func noRetryWhenItIsPointless() async {
        _ = testSetup
        // Another 4xx: a bad key, a bad request.
        for error in ["HTTP 401", "HTTP 400", "HTTP 404"] {
            let writer = FakeWriter(); writer.failures = [error]
            let inbox = retryInbox(writer)
            await settle(inbox)
            #expect(writer.briefCount == 1 && row(inbox)?.brief == nil && inbox.briefing.isEmpty, "\(error)")
        }
        // Meanwhile: the switch off, an answer, an archive, a newer turn end.
        let cases: [(String, @MainActor (Inbox) -> Void)] = [
            ("off", { $0.setAI(false) }),
            ("answered", { $0.sent(cardId: "Local|w1|s1", now: NOW + 2 * Self.m) }),
            ("archived", { _ = $0.archive(Self.key, on: true, now: NOW + 2 * Self.m) }),
            ("newer", { $0.observe(self.snap([self.agent(.done, at: NOW + 3 * Self.m, last: Self.long + " (3)")]), now: NOW + 3 * Self.m) }),
        ]
        for (name, during) in cases {
            let writer = FakeWriter(); writer.failures = ["timeout"]
            let inbox = retryInbox(writer, during: during)
            await settle(inbox)
            // "newer": its own brief (a second call), not a retry of the first; the others make no second call.
            #expect(writer.briefCount == (name == "newer" ? 2 : 1), "\(name)")
            #expect(inbox.briefing.isEmpty, "\(name)")
            if name == "newer" { #expect(row(inbox)?.brief?.at == NOW + 3 * Self.m) }
            else { #expect(row(inbox)?.brief == nil, "\(name)") }
        }
    }

    @Test func theBackfillsFailedRowGetsItsBriefFromTheRetry() async {
        _ = testSetup
        let writer = FakeWriter(); writer.failures = ["bad answer (fields)"]
        let inbox = aiInbox(nil, writer)
        inbox.retryDelay = { try? await Task.sleep(nanoseconds: 5_000_000) }
        inbox.observe(snap([agent(.done, at: NOW, last: Self.long)]), now: NOW)
        inbox.setAI(false)
        inbox.observe(snap([agent(.waiting, at: NOW + Self.m, last: Self.long + " (2)")]), now: NOW + Self.m)
        inbox.setAI(true) // the backfill
        await settle(inbox)
        #expect(writer.briefCount == 2 && row(inbox)?.brief?.at == NOW + Self.m)
    }

    @Test func theBriefAnswerIsReadTolerantlyWhereItIsSafe() throws {
        let claude = { (o: [String: Any]) in
            try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [
                ["type": "text", "text": String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self)]]])
        }
        let ok: [String: Any] = ["about": "Fix the cart.", "status": "Done.", "ask": "Merge it?", "optional": false, "effort": "quick",
                                 "minutes": 1, "unblocks": "", "stale": false]
        func parse(_ change: (inout [String: Any]) -> Void) throws -> InboxBrief {
            var o = ok; change(&o)
            return try ClaudeWriter.parseBrief(claude(o), model: "m").brief
        }
        // Accepted: an empty ask, minutes as a numeric string, effort in any letter case.
        #expect(try parse { $0["ask"] = "" }.ask == "")
        #expect(try parse { $0["minutes"] = " 12 " }.minutes == 12)
        #expect(try parse { $0["effort"] = "Decide" }.effort == .decide)
        #expect(try parse { $0["effort"] = "QUICK" }.effort == .quick)
        // Still rejected: a missing about or status, a non-boolean optional or stale, an unknown effort, minutes not a number.
        for change: (inout [String: Any]) -> Void in [
            { $0["about"] = nil }, { $0["status"] = nil }, { $0["ask"] = nil }, { $0["optional"] = "false" }, { $0["stale"] = "yes" },
            { $0["effort"] = "huge" }, { $0["minutes"] = "soon" },
        ] {
            #expect(throws: InboxAIError.self) { try parse(change) }
        }
    }

    @Test func theRequestBodies() throws {
        let i = InboxAIInput(message: "m", earlier: ["e"], project: "p")
        let jb = JevClassifier.body(i)
        #expect(jb["model"] as? String == "jev-1.14.0" && (jb["state"] as? [String: Any])?.keys.sorted() == ["earlier", "message", "project"])
        let q = jb["questions"] as? [String: [String: Any]]
        #expect((q?["state"]?["criteria"] as? [String: String])?.keys.sorted() == ["action", "blocked", "decision", "finished", "plan", "question"])
        #expect(q?["goAhead"]?["type"] as? String == "noul")
        // Structured output: every field required, nothing else; no thinking, temperature or prefill; effort by model.
        func check(_ body: [String: Any], model: String, effort: String, fields: [String]) {
            #expect(body["model"] as? String == model && body["thinking"] == nil && body["temperature"] == nil)
            let messages = body["messages"] as? [[String: Any]]
            #expect(messages?.count == 1 && messages?.first?["role"] as? String == "user")
            let oc = body["output_config"] as? [String: Any], schema = (oc?["format"] as? [String: Any])?["schema"] as? [String: Any]
            #expect(oc?["effort"] as? String == effort && (oc?["format"] as? [String: Any])?["type"] as? String == "json_schema")
            #expect(schema?["additionalProperties"] as? Bool == false && schema?["required"] as? [String] == fields
                && (schema?["properties"] as? [String: Any])?.keys.sorted() == fields)
        }
        let first = InboxBriefInput(project: "Shop", title: "Cart", transcript: [InboxLine(agent: false, text: "Fix it"), InboxLine(agent: true, text: "On it.")], message: "Done?")
        let fb = ClaudeWriter.briefBody(first, model: "claude-haiku-5-5")
        check(fb, model: "claude-haiku-5-5", effort: "low", fields: ["about", "ask", "effort", "minutes", "optional", "stale", "status", "unblocks"])
        #expect(fb["max_tokens"] as? Int == 4000)
        let fc = ((fb["messages"] as? [[String: Any]])?.first?["content"] as? String) ?? ""
        #expect(fc.contains("Project: Shop\nConversation: Cart") && fc.contains("<person>\nFix it\n</person>\n<agent>\nOn it.\n</agent>") && fc.hasSuffix("<message>\nDone?\n</message>"))
        #expect(!fc.contains("<previous_brief>") && !(fb["system"] as? String ?? "").contains("previous brief"))
        var upd = first; upd.transcript = []; upd.previous = InboxBrief(about: "A", status: "S", ask: "K"); upd.prompt = "Go on"; upd.earlier = ["e2", "e1"]
        let ub = ClaudeWriter.briefBody(upd, model: "claude-sonnet-5-5")
        check(ub, model: "claude-sonnet-5-5", effort: "medium", fields: ["about", "ask", "effort", "minutes", "optional", "stale", "status", "unblocks"])
        let uc = ((ub["messages"] as? [[String: Any]])?.first?["content"] as? String) ?? ""
        #expect(uc.contains("<previous_brief>\n{\"about\":\"A\"") && uc.contains("<agent>\ne1\n</agent>\n<agent>\ne2\n</agent>") && uc.contains("<prompt>\nGo on\n</prompt>"))
        #expect((ub["system"] as? String ?? "").contains("previous brief"))
        let pb = ClaudeWriter.planBody([InboxPlanItem(id: "r1", project: "Shop", hours: 1.26, brief: InboxBrief(about: "A", status: "S", ask: "K")),
                                        InboxPlanItem(id: "r2", project: "Bot", hours: 0, brief: nil, title: "T", message: "M")], model: "claude-haiku-5-5")
        check(pb, model: "claude-haiku-5-5", effort: "low", fields: ["order"])
        let items = (((pb["output_config"] as? [String: Any])?["format"] as? [String: Any])?["schema"] as? [String: Any]).flatMap { ($0["properties"] as? [String: Any])?["order"] as? [String: Any] }?["items"] as? [String: Any]
        #expect(items?["required"] as? [String] == ["group", "id", "reason"] && items?["additionalProperties"] as? Bool == false)
        let pc = ((pb["messages"] as? [[String: Any]])?.first?["content"] as? String) ?? ""
        #expect(pc.contains("\"hours\":1.3") && pc.contains("\"ask\":\"K\"") && pc.contains("\"message\":\"M\"") && pc.contains("\"id\":\"r2\""))
    }
}
