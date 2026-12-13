import Foundation
import Testing
@testable import AgentBoardCore

/// A scripted send route: answers in order, records what it was asked.
final class FakeSender: ReplySending, @unchecked Sendable {
    var sends: [SendResult]
    var waits: [WaitResult?]
    var sent: [[String]] = []
    var waited = 0
    init(sends: [SendResult], waits: [WaitResult?] = []) { self.sends = sends; self.waits = waits }
    func send(_ args: [String], to a: BoardAgent) async -> SendResult { sent.append(args); return sends.isEmpty ? .failed("none") : sends.removeFirst() }
    func wait(_ args: [String], timeout: Int) async -> WaitResult? { waited += 1; return waits.isEmpty ? nil : waits.removeFirst() }
    var follows: Bool { true }
}

@MainActor @Suite struct ReplyControllerTests {
    let w = BoardWorkspace(id: "Mac|w", host: "Mac", env: "env-1", selector: "id:w", agents: [])
    let a = { var x = BoardAgent(id: "Mac|w|s1", orcaSessionId: "s1", kind: .chat, state: .done, unread: true); x.title = "Fix it"; return x }()

    func settle() async { for _ in 0..<20 { await Task.yield() } }

    @Test func openTypeSendAndMark() async {
        let fake = FakeSender(sends: [.accepted(requestId: "", queued: false)])
        var changes = 0
        let c = ReplyController(sender: { fake }, onChange: { changes += 1 }, clock: { 1_000 })
        #expect(c.open(a, current: nil))
        #expect(c.focus?.id == a.id && c.focus?.selectAll == false)
        #expect(await c.send(a, in: w) == nil, "nothing typed: nothing sent")
        c.setText(a.id, "  ship it \n")
        #expect(await c.send(a, in: w) == .accepted(requestId: "", queued: false))
        #expect(fake.sent == [["agent", "send", "--id=orca_session_id:s1", "--text=ship it", "--environment", "env-1"]])
        #expect(c.drafts[a.id] == nil && c.focus == nil)
        #expect(c.mark(a.id, now: 2_000)?.queued == false)
        #expect(c.mark(a.id, now: 1_000 + REPLY_SENT_MS) == nil, "Sent shows briefly")
        #expect(changes > 0)
    }

    @Test func terminalsTakeNoReply() {
        let c = ReplyController(sender: { nil })
        var t = a; t.kind = AgentKind.terminal
        #expect(!c.open(t, current: nil) && c.drafts.isEmpty)
    }

    @Test func prefillOnlyWhileCurrentAndTabTakesTheGhost() {
        let c = ReplyController(sender: { nil })
        let s = PromptSuggestion(id: "p1", text: "Yes, go ahead", receivedAt: 0)
        let other = PromptSuggestion(id: "p2", text: "No", receivedAt: 0)
        c.open(a, prefill: s, current: other)
        #expect(c.drafts[a.id]?.text == "", "a stale prefill is not taken")
        c.cancel(a.id)
        c.open(a, prefill: s, current: s)
        #expect(c.drafts[a.id]?.text == "Yes, go ahead" && c.focus?.selectAll == true && c.textRevs[a.id] == 1)
        c.cancel(a.id)
        c.open(a, current: s)
        #expect(c.drafts[a.id]?.ghost(s) == "Yes, go ahead")
        #expect(c.acceptGhost(a.id, current: s) && c.drafts[a.id]?.text == "Yes, go ahead" && c.textRevs[a.id] == 2)
        #expect(!c.acceptGhost(a.id, current: s), "no ghost once there is text")
        // The chat moved on: the untouched suggestion is outdated and never sent.
        var snap = BoardSnapshot(); var ws = w; ws.agents = [a]; snap.workspaces = [ws]
        c.suggestionsChanged(snap) { _ in other }
        #expect(c.drafts[a.id]?.outdated == true && c.drafts[a.id]?.canSend == false)
    }

    @Test func failureKeepsTextAndRefusalPutsItBack() async {
        let fake = FakeSender(sends: [.failed("nope"), .accepted(requestId: "r1", queued: true)], waits: [.refused])
        let c = ReplyController(sender: { fake }, clock: { 1_000 })
        c.open(a, current: nil)
        c.setText(a.id, "hello")
        await c.send(a, in: w)
        #expect(c.drafts[a.id]?.text == "hello" && c.drafts[a.id]?.error == "nope")
        await c.send(a, in: w)
        #expect(c.drafts[a.id] == nil && c.mark(a.id, now: 2_000)?.queued == true)
        await settle()
        #expect(fake.waited == 1)
        #expect(c.drafts[a.id]?.text == "hello" && c.drafts[a.id]?.error == "The chat refused the message: it never reached the agent.")
        #expect(c.marks[a.id] == nil)
    }

    @Test func noCliFails() async {
        let c = ReplyController(sender: { nil })
        c.open(a, current: nil); c.setText(a.id, "x")
        #expect(await c.send(a, in: w) == .failed("Orca CLI not found"))
        #expect(c.drafts[a.id]?.text == "x")
    }

    @Test func orphansKeepTheirText() {
        let c = ReplyController(sender: { nil })
        c.open(a, current: nil); c.setText(a.id, "draft")
        #expect(c.orphans(BoardSnapshot(), loaded: true).map(\.title) == ["Fix it"])
    }
}

@MainActor @Suite struct CloseMergedControllerTests {
    let base = fixtureSnapshot()

    func make(_ snap: BoardSnapshot, dirty: [String: DirtyState]? = nil, removed: @escaping (BoardWorkspace) -> CloseOutcome = { _ in .closed })
        -> (CloseMergedController, () -> [String], () -> [BoardToast]) {
        var gone: [String] = []
        var toasts: [BoardToast] = []
        let cache = demoPrStatuses()
        let c = CloseMergedController(demo: false, snapshot: { snap }, status: { cache.status($0) }, refresh: {},
                                      remove: { w in gone.append(w.name); return removed(w) }, say: { toasts.append($0) })
        let d = dirty ?? demoDirtyStates(snap)
        c.check = { ws in d.filter { k, _ in ws.contains { $0.id == k } } }
        return (c, { gone }, { toasts })
    }

    @Test func openListsRowsAndConfirmRemovesOnlyCheckedEligibleOnes() async {
        let (c, gone, toasts) = make(base)
        #expect(await c.open())
        let rows = c.sheet!.rows
        #expect(rows.filter(\.eligible).count == 3 && rows.contains { !$0.eligible })
        let eligible = rows.filter(\.eligible).map(\.id)
        let blocked = rows.first { !$0.eligible }!.id
        await c.confirm([eligible[0], blocked])
        #expect(gone() == [rows[0].ws.name], "the blocked one is skipped, nothing else is touched")
        #expect(c.run?.finished == true && c.run?.outcomes[eligible[0]] == .closed)
        if case .skipped = c.run?.outcomes[blocked] {} else { Issue.record("blocked row not skipped") }
        #expect(toasts().last?.tone == .warning && toasts().last?.text == "1 worktree closed · 1 skipped")
        c.dismiss()
        #expect(c.sheet == nil && c.run == nil)
    }

    @Test func dirtyAtConfirmTimeIsSkipped() async {
        let (c, gone, _) = make(base)
        await c.open()
        let id = c.sheet!.rows.first(where: \.eligible)!.id
        c.check = { _ in [id: .dirty(2)] }
        await c.confirm([id])
        #expect(gone().isEmpty && c.run?.outcomes[id] == .skipped("2 uncommitted changes now"))
    }

    @Test func singleAndNothingToClose() async {
        let (c, _, toasts) = make(base)
        let one = base.workspaces.first { $0.name == "promo-banner" }!.id
        #expect(await c.open(only: one) && c.sheet?.single == true && c.sheet?.rows.map(\.id) == [one])
        let (empty, _, t2) = make(BoardSnapshot())
        #expect(!(await empty.open()) && empty.sheet == nil)
        #expect(t2().map(\.text) == ["No merged worktree to close."])
        _ = toasts
    }
}
