import Foundation
import Testing
@testable import AgentBoardCore

/// Selection, rename and orphan-reply rules (moved from the Mac app's BoardStore in 0.10.5), and the localization hook.
@Suite struct BoardStateTests {
    func snap() -> BoardSnapshot {
        var s = BoardSnapshot()
        s.workspaces = [
            BoardWorkspace(id: "w1", project: "k", repo: "shop", name: "main", agents: [BoardAgent(id: "a1", orcaSessionId: "s1", title: "One")]),
            BoardWorkspace(id: "w2", project: "k", repo: "shop", name: "feat", agents: [BoardAgent(id: "a2", title: "Two")]),
        ]
        return s
    }

    @Test func findingAgents() {
        let s = snap()
        #expect(findAgent(id: "a2", in: s)?.1.id == "w2")
        #expect(findAgent(orcaSession: "orca_session_id:s1", in: s)?.0.id == "a1")
        #expect(findAgent(orcaSession: "s1", in: s)?.0.id == "a1")
        #expect(findAgent(switcherKey: "agent:a1", in: s)?.0.id == "a1")
        #expect(findAgent(id: "nope", in: s) == nil)
        let fam = family(s.workspaces)
        #expect(selectedCard(.card(agent: "a1", ws: "w1"), fam)?.0.id == "a1")
        #expect(selectedCard(.card(agent: "a1", ws: "w2"), fam) == nil)
        #expect(selectedCard(.group("k"), fam) == nil && selectedCard(nil, fam) == nil)
    }

    @Test func collapseAndExpand() {
        let stops: [NavStop] = [.group("g"), .card(agent: "a1", ws: "w1"), .group("h")]
        #expect(collapseOrExpand(.group("g"), stops: stops, open: false) == "g")
        #expect(collapseOrExpand(.group("g"), stops: stops, open: true) == "g")
        #expect(collapseOrExpand(.card(agent: "a1", ws: "w1"), stops: stops, open: false) == "g")
        #expect(collapseOrExpand(.card(agent: "a1", ws: "w1"), stops: stops, open: true) == nil, "→ on a card does nothing")
        #expect(collapseOrExpand(nil, stops: stops, open: false) == nil)
    }

    @Test func orphanRepliesKeepTextWhoseChatLeft() {
        let s = snap()
        let replies = ["a1": ReplyDraft(text: "still here"), "gone": ReplyDraft(text: "lost text"), "empty": ReplyDraft(text: "  ")]
        #expect(orphanReplies(replies, titles: [:], s, loaded: false).isEmpty)
        let o = orphanReplies(replies, titles: ["gone": "Old chat"], s, loaded: true)
        #expect(o == [OrphanReply(id: "gone", title: "Old chat", text: "lost text", error: nil)])
        #expect(orphanReplies(["x": ReplyDraft(text: "t")], titles: [:], s, loaded: true).first?.title == "(untitled)")
    }

    @Test func renameCommitAndPendingTitles() {
        let d = RenameDraft(agentId: "a1", text: "  New   name ")
        guard case .send(let req, let pending) = commitRename(d, sessionId: "s1", current: "One", now: NOW) else { Issue.record("expected send"); return }
        #expect(req.params == ["sessionId": "s1", "name": "New name"])
        #expect(pending == PendingTitle(title: "New name", until: NOW + PENDING_TITLE_MS))
        #expect(commitRename(RenameDraft(agentId: "a1", text: " \n "), sessionId: "s1", current: "One", now: NOW)
                == .refused(BoardToast("A chat name can't be empty", .warning)))
        #expect(commitRename(RenameDraft(agentId: "a1", text: "One"), sessionId: "s1", current: "One", now: NOW) == .unchanged)
        #expect(commitRename(RenameDraft(agentId: "a1", text: "X"), sessionId: nil, current: "One", now: NOW) == .unchanged)

        let ws = snap().workspaces
        let p = ["a1": PendingTitle(title: "New", until: NOW + 5_000), "a2": PendingTitle(title: "Two", until: NOW + 5_000),
                 "gone": PendingTitle(title: "x", until: NOW + 5_000), "old": PendingTitle(title: "x", until: NOW - 1)]
        #expect(livePendingTitles(p, ws, now: NOW).keys.sorted() == ["a1"], "a2's read has it; gone left; old expired")
    }

    @Test func renameTexts() {
        #expect(RenameFailure.notConnected.text == "Could not rename the chat: its machine is not connected over OrcaLink.")
        #expect(RenameFailure.notApplied.text == "Orca did not apply the new name. Try again.")
        #expect(RenameFailure.other("boom").text == "Could not rename the chat: boom")
        #expect(renameHelp(.available) == "Rename chat" && renameHelp(.notAChat) == "Rename chat")
        #expect(renameHelp(.needsPairing).contains("paired over OrcaLink") && renameHelp(.unsupported).contains("does not let"))
    }

    @Test func localizationHookTranslatesCoreStrings() {
        let key = "__agent_board_hook_check__ %d"
        let before = Localization.lookup
        // Every other key passes through unchanged, so suites running at the same time read English as always.
        Localization.lookup = { $0 == key ? "traduzido %d" : before($0) }
        defer { Localization.lookup = before }
        #expect(L(key, 3) == "traduzido 3")
        #expect(L("Needs you") == "Needs you")
    }
}
