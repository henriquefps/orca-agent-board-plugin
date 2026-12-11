import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct RecentTests {
    let DAY: Int64 = 86_400_000

    func agent(_ id: String, _ state: AgentState = .done) -> BoardAgent { BoardAgent(id: id, state: state, title: id, updatedAt: NOW) }
    func w(_ id: String, project: String = "p", ageMs: Int64, parent: String? = nil, _ agents: [BoardAgent]? = nil) -> BoardWorkspace {
        BoardWorkspace(id: id, project: project, repo: project, name: id, parentId: parent, lastAt: NOW - ageMs, agents: agents ?? [agent(id + "-a")])
    }
    func snap(_ ws: [BoardWorkspace]) -> BoardSnapshot { var s = BoardSnapshot(); s.at = NOW; s.workspaces = ws; return s }
    func query(days: Int = 7, on: Bool = true, view: ViewName = .list) -> BoardQuery {
        var f = Filters(); f.recent = on; f.recentDays = days; f.hideChildren = false
        return BoardQuery(view: view, filters: f, now: NOW)
    }
    func names(_ s: BoardSnapshot, _ q: BoardQuery) -> [String] {
        visibleWorkspaces(s, family(s.workspaces), q).map(\.ws.name).sorted()
    }

    @Test func cutOffAtTheExactBoundary() {
        let s = snap([w("exact", ageMs: 7 * DAY), w("just-over", ageMs: 7 * DAY + 1), w("fresh", ageMs: DAY)])
        #expect(names(s, query()) == ["exact", "fresh"])
        #expect(names(s, query(on: false)) == ["exact", "fresh", "just-over"])
    }

    @Test func eachPeriodHasItsOwnCutOff() {
        let s = snap([1, 3, 7, 14, 30].map { w("d\($0)", ageMs: Int64($0) * DAY + 1) } + [w("now", ageMs: 0)])
        #expect(names(s, query(days: 1)) == ["now"])
        #expect(names(s, query(days: 3)) == ["d1", "now"])
        #expect(names(s, query(days: 7)) == ["d1", "d3", "now"])
        #expect(names(s, query(days: 14)) == ["d1", "d3", "d7", "now"])
        #expect(names(s, query(days: 30)) == ["d1", "d14", "d3", "d7", "now"])
        #expect(RECENT_PERIODS == [1, 3, 7, 14, 30])
    }

    @Test func oldWorkspaceThatNeedsYouStillShows() {
        let s = snap([w("old-waiting", ageMs: 90 * DAY, [agent("x", .waiting)]), w("old-blocked", ageMs: 90 * DAY, [agent("y", .blocked)]),
                      w("old-done", ageMs: 90 * DAY)])
        #expect(names(s, query()) == ["old-blocked", "old-waiting"])
    }

    @Test func oldWorkspaceThatRunsStillShows() {
        let s = snap([w("old-running", ageMs: 90 * DAY, [agent("x", .working)]), w("old-done", ageMs: 90 * DAY)])
        #expect(names(s, query()) == ["old-running"])
    }

    @Test func projectWithNoRecentWorkspaceVanishes() {
        let s = snap([w("a", project: "live", ageMs: DAY), w("b", project: "live", ageMs: 20 * DAY), w("c", project: "dead", ageMs: 20 * DAY)])
        let f = family(s.workspaces)
        let groups = projectGroups(s, f, visibleWorkspaces(s, f, query(view: .projects)))
        #expect(groups.map(\.key) == ["live"])
        #expect(groups[0].nodes.map(\.ws.ws.name) == ["a"])
    }

    @Test func recentChildUnderOldParentStillShowsWithItsParentLine() {
        let s = snap([w("old-parent", ageMs: 30 * DAY), w("new-child", ageMs: DAY, parent: "old-parent")])
        let f = family(s.workspaces)
        let tree = treeOf(s, f, visibleWorkspaces(s, f, query(view: .tree)))
        #expect(tree.map(\.ws.ws.name) == ["new-child"])
        #expect(tree[0].depth == 0)
        #expect(tree[0].foreignParent == "p/old-parent")
    }

    @Test func oldParentThatNeedsYouKeepsItsRecentChildUnderIt() {
        let s = snap([w("old-parent", ageMs: 30 * DAY, [agent("p", .waiting)]), w("new-child", ageMs: DAY, parent: "old-parent")])
        let f = family(s.workspaces)
        let tree = treeOf(s, f, visibleWorkspaces(s, f, query(view: .tree)))
        #expect(tree.map(\.ws.ws.name) == ["old-parent", "new-child"])
        #expect(tree.map(\.depth) == [0, 1])
    }

    @Test func countsFollowTheFilter() {
        let s = snap([w("a", ageMs: DAY, [agent("1", .waiting)]), w("b", ageMs: 20 * DAY, [agent("2", .done), BoardAgent(id: "3", state: .done, updatedAt: NOW, unread: true)]),
                      w("c", ageMs: 20 * DAY, [BoardAgent(id: "4", state: .done, updatedAt: NOW, unread: true)])])
        let f = family(s.workspaces)
        #expect(filterCounts(s, f, query(on: false)).unread == 2)
        #expect(filterCounts(s, f, query()).unread == 0)
        #expect(filterCounts(s, f, query()).needsMe == 1)
        let vis = visibleWorkspaces(s, f, query())
        #expect(vis.count == 1 && vis[0].agents.count == 1)
    }

    @Test func hideIdleStaysSeparate() {
        let s = snap([w("idle-recent", ageMs: DAY, []), w("old-with-agent", ageMs: 20 * DAY)])
        var q = query(on: false); q.filters.hideIdle = true
        #expect(names(s, q) == ["old-with-agent"])
        q.filters.recent = true
        #expect(names(s, q) == [])
    }

    @Test func offByDefaultAndOldSavedFiltersStillLoad() throws {
        #expect(Filters().recent == false && Filters().recentDays == 7)
        let old = Data(#"{"needsMe":true,"running":false,"unread":false,"hideChildren":false,"hideIdle":true}"#.utf8)
        let f = try JSONDecoder().decode(Filters.self, from: old)
        #expect(f.needsMe && !f.hideChildren && !f.recent && f.recentDays == 7)
        var g = Filters(); g.recent = true; g.recentDays = 30
        #expect(try JSONDecoder().decode(Filters.self, from: JSONEncoder().encode(g)) == g)
        #expect(recentPeriod(5) == 7)
    }

    @Test func demoDataHasWorkspacesOlderThanAWeek() {
        let s = fixtureSnapshot()
        let f = family(s.workspaces)
        var q = BoardQuery(view: .projects, now: NOW); q.filters.recent = true
        let on = visibleWorkspaces(s, f, q), off = visibleWorkspaces(s, f, BoardQuery(view: .projects, now: NOW))
        #expect(off.count > on.count)
        #expect(!on.contains { $0.ws.name == "search-rewrite" } && off.contains { $0.ws.name == "search-rewrite" })
        #expect(!projectGroups(s, f, on).contains { $0.key == "github.com/acme/legacy-importer" })
    }
}
