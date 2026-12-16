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
        let judge = FakeJudge(answer: InboxJudgment(state: .question, waits: 0.9)), sum = FakeSummarizer(answer: InboxSummary(summary: "s", options: []))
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
        let judge = FakeJudge(answer: InboxJudgment(state: .decision, waits: 0.95))
        let sum = FakeSummarizer(answer: InboxSummary(summary: "Totals changed.\nRound per line or per order?", options: ["Per line", "Per order"]))
        let inbox = aiInbox(judge, sum)
        var notes: [PushNote] = []
        inbox.onNote = { notes.append($0) }
        inbox.observe(snap([agent(.done, at: NOW, last: "Earlier reply.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: Self.long)]), now: NOW + Self.m)
        await settle(inbox)
        let t = try #require(row(inbox)?.turns.first)
        #expect(t.state == .decision && t.waiting && t.summary == "Totals changed.\nRound per line or per order?" && t.options == ["Per line", "Per order"])
        // Moved into Waiting on you by the analysis: the phones are told.
        #expect(notes.count == 1 && notes.first?.inbox == "\(LOCAL_HOST)|s1")
        // Only the message, the earlier turn ends and the project leave the computer.
        #expect(judge.calls.inputs.first == InboxAIInput(message: Self.long, earlier: ["Earlier reply."], project: "Shop"))
    }

    @Test func shortMessagesAreNotSummarized() async {
        _ = testSetup
        let judge = FakeJudge(answer: InboxJudgment(state: .finished, waits: 0.05)), sum = FakeSummarizer(answer: InboxSummary(summary: "s", options: []))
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
        let judge = FakeJudge(answer: InboxJudgment(state: .finished, waits: 0.1))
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

    @Test func orcasFactsWinAndUnsureCountsAsWaiting() {
        let done = InboxTurn(id: "t", text: "x", at: 0, state: .finished, waiting: false)
        var failed = done; failed.state = .blocked; failed.waiting = true
        var prompt = done; prompt.state = .question; prompt.waiting = true; prompt.onPrompt = true
        // A failed turn stays blocked; a pending prompt stays waiting (Jev may call it a plan, never finished).
        #expect(decideTurn(failed, InboxJudgment(state: .finished, waits: 0.01)) == (.blocked, true))
        #expect(decideTurn(prompt, InboxJudgment(state: .plan, waits: 0.01)) == (.plan, true))
        #expect(decideTurn(prompt, InboxJudgment(state: .finished, waits: 0.01)) == (.question, true))
        // Otherwise Jev's state, waiting unless Jev clearly says no.
        #expect(decideTurn(done, InboxJudgment(state: .question, waits: 0.5)) == (.question, true))
        #expect(decideTurn(done, InboxJudgment(state: .finished, waits: InboxAI.notWaitingBelow)) == (.finished, true))
        #expect(decideTurn(done, InboxJudgment(state: .finished, waits: 0.1)) == (.finished, false))
    }

    @Test func theAPIsAnswersAreRead() throws {
        let jev = #"{"model":"jev-1.14.0","answers":{"state":{"type":"choice","choice":"plan","confidence":0.8,"probabilities":{"plan":0.9}},"waits":{"type":"noul","noul":0.72}},"usage":{"input_tokens":300,"output_tokens":2}}"#
        #expect(try JevClassifier.parse(Data(jev.utf8)) == InboxJudgment(state: .plan, waits: 0.72))
        #expect(throws: InboxAIError.self) { try JevClassifier.parse(Data(#"{"answers":{"state":{"choice":"maybe"}}}"#.utf8)) }
        let text = #"{"summary":"Line one\nLine two\nLine three","options":[" A ","A","B","","C","D","E"]}"#
        let haiku = try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": text]]])
        #expect(try HaikuSummarizer.parse(haiku) == InboxSummary(summary: "Line one\nLine two", options: ["A", "B", "C", "D"]))
        #expect(throws: InboxAIError.self) { try HaikuSummarizer.parse(Data(#"{"stop_reason":"max_tokens","content":[]}"#.utf8)) }
        // The requests: the pinned models, only the message, the earlier turn ends and the project.
        let i = InboxAIInput(message: "m", earlier: ["e"], project: "p")
        let jb = JevClassifier.body(i)
        #expect(jb["model"] as? String == "jev-1.14.0" && (jb["state"] as? [String: Any])?.keys.sorted() == ["earlier", "message", "project"])
        #expect(HaikuSummarizer.body(i)["model"] as? String == "claude-haiku-5-5")
        // Keys from the environment; each missing one is named.
        #expect(InboxAI.clients([:]).missing == ["TYPESAFE_API_KEY", "ANTHROPIC_API_KEY"])
        let both = InboxAI.clients(["TYPESAFE_API_KEY": "k", "ANTHROPIC_API_KEY": "k"])
        #expect(both.missing.isEmpty && both.classifier != nil && both.summarizer != nil)
    }
}
