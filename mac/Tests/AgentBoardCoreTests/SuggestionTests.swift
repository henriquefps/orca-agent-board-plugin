import Foundation
import Testing
@testable import AgentBoardCore

private let T0: Int64 = 1_800_000_000_000
private let M: Int64 = 60_000

private func chat(_ id: String, _ state: AgentState = .done, at: Int64 = T0 - M, unread: Bool = false, kind: AgentKind = .chat,
                  session: String? = "", outcome: String? = nil) -> BoardAgent {
    BoardAgent(id: "w|\(id)", orcaSessionId: session == "" ? "s-\(id)" : session, kind: kind, agent: "claude", state: state,
               outcome: outcome, title: id, updatedAt: at, unread: unread)
}

private func ws(_ id: String, host: String = "Local", _ agents: [BoardAgent], stale: Int64? = nil) -> BoardWorkspace {
    BoardWorkspace(id: "\(host)|\(id)", host: host, name: id, agents: agents, staleSince: stale)
}

private func visible(_ ws: [BoardWorkspace]) -> [VisibleWorkspace] {
    var s = BoardSnapshot(); s.workspaces = ws; s.hosts = Array(Set(ws.map(\.host))).sorted()
    var f = Filters(); f.hideIdle = false; f.hideChildren = false
    return visibleWorkspaces(s, family(ws), BoardQuery(filters: f, now: T0))
}

@Suite struct SuggestionPolicyTests {
    @Test func whichChatsAreWorthAReader() {
        let w = ws("a", [])
        #expect(suggestionWorth(chat("run", .working, at: T0 - 600 * M), w, now: T0), "a working chat, however long it runs")
        #expect(suggestionWorth(chat("ask", .waiting), w, now: T0))
        #expect(suggestionWorth(chat("blk", .blocked), w, now: T0))
        #expect(!suggestionWorth(chat("ask", .waiting, at: T0 - 11 * M), w, now: T0), "idle for more than 10 minutes")
        #expect(suggestionWorth(chat("new", unread: true), w, now: T0), "done and unread")
        #expect(!suggestionWorth(chat("old", at: T0 - 30 * M, unread: true), w, now: T0))
        #expect(!suggestionWorth(chat("read"), w, now: T0), "read: no reader")
        #expect(!suggestionWorth(chat("fail", unread: true, outcome: "failure"), w, now: T0))
        #expect(!suggestionWorth(chat("term", .working, kind: .terminal), w, now: T0), "terminals never")
        #expect(!suggestionWorth(chat("nosid", .working, session: nil), w, now: T0))
        #expect(!suggestionWorth(chat("run", .working), ws("a", [], stale: T0 - M), now: T0), "a host's stale cards")
    }

    @Test func alwaysOnWithoutAWindowRule() {
        // 0.9.1: no setting and no visibility input; the chats alone decide, within the cap.
        let v = visible([ws("a", [chat("run", .working), chat("old", at: T0 - 60 * M)])])
        #expect(suggestionTargets(v, capable: ["Local"], now: T0) == [SuggestionTarget(host: "Local", sessionId: "s-run")])
        #expect(suggestionTargets(v, capable: [], now: T0).isEmpty, "no capable host: no reader")
        #expect(suggestionTargets(v, capable: ["Local"], now: T0, cap: 0).isEmpty)
    }

    @Test func onlyCapableHosts() {
        let v = visible([ws("a", [chat("l", .working)]), ws("b", host: "Winboat", [chat("w", .working)])])
        let t = suggestionTargets(v, capable: ["Local"], now: T0)
        #expect(t == [SuggestionTarget(host: "Local", sessionId: "s-l")])
    }

    @Test func cappedNewestFirstAndOpenFieldsFirst() {
        let agents = (0..<20).map { chat("c\($0)", .working, at: T0 - Int64($0) * M) }
        let v = visible(agents.map { ws($0.title!, [$0]) })
        let t = suggestionTargets(v, capable: ["Local"], now: T0)
        #expect(t.count == SUGGESTION_SUBSCRIPTION_CAP)
        #expect(t.map(\.sessionId) == (0..<12).map { "s-c\($0)" })
        let pinned = suggestionTargets(v, capable: ["Local"], pinned: ["w|c19"], now: T0, cap: 3)
        #expect(pinned.map(\.sessionId) == ["s-c19", "s-c0", "s-c1"])
    }

    @Test func anOpenFieldKeepsAReadChatWatched() {
        let a = chat("read", at: T0 - 60 * M)
        let v = visible([ws("a", [a])])
        #expect(suggestionTargets(v, capable: ["Local"], now: T0).isEmpty)
        #expect(suggestionTargets(v, capable: ["Local"], pinned: [a.id], now: T0).count == 1)
    }

    @Test func filtersAndHostPickerHideChats() {
        let w1 = ws("a", [chat("x", .working)]), w2 = ws("b", host: "CachyOS", [chat("y", .working)])
        var s = BoardSnapshot(); s.workspaces = [w1, w2]; s.hosts = ["Local", "CachyOS"]
        var f = Filters(); f.hideIdle = false
        let onlyCachy = visibleWorkspaces(s, family(s.workspaces), BoardQuery(host: "CachyOS", filters: f, now: T0))
        #expect(suggestionTargets(onlyCachy, capable: ["Local", "CachyOS"], now: T0).map(\.sessionId) == ["s-y"])
        f.unread = true
        let unreadOnly = visibleWorkspaces(s, family(s.workspaces), BoardQuery(filters: f, now: T0))
        #expect(suggestionTargets(unreadOnly, capable: ["Local", "CachyOS"], now: T0).isEmpty)
    }

    @Test func sessionIdsLoseThePrefix() {
        #expect(bareSessionId("orca_session_id:abc") == "abc")
        #expect(bareSessionId(" abc ") == "abc")
        let v = visible([ws("a", [chat("p", .working, session: "orca_session_id:xyz")])])
        #expect(suggestionTargets(v, capable: ["Local"], now: T0).map(\.sessionId) == ["xyz"])
    }
}

@Suite struct SuggestionBookTests {
    @Test func setClearAndNewTurn() {
        var b = SuggestionBook()
        let r1 = b.apply("s1", .set(id: "a", text: "  Merge it  "), now: 10)
        #expect(r1)
        #expect(b.suggestion("s1") == PromptSuggestion(id: "a", text: "Merge it", receivedAt: 10))
        #expect(b.suggestion("orca_session_id:s1")?.id == "a")
        let r2 = b.apply("s1", .set(id: "a", text: "Merge it"), now: 20)
        #expect(!r2, "the same suggestion again is no change")
        #expect(b.suggestion("s1")?.receivedAt == 10)
        let r3 = b.apply("s1", .unchanged, working: false, now: 30)
        #expect(!r3)
        let r4 = b.apply("s1", .unchanged, working: true, now: 40)
        #expect(r4, "a new turn drops it")
        #expect(b.suggestion("s1") == nil)
        b.apply("s1", .set(id: "b", text: "Ship it"), now: 50)
        let r5 = b.apply("s1", .cleared, now: 60)
        #expect(r5)
        #expect(b.suggestion("s1") == nil)
        let r6 = b.apply("s1", .set(id: "c", text: "   "), now: 70)
        #expect(!r6, "blank text is none")
    }

    @Test func aFrameWithTheSuggestionAndWorkingFalseKeepsIt() {
        var b = SuggestionBook()
        b.apply("s1", .set(id: "a", text: "x"), working: false, now: 1)
        #expect(b.suggestion("s1") != nil)
        b.apply("s1", .set(id: "b", text: "y"), working: true, now: 2)
        #expect(b.suggestion("s1")?.id == "b", "a frame that sets one is trusted over its working flag")
    }

    @Test func keepDropsEndedSubscriptions() {
        var b = SuggestionBook()
        b.apply("s1", .set(id: "a", text: "x"), now: 1)
        b.apply("s2", .set(id: "b", text: "y"), now: 1)
        let r7 = b.keep(["s1"])
        #expect(r7)
        #expect(b.bySession.keys.sorted() == ["s1"])
        let r8 = b.keep(["s1"])
        #expect(!r8)
    }

    @Test func aBoardReadAfterTheSuggestionThatShowsTheChatWorkingDropsIt() {
        var b = SuggestionBook()
        b.apply("s-run", .set(id: "a", text: "x"), now: 1_000)
        let w = ws("a", [chat("run", .working)])
        let r9 = b.dropWorking([w], readStartedAt: 900)
        #expect(!r9, "a read that began before the suggestion came may show the old turn")
        #expect(b.suggestion("s-run") != nil)
        let r10 = b.dropWorking([w], readStartedAt: 1_100)
        #expect(r10)
        #expect(b.suggestion("s-run") == nil)
    }

    @Test func aSendDropsIt() {
        var b = SuggestionBook()
        b.apply("s1", .set(id: "a", text: "x"), now: 1)
        let r = b.drop("orca_session_id:s1")
        #expect(r)
        #expect(b.suggestion("s1") == nil)
        let again = b.drop("s1")
        #expect(!again)
    }

    @Test func noneShowsForAChatThatWorksOrWaitsOnAPrompt() {
        var b = SuggestionBook()
        for id in ["d", "run", "ask", "blk"] { b.apply("s-\(id)", .set(id: id, text: "x"), now: 1) }
        #expect(b.suggestion(for: chat("d"))?.id == "d")
        #expect(b.suggestion(for: chat("run", .working)) == nil)
        #expect(b.suggestion(for: chat("ask", .waiting)) == nil)
        #expect(b.suggestion(for: chat("blk", .blocked)) == nil)
        #expect(b.suggestion("s-ask") != nil, "kept: the guard only hides it")
    }

    @Test func whereTheCardShowsIt() {
        let s = PromptSuggestion(id: "a", text: "x", receivedAt: 0)
        let w = ws("a", [])
        #expect(showsSuggestionLine(chat("d", unread: true), w, suggestion: s, replyOpen: false))
        #expect(!showsSuggestionLine(chat("d"), w, suggestion: nil, replyOpen: false))
        #expect(!showsSuggestionLine(chat("d"), w, suggestion: s, replyOpen: true), "the open field shows it as ghost text")
        #expect(!showsSuggestionLine(chat("ask", .waiting), w, suggestion: s, replyOpen: false), "needs you keeps Answer in Orca")
        #expect(!showsSuggestionLine(chat("t", kind: .terminal), w, suggestion: s, replyOpen: false))
        #expect(!showsSuggestionLine(chat("d"), ws("a", [], stale: 1), suggestion: s, replyOpen: false))
    }

    @Test func logsKeepOnlyTwoWords() {
        let r = redactedSuggestion("Rotate the production signing keys tonight")
        #expect(r == "“Rotate the …” (42 chars)")
        #expect(!r.contains("production"))
    }
}

@Suite struct SuggestionReplyFieldTests {
    let s1 = PromptSuggestion(id: "a", text: "Merge it", receivedAt: 0)
    let s2 = PromptSuggestion(id: "b", text: "Ship it", receivedAt: 1)

    @Test func ghostOnlyInAnEmptyEditableField() {
        var d = ReplyDraft()
        #expect(d.ghost(s1) == "Merge it")
        #expect(d.ghost(nil) == nil)
        d.text = "n"
        #expect(d.ghost(s1) == nil)
        d.text = ""
        d.pendingRetry = PendingRetry(requestId: "r", text: "t")
        #expect(d.ghost(s1) == nil)
        let r11 = d.acceptGhost(s1)
        #expect(!r11)
    }

    @Test func tabTakesItAndNothingIsSent() {
        var d = ReplyDraft()
        let r12 = d.acceptGhost(s1)
        #expect(r12)
        #expect(d.text == "Merge it")
        #expect(d.seed == SuggestionSeed(id: "a", text: "Merge it"))
        #expect(!d.sending)
        #expect(d.canSend)
        #expect(d.request(ref: "orca_session_id:x", env: "local")?.args == ["agent", "send", "--id=orca_session_id:x", "--text=Merge it"],
                "the same send as a typed reply: no --now")
    }

    @Test func aStaleSuggestionIsNeverSent() {
        var d = ReplyDraft(prefill: s1)
        #expect(d.text == "Merge it" && !d.outdated)
        d.suggestionChanged(s1)
        #expect(!d.outdated, "the same suggestion is still current")
        d.suggestionChanged(nil)
        #expect(d.outdated)
        #expect(!d.canSend)
        #expect(d.request(ref: "r", env: "local") == nil)
        d.suggestionChanged(s1)
        #expect(d.outdated, "once outdated it stays so")
        d.text = "Merge it, please"
        #expect(!d.outdated && d.canSend, "edited text is the person's own")
    }

    @Test func aNewSuggestionOutdatesTheOldSeed() {
        var d = ReplyDraft()
        d.acceptGhost(s1)
        d.suggestionChanged(s2)
        #expect(d.outdated)
        d.text = ""
        #expect(d.ghost(s2) == "Ship it", "cleared, the field offers the current one")
        d.acceptGhost(s2)
        #expect(!d.outdated && d.canSend)
    }

    @Test func aTypedReplyIsNeverOutdated() {
        var d = ReplyDraft(text: "my own words")
        d.suggestionChanged(nil)
        #expect(!d.outdated && d.canSend)
    }

    @Test func demoSuggestionsExist() {
        let b = demoSuggestions(now: 0)
        #expect(b.suggestion("c-filters")?.text == "Merge it, then start on the sort order")
        #expect(b.bySession.count == 5)
    }
}
