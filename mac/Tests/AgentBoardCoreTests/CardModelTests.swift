import Foundation
import Testing
@testable import AgentBoardCore

/// What a card shows (moved from the Mac app's AgentCard in 0.10.5).
@Suite struct CardModelTests {
    let a = BoardAgent(id: "a", kind: .terminal, agent: "claude", state: .waiting, title: nil, prompt: "Do it", last: "Done?",
                       subagents: 2, updatedAt: NOW - 5 * MIN)
    func snap(_ w: BoardWorkspace) -> BoardSnapshot { var s = BoardSnapshot(); s.projects = ["k": "Shop"]; s.workspaces = [w]; return s }

    @Test func listCardShowsEverything() {
        let w = BoardWorkspace(id: "w", project: "k", repo: "shop", name: "feat", prs: [BoardPr(number: 1, url: "u")], agents: [a])
        let s = snap(w)
        let m = cardModel(a, w, s, family(s.workspaces), hidden: [], grouped: false, title: nil, now: NOW)
        #expect(m.title == "Do it" && m.strong && m.status == .waiting && m.statusLabel == cardStatus(a, w).label)
        #expect(m.time == "5m" && m.message == "Done?")
        #expect(m.projectLine == "Shop / feat" && m.showHost && m.showPrs && m.whereRow)
        #expect(m.tail == "claude · 2 subagents · terminal")
        #expect(m.children == nil && m.parent == nil && m.fork == nil && !m.homeChat && !m.forked)
    }

    @Test func groupedAndHiddenElements() {
        let w = BoardWorkspace(id: "w", project: "k", repo: "shop", name: "feat", agents: [a])
        let s = snap(w)
        let g = cardModel(a, w, s, family(s.workspaces), hidden: [], grouped: true, title: "Saved", now: NOW)
        #expect(g.title == "Saved" && g.projectLine == nil && !g.showHost && !g.showPrs && !g.whereRow)
        let h = cardModel(a, w, s, family(s.workspaces), hidden: Set(CardElement.allCases), grouped: false, title: nil, now: NOW)
        #expect(h.time == nil && h.message == nil && h.tail == nil && !h.showStatus && !h.whereRow)
    }

    @Test func untitledFloatingAndBotHome() {
        let bare = BoardAgent(id: "b", home: true)
        var w = BoardWorkspace(id: "f", floating: true, agents: [bare])
        var s = snap(w)
        let m = cardModel(bare, w, s, family(s.workspaces), hidden: [], grouped: false, title: nil, now: NOW)
        #expect(m.title == "(untitled)" && m.projectLine == "Floating workspace" && !m.homeChat)
        w = BoardWorkspace(id: "bot", project: BOTS_PROJECT, bot: "Helper", agents: [bare]); s = snap(w)
        #expect(cardModel(bare, w, s, family(s.workspaces), hidden: [], grouped: true, title: nil, now: NOW).homeChat)
    }
}
