import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct ModelTests {
    let s = fixtureSnapshot()

    func query(_ over: (inout BoardQuery) -> Void = { _ in }, _ filters: (inout Filters) -> Void = { _ in }) -> BoardQuery {
        var q = BoardQuery(); over(&q); filters(&q.filters); return q
    }
    func titles(_ items: [ListItem]) -> [String] { items.map { $0.agent.title ?? "" } }

    @Test func oneProjectPerGitRemoteAcrossHosts() {
        #expect(ws(s, "payment-step").project == ws(s, "cart-totals").project)
        #expect(ws(s, "payment-step").project == "github.com/acme/web-shop")
        #expect(ws(s, "flaky-tests").project == "github.com/acme/payments-api")
        #expect(ws(s, "key-rotation").project == "github.com/acme/payments-api")
        let notes = s.workspaces.first { $0.repo == "notes" }
        #expect(notes?.project == "Local:/home/dev/notes")
        let f = family(s.workspaces)
        let groups = projectGroups(s, f, visibleWorkspaces(s, f, query({ $0.view = .projects }, { $0.hideIdle = false })))
        #expect(groups.first { $0.key == "github.com/acme/web-shop" }?.hosts.sorted() == ["Build server", "Local"])
    }

    @Test func displayNameSetInOrcaWinsOnAnyHost() {
        #expect(s.projects["github.com/acme/web-shop"] == "Storefront")
        #expect(s.projects["github.com/acme/payments-api"] == "Payments API")
        let names = projectNames([
            RepoRow(host: "Build server", id: "a", path: "/srv/x/tool", displayName: "tool", canonicalKey: "k"),
            RepoRow(host: "Local", id: "b", path: "/home/dev/tool-clone", displayName: "tool-clone", canonicalKey: "k"),
        ])
        #expect(names["k"] == "tool-clone")
    }

    @Test func childrenAreDescendantsAcrossHosts() {
        let f = family(s.workspaces)
        let main = ws(s, "main")
        #expect(ws(s, "payment-step").parentId == main.id)
        #expect(ws(s, "payment-step").environmentId == "env-1")
        let sum = childSummary(f, main)
        #expect(sum == ChildSummary(count: 2, working: 1, waiting: 1, failed: 0, unread: 1))
        #expect(childSummary(f, ws(s, "key-rotation")).count == 0)
        var grand = ws(s, "cart-totals")
        grand.id = "Local|grandchild"; grand.name = "grandchild"; grand.parentId = ws(s, "cart-totals").id; grand.agents = []
        #expect(childSummary(family(s.workspaces + [grand]), main).count == 3)
    }

    @Test func oneStatusPerCardMostUrgentFirst() {
        let base = ws(s, "key-rotation")
        func at(_ edit: (inout BoardAgent) -> Void, _ wedit: (inout BoardWorkspace) -> Void = { _ in }) -> CardStatus {
            var a = base.agents[0]; edit(&a)
            var w = base; wedit(&w); w.agents = [a]
            return cardStatus(a, w).status
        }
        #expect(at({ $0.state = .waiting; $0.unread = true }) == .waiting)
        #expect(at({ $0.state = .blocked }) == .waiting)
        var blocked = base.agents[0]; blocked.state = .blocked
        #expect(cardStatus(blocked, base).label == "blocked: needs you")
        #expect(at({ $0.state = .done; $0.outcome = "failure"; $0.unread = true }) == .failed)
        #expect(at({ $0.state = .done; $0.interrupted = true }) == .failed)
        #expect(at({ $0.state = .working; $0.unread = true }) == .working)
        #expect(at({ $0.state = .done; $0.unread = true }) == .unread)
        #expect(at({ $0.state = .done }, { $0.unread = true }) == .unread)
        #expect(at({ $0.state = .done; $0.outcome = "success" }) == .done)
    }

    @Test func filtersMatchSingleAgentsNotWorkspaces() {
        let f = family(s.workspaces)
        let needs = titles(listItems(visibleWorkspaces(s, f, query({ _ in }, { $0.needsMe = true }))))
        // The parent's latest chat (a child is blocked) and the waiting agent; never the older chat.
        #expect(needs.sorted() == ["Approve the 2.4 release notes", "Checkout redesign", "Rotate the signing keys"])
        let needsAll = titles(listItems(visibleWorkspaces(s, f, query({ _ in }, { $0.needsMe = true; $0.hideChildren = false }))))
        // Unread is its own filter (Cart totals is unread, not waiting): it is not "needs you".
        #expect(needsAll.contains("Payment step") && !needsAll.contains("Cart totals"))
        let unread = titles(listItems(visibleWorkspaces(s, f, query({ _ in }, { $0.unread = true; $0.hideChildren = false }))))
        #expect(unread.contains("Cart totals"))
        let running = titles(listItems(visibleWorkspaces(s, f, query({ _ in }, { $0.running = true }))))
        #expect(running == ["Checkout redesign", "Summarise this week's changelog"])
        #expect(titles(listItems(visibleWorkspaces(s, f, query()))).contains("Old cleanup"), "every agent of a workspace shows, not only the latest")
    }

    @Test func hideChildrenAndHostAndSearch() {
        let f = family(s.workspaces)
        #expect(!titles(listItems(visibleWorkspaces(s, f, query()))).contains("Cart totals"))
        #expect(titles(listItems(visibleWorkspaces(s, f, query({ _ in }, { $0.hideChildren = false })))).contains("Cart totals"))
        let build = titles(listItems(visibleWorkspaces(s, f, query({ $0.host = "Build server" }, { $0.hideChildren = false }))))
        #expect(build.sorted() == ["Approve the 2.4 release notes", "Coupon codes", "Fix flaky tests", "Home Chat", "Launch room", "Payment step", "Webhook retries"])
        let found = titles(listItems(visibleWorkspaces(s, f, query({ $0.q = "ROTATE" }))))
        #expect(found == ["Rotate the signing keys"])
        // Workspace names and project names are searched too.
        #expect(!visibleWorkspaces(s, f, query({ $0.q = "storefront" }, { $0.hideChildren = false })).isEmpty)
    }

    @Test func hideIdleDropsWorkspacesWithoutAgents() {
        let f = family(s.workspaces)
        let idleShown = visibleWorkspaces(s, f, query({ _ in }, { $0.hideIdle = false }))
        #expect(idleShown.contains { $0.ws.repo == "notes" })
        #expect(!visibleWorkspaces(s, f, query()).contains { $0.ws.repo == "notes" })
    }

    @Test func chipCountsAndMenuBarCount() {
        let f = family(s.workspaces)
        let c = filterCounts(s, f, query())
        #expect(c.needsMe == 3)           // Checkout redesign (child blocked), Rotate the signing keys, a bot's waiting chat
        #expect(c.running == 2)           // Checkout redesign through its working child, a bot's working chat
        #expect(needsMeCount(s) == 3)
        // A child that needs the person counts once, through its parent.
        var e = BoardSnapshot(); e.workspaces = []
        #expect(needsMeCount(e) == 0)
    }

    @Test func treeAndParentLine() {
        let f = family(s.workspaces)
        let list = visibleWorkspaces(s, f, query({ $0.view = .tree }, { $0.hideIdle = false }))
        let tree = treeOf(s, f, list)
        let main = tree.firstIndex { $0.ws.ws.name == "main" && $0.ws.ws.repo == "web-shop" }!
        #expect(tree[main].depth == 0)
        #expect(tree[main + 1].depth == 1 && tree[main + 2].depth == 1)
        let pay = parentRef(s, f, ws(s, "payment-step"))!
        #expect(parentLineText(pay) == "child of Storefront/main on Local · Checkout redesign")
        let cart = parentRef(s, f, ws(s, "cart-totals"))!
        #expect(parentLineText(cart) == "child of Storefront/main · Checkout redesign")
        #expect(parentRef(s, f, ws(s, "key-rotation")) == nil)
    }

    @Test func cardEmphasisEscalatesParentOfBlockedChild() {
        let f = family(s.workspaces)
        let main = ws(s, "main")
        #expect(cardEmphasis(f, main.agents[0], main) == .waiting)
        #expect(cardEmphasis(f, main.agents[1], main) == .done)
    }

    @Test func cardElementsAndActions() {
        #expect(CardElement.allCases.map(\.rawValue) == ["project", "host", "parent", "reply", "status", "children", "agent", "time", "subagents", "terminal", "pr", "fork"])
        #expect(elementsTooltip([]) == "Card elements")
        #expect(elementsTooltip([.host, .time, .reply]) == "Card elements (3 hidden)")
        let a = ws(s, "main").agents[0]
        #expect(orcaSessionRef(a) == "orca_session_id:c-main-new")
        var b = a; b.orcaSessionId = "orca_session_id:x"
        #expect(orcaSessionRef(b) == "orca_session_id:x")
        b.orcaSessionId = nil
        #expect(orcaSessionRef(b) == nil)
        let cart = ws(s, "cart-totals")
        #expect(canMarkRead(cart.agents[0], cart))            // workspace unread
        #expect(!canMarkRead(a, ws(s, "main")))
        #expect(canCopyPath(cart))
        #expect(ago(NOW - 5 * MIN, now: NOW) == "5m" && ago(NOW - 3 * 3_600_000, now: NOW) == "3h" && ago(0, now: NOW) == "—")
    }

    @Test func failedAgentFromOutcome() {
        let w = ws(s, "flaky-tests")
        #expect(cardStatus(w.agents[0], w).status == .failed)
        #expect(childSummary(family(s.workspaces), w).count == 0)
    }
}

@Suite struct LocalizationTests {
    private func keys(_ lang: String) throws -> Set<String> {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("resources/\(lang).lproj/Localizable.strings")
        let d = try #require(NSDictionary(contentsOf: url) as? [String: String])
        return Set(d.keys)
    }
    @Test func portugueseHasEveryEnglishKeyAndNoEmDashes() throws {
        #expect(try keys("en") == keys("pt-BR"))
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("resources/pt-BR.lproj/Localizable.strings")
        #expect(!(try String(contentsOf: url, encoding: .utf8)).contains("—"))
    }
    @Test func unknownKeysFallBackToEnglishAndFormat() {
        #expect(L("%d agents · %d workspaces", 3, 2) == "3 agents · 2 workspaces")
        #expect(L("needs you") == "needs you")
    }
}

@Suite struct CollapseAllTests {
    @Test func anyOpenGroupMeansCollapse() {
        #expect(!allCollapsed(keys: ["a", "b"], closed: ["a"]))
        #expect(toggleAll(keys: ["a", "b"], closed: ["a"]) == ["a", "b"])
        #expect(toggleAll(keys: ["a", "b"], closed: []) == ["a", "b"])
    }
    @Test func allClosedMeansExpand() {
        #expect(allCollapsed(keys: ["a", "b"], closed: ["a", "b"]))
        #expect(toggleAll(keys: ["a", "b"], closed: ["a", "b"]).isEmpty)
    }
    @Test func hiddenGroupsKeepTheirState() {
        #expect(toggleAll(keys: ["a"], closed: ["a", "z"]) == ["z"])
        #expect(toggleAll(keys: ["a"], closed: ["z"]) == ["a", "z"])
        #expect(allCollapsed(keys: ["a"], closed: ["a"]))
    }
    @Test func noGroupsChangesNothing() {
        #expect(!allCollapsed(keys: [], closed: ["z"]))
        #expect(toggleAll(keys: [], closed: ["z"]) == ["z"])
    }
}

@Suite struct StatusCountTests {
    @Test func groupCountsAgentsByCardStatus() {
        let s = fixtureSnapshot()
        let f = family(s.workspaces)
        let vis = visibleWorkspaces(s, f, BoardQuery(view: .projects, filters: { var x = Filters(); x.hideIdle = false; return x }()))
        let groups = projectGroups(s, f, vis)
        let total = groups.reduce(0) { $0 + $1.statusCounts.total }
        #expect(total == vis.reduce(0) { $0 + $1.agents.count })
        for g in groups {
            for (st, n) in g.statusCounts.shown { #expect(n > 0); #expect(g.statusCounts[st] == n) }
        }
        let all = groups.reduce(StatusCounts()) { var c = $0; for st in CardStatus.allCases { c[st] += $1.statusCounts[st] }; return c }
        #expect(all.waiting == 3 && all.working == 2)
    }
    @Test func shownOmitsZeroAndKeepsOrder() {
        var c = StatusCounts(); c.done = 1; c.working = 2; c.waiting = 1
        #expect(c.shown.map(\.status) == [.working, .waiting, .done])
        #expect(c.shown.map(\.count) == [2, 1, 1])
        #expect(StatusCounts().shown.isEmpty)
    }
}
