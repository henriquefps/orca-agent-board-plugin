import Foundation
import Testing
@testable import AgentBoardCore

/// What the board says (moved from the Mac app's views in 0.10.5): pills, counts, empty states, tray, notifications,
/// the switcher's actions.
@Suite struct BoardTextTests {
    @Test func pillsPerView() {
        var f = Filters(); f.main = true; f.recentDays = 3
        let c = FilterCounts()
        let list = boardPills(view: .list, filters: f, counts: c, runs: RunsFilterCounts(), staleNote: "stale")
        #expect(list.status.map(\.key) == [.needsMe, .running, .unread])
        #expect(list.scope.map(\.key) == [.main, .recent, .hideChildren, .hideIdle])
        #expect(list.status[0].detail == "stale" && list.scope[0].on && list.scope[2].slashed)
        #expect(boardPills(view: .projects, filters: f, counts: c, runs: RunsFilterCounts(), staleNote: nil).scope.map(\.key) == [.main, .recent, .hideIdle])
        var rc = RunsFilterCounts(); rc.review = 2
        let runs = boardPills(view: .runs, filters: f, counts: c, runs: rc, staleNote: "stale")
        #expect(runs.status.map(\.key) == [.needsMe, .running, .review] && runs.status[2].count == 2 && runs.status[0].detail == nil)
        #expect(runs.scope.map(\.key) == [.recent])
        let recent = recentPill(f)
        #expect(recent.label == "Recent: last 3 days" && recent.text == "3d" && recent.count == nil)
        #expect(recentPeriodLabel(1) == "1 day")
    }

    @Test func pillCountsComeFromTheBoard() {
        let s = fixtureSnapshot(), fam = family(s.workspaces)
        let q = BoardQuery(now: NOW)
        let counts = filterCounts(s, fam, q)
        let row = boardPills(view: .list, filters: Filters(), counts: counts, runs: RunsFilterCounts(), staleNote: nil)
        #expect(row.status.map(\.count) == [counts.needsMe, counts.running, counts.unread])
        #expect(row.all.count == 7)
    }

    @Test func countRowAndUpdated() {
        let s = fixtureSnapshot(), fam = family(s.workspaces)
        let content = boardContent(s, fam, BoardQuery(now: NOW), pinBots: false)
        let agents = content.visible.reduce(0) { $0 + $1.agents.count }
        #expect(boardCountText(content) == "\(agents) agents · \(content.visible.count) workspaces")
        #expect(runsCountText(1, 1) == "1 Run · 1 task" && runsCountText(2, 8) == "2 Runs · 8 tasks")
        #expect(updatedText(loaded: false, refreshing: true, at: 0, now: NOW) == "loading…")
        #expect(updatedText(loaded: false, refreshing: false, at: 0, now: NOW) == "")
        #expect(updatedText(loaded: true, refreshing: true, at: NOW - 2 * MIN, now: NOW) == "updated 2m")
        #expect(runsUpdatedText(loaded: false, at: 0, now: NOW) == "loading…")
    }

    @Test func emptyStates() {
        let s = fixtureSnapshot()
        let empty = BoardContent()
        #expect(boardEmptyState(s, content: empty, loaded: false, profileName: nil, scope: nil) == nil)
        #expect(boardEmptyState(BoardSnapshot(), content: empty, loaded: true, profileName: nil, scope: nil) == .plain("Nothing to show yet."))
        #expect(boardEmptyState(s, content: empty, loaded: true, profileName: nil, scope: nil) == .plain("Nothing matches these filters."))
        #expect(boardEmptyState(s, content: empty, loaded: true, profileName: "Work", scope: ["nothing"]) == .profile("No projects in Work yet"))
        let member = profileMemberKey(s.workspaces[0])
        #expect(boardEmptyState(s, content: empty, loaded: true, profileName: "Work", scope: [member]) == .profile("Nothing in Work matches these filters."))
        let full = boardContent(s, family(s.workspaces), BoardQuery(now: NOW), pinBots: false)
        #expect(boardEmptyState(s, content: full, loaded: true, profileName: nil, scope: nil) == nil)

        let none = RunsContent()
        #expect(runsEmptyState(none, s, loaded: false, profileName: nil, scope: nil, searching: false, filters: Filters(), days: 7) == .plain("Reading Runs…"))
        #expect(runsEmptyState(none, s, loaded: true, profileName: nil, scope: nil, searching: false, filters: Filters(), days: 7) == .plain("No Runs in the last 7 days."))
        #expect(runsEmptyState(none, s, loaded: true, profileName: nil, scope: nil, searching: true, filters: Filters(), days: 7) == .plain("Nothing matches these filters."))
        #expect(runsEmptyState(none, s, loaded: true, profileName: "Work", scope: ["x"], searching: false, filters: Filters(), days: 7) == .profile("No projects in Work yet"))
        #expect(EmptyState.profile("a").text == "a")
    }

    @Test func statusCountLabels() {
        #expect(statusCountLabel(.waiting, 1) == "1 needs you" && statusCountLabel(.waiting, 2) == "2 need you")
        #expect(statusCountLabel(.working, 3) == "3 running" && statusCountLabel(.done, 1) == "1 finished")
    }

    @Test func tray() {
        #expect(trayTitle(0) == "" && trayTitle(3) == " 3")
        #expect(trayTooltip(0, staleNote: nil) == "Agent Board")
        #expect(trayTooltip(1, staleNote: "Not counted") == "Agent Board: 1 needs you\nNot counted")
        #expect(trayMenuHeader(0) == "Nothing needs you" && trayMenuHeader(2) == "2 need you")
    }

    func waitingSnapshot() -> BoardSnapshot {
        var s = BoardSnapshot()
        s.projects = ["k": "Shop"]
        s.workspaces = [
            BoardWorkspace(id: "w1", project: "k", repo: "shop", name: "feat", agents: [BoardAgent(id: "a1", state: .waiting, title: "Fix it")]),
            BoardWorkspace(id: "w2", project: "k", repo: "shop", name: "main", agents: [BoardAgent(id: "a2", state: .working, title: "Build")]),
        ]
        return s
    }

    @Test func needsYouNotifications() {
        var s = waitingSnapshot()
        var watch = NeedsYouWatch()
        #expect(watch.update(s, family(s.workspaces)).isEmpty, "the first snapshot never notifies")
        s.workspaces[1].agents[0].state = .waiting
        let fresh = watch.update(s, family(s.workspaces))
        #expect(fresh == ["agent:a2"])
        let note = needsYouNote(fresh, s)
        #expect(note?.title == "Build" && note?.subtitle == "Shop / main · Local" && note?.key == "agent:a2")
        #expect(note?.body == cardStatus(s.workspaces[1].agents[0], s.workspaces[1]).label)
        let many = needsYouNote(["agent:a1", "agent:a2"], s)
        #expect(many == NeedsYouNote(title: "2 need you", key: "agent:a1"))
        #expect(needsYouNote([], s) == nil)
    }

    @Test func switcherActions() {
        let s = waitingSnapshot(), fam = family(s.workspaces)
        let entries = switcherEntries(s, fam, host: "", floating: true, query: "", recent: [])
        #expect(!entries.isEmpty)
        #expect(switcherCurrent(entries, selected: nil) == entries.first)
        #expect(switcherCurrent(entries, selected: "gone") == entries.first)
        let last = entries[entries.count - 1].id
        #expect(switcherMove(entries, selected: nil, by: 100) == last)
        #expect(switcherMove(entries, selected: last, by: -100) == entries[0].id)
        #expect(switcherMove([], selected: nil, by: 1) == nil)
        #expect(switcherEmptyText(loaded: false, query: "") == "loading…")
        #expect(switcherEmptyText(loaded: true, query: "zz") == "Nothing matches “zz”.")

        let chatEntry = entries.first { $0.agent?.id == "a1" }!
        // a1 has no Orca session id: no reply, no copy.
        #expect(switcherReplyPlan(chatEntry, searching: false) { _ in [] } == .message("Only chats take a reply; this is a terminal agent.", clearSearch: false))
        #expect(switcherCopy(chatEntry).copy == nil && switcherCopy(chatEntry).danger)
        var withId = chatEntry; withId.agent?.orcaSessionId = "s1"
        let stop = NavStop.card(agent: "a1", ws: "w1")
        #expect(switcherReplyPlan(withId, searching: false) { _ in [stop] } == .reply(stop, clearSearch: false))
        #expect(switcherReplyPlan(withId, searching: true) { cleared in cleared ? [stop] : [] } == .reply(stop, clearSearch: true))
        if case .message(_, let cleared) = switcherReplyPlan(withId, searching: true, stops: { _ in [] }) { #expect(cleared) } else { Issue.record("expected a message") }
        let copied = switcherCopy(withId)
        #expect(copied.copy == "orca_session_id:s1" && copied.message == "Copied orca_session_id:s1" && !copied.danger)
        let project = SwitcherEntry(kind: .project, agent: nil, ws: s.workspaces[0], project: "Shop", score: 0)
        #expect(switcherReplyPlan(project, searching: false) { _ in [] } == .message("Projects and workspaces have no chat to reply to.", clearSearch: false))
    }
}
