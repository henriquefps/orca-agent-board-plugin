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

struct FakeSummarizer: InboxSummarizer {
    var answer: InboxSummary?
    let calls = AICalls()
    func summarize(_ i: InboxAIInput) async throws -> InboxSummary {
        calls.begin(i); defer { calls.end() }
        guard let answer else { throw InboxAIError(description: "timeout") }
        return answer
    }
}

/// Stage 2: the AI analysis behind the switch. No test calls the real APIs.
extension InboxTests {
    static let long = String(repeating: "I changed the cart totals and the rounding. ", count: 10) + "Should I round per line or per order?"

    func aiInbox(_ judge: FakeJudge?, _ sum: FakeSummarizer?) -> Inbox {
        let inbox = Inbox(store: nil)
        inbox.classifier = judge
        inbox.summarizer = sum
        inbox.clock = { NOW + 10 * Self.m }
        return inbox
    }

    func settle(_ inbox: Inbox) async {
        for _ in 0..<300 where inbox.aiRunning > 0 || !inbox.aiQueue.isEmpty { try? await Task.sleep(nanoseconds: 10_000_000) }
    }

    @Test func offSendsNothingAndNothingIsBackfilled() async {
        _ = testSetup
        let judge = FakeJudge(answer: InboxJudgment(state: .question, goAhead: 0.9)), sum = FakeSummarizer(answer: InboxSummary(summary: "s"))
        let inbox = aiInbox(judge, sum)
        // The first read fills the rows and is never analysed.
        inbox.observe(snap([agent(.done, at: NOW, last: Self.long)]), now: NOW)
        await settle(inbox)
        #expect(judge.calls.count == 0)
        // Off: a new turn end gets the states without AI and nothing is sent.
        inbox.setAI(false)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: Self.long + " (2)")]), now: NOW + Self.m)
        await settle(inbox)
        #expect(judge.calls.count == 0 && sum.calls.count == 0)
        #expect(row(inbox)?.turns.first?.state == .finished && row(inbox)?.turns.first?.summary == nil)
        // Back on: nothing earlier is analysed; the next turn end is, once.
        inbox.setAI(true)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: Self.long + " (2)")]), now: NOW + 2 * Self.m)
        await settle(inbox)
        #expect(judge.calls.count == 0)
        inbox.observe(snap([agent(.done, at: NOW + 3 * Self.m, last: Self.long + " (3)")]), now: NOW + 3 * Self.m)
        await settle(inbox)
        #expect(judge.calls.count == 1 && sum.calls.count == 1)
        #expect(inbox.todayCounts == (1, 0))
    }

    @Test func jevsStateAndHaikusSummaryLandOnTheTurn() async throws {
        _ = testSetup
        let judge = FakeJudge(answer: InboxJudgment(state: .decision, goAhead: 0.2))
        let sum = FakeSummarizer(answer: InboxSummary(summary: "You asked to fix the cart totals: it needs you to pick the rounding."))
        let inbox = aiInbox(judge, sum)
        var notes: [PushNote] = []
        inbox.onNote = { notes.append($0) }
        inbox.observe(snap([agent(.done, at: NOW, last: "Earlier reply.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: Self.long)]), now: NOW + Self.m)
        await settle(inbox)
        let t = try #require(row(inbox)?.turns.first)
        #expect(t.state == .decision && t.waiting && t.summary == "You asked to fix the cart totals: it needs you to pick the rounding." && t.goAhead == nil)
        // Moved into Waiting on you by the analysis: the phones are told.
        #expect(notes.count == 1 && notes.first?.inbox == "\(LOCAL_HOST)|s1")
        // The message, the earlier turn ends and the project leave the computer; Haiku also gets the title and the prompt.
        #expect(judge.calls.inputs.first == InboxAIInput(message: Self.long, earlier: ["Earlier reply."], project: "Shop", title: "Cart", prompt: "Fix the cart"))
    }

    @Test func shortMessagesAreNotSummarized() async {
        _ = testSetup
        let judge = FakeJudge(answer: InboxJudgment(state: .finished, goAhead: 0.05)), sum = FakeSummarizer(answer: InboxSummary(summary: "s"))
        let inbox = aiInbox(judge, sum)
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: String(repeating: "a", count: InboxAI.summarizeOver))]), now: NOW + Self.m)
        await settle(inbox)
        #expect(judge.calls.count == 1 && sum.calls.count == 0)
        #expect(row(inbox)?.turns.first?.waiting == false && row(inbox)?.turns.first?.summary == nil)
    }

    @Test func failuresLeaveTheStatesWithoutAI() async {
        _ = testSetup
        let inbox = aiInbox(FakeJudge(answer: nil), FakeSummarizer(answer: nil))
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: Self.long, outcome: "failure")]), now: NOW + Self.m)
        await settle(inbox)
        #expect(row(inbox)?.turns.first?.state == .blocked && row(inbox)?.turns.first?.waiting == true && row(inbox)?.turns.first?.summary == nil)
        #expect(inbox.todayCounts == (1, 2))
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

    @Test func aRowStoredWithAFinishedStateAndWaitingIsNotWaiting() throws {
        // Stored before one state decided the group: `waiting` and `options` in the file are read past.
        let old = #"{"id":"t","text":"x","at":0,"state":"finished","waiting":true,"whole":false,"onPrompt":false,"options":["A"]}"#
        let t = try JSONDecoder().decode(InboxTurn.self, from: Data(old.utf8))
        #expect(!t.waiting && t.goAhead == nil)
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
        let haiku = { (summary: String) in
            try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "thinking", "thinking": ""],
                ["type": "text", "text": String(decoding: try JSONSerialization.data(withJSONObject: ["summary": summary]), as: UTF8.self)]]])
        }
        // No cut per line: one line of plain text, whole up to the guard.
        let longLine = "Finished answering your question about the rounding of the cart totals. In short: per line. Details in the chat."
        #expect(try HaikuSummarizer.parse(haiku(longLine + "\n ")) == InboxSummary(summary: longLine))
        #expect(try HaikuSummarizer.parse(haiku("One.\nTwo.")) == InboxSummary(summary: "One. Two."))
        // Past the guard: cut at a word boundary.
        let cut = try HaikuSummarizer.parse(haiku(String(repeating: "word ", count: 120))).summary
        #expect(cut.count <= InboxAI.summaryMax && cut.hasSuffix("word…"))
        #expect(throws: InboxAIError.self) { try HaikuSummarizer.parse(haiku("  ")) }
        #expect(throws: InboxAIError.self) { try HaikuSummarizer.parse(Data(#"{"stop_reason":"max_tokens","content":[]}"#.utf8)) }
        // The requests: the pinned models; Jev gets the message, the earlier turn ends and the project; Haiku the message,
        // the project, the title and the prompt, each in its own place, and asks only for a summary.
        let i = InboxAIInput(message: "m", earlier: ["e"], project: "p", title: "Cart", prompt: "Fix it")
        let jb = JevClassifier.body(i)
        #expect(jb["model"] as? String == "jev-1.14.0" && (jb["state"] as? [String: Any])?.keys.sorted() == ["earlier", "message", "project"])
        let q = jb["questions"] as? [String: [String: Any]]
        #expect((q?["state"]?["criteria"] as? [String: String])?.keys.sorted() == ["action", "blocked", "decision", "finished", "plan", "question"])
        #expect(q?["goAhead"]?["type"] as? String == "noul" && q?["waits"] == nil)
        let hb = HaikuSummarizer.body(i)
        #expect(hb["model"] as? String == "claude-haiku-5-5")
        #expect(((hb["messages"] as? [[String: Any]])?.first?["content"] as? String)?.contains("Conversation: Cart\n\n<prompt>\nFix it\n</prompt>\n\n<message>\nm\n</message>") == true)
        let schema = ((hb["output_config"] as? [String: Any])?["format"] as? [String: Any])?["schema"] as? [String: Any]
        #expect(schema?["required"] as? [String] == ["summary"])
        // Keys from the environment; each missing one is named.
        #expect(InboxAI.clients([:]).missing == ["TYPESAFE_API_KEY", "ANTHROPIC_API_KEY"])
        let both = InboxAI.clients(["TYPESAFE_API_KEY": "k", "ANTHROPIC_API_KEY": "k"])
        #expect(both.missing.isEmpty && both.classifier != nil && both.summarizer != nil)
    }
}
