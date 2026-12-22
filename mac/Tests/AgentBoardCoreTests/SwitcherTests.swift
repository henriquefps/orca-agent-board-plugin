import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct SwitcherTests {
    let s = fixtureSnapshot()
    var f: Family { family(s.workspaces) }
    func titles(_ q: String, host: String = "", floating: Bool = true) -> [String] {
        // Agent rows only; projects and workspaces have their own tests below.
        switcherEntries(s, f, host: host, floating: floating, query: q).compactMap { $0.agent.map { $0.title ?? "" } }
    }

    @Test func emptyQueryIsPeopleFirst() {
        let t = titles("")
        // Needs you (including a parent whose child waits), newest first; then running; then by last activity.
        #expect(Array(t.prefix(4)) == ["Rotate the signing keys", "Checkout redesign", "Payment step", "Approve the 2.4 release notes"])
        #expect(Array(t.dropFirst(4).prefix(2)) == ["Summarise this week's changelog", "Cart totals"])
        #expect(Array(t.dropFirst(6).prefix(2)) == ["Launch room", "Compare three hosting plans"])
        #expect(t.last == "Port the CSV importer")
        #expect(t.count == s.workspaces.flatMap(\.agents).count)
    }

    @Test func pillsAreIgnoredButHostPickerIsRespected() {
        // The board hides children and old workspaces by default; the switcher still has them.
        #expect(titles("").contains("Cart totals"))
        #expect(titles("").contains("Port the CSV importer"))
        let build = titles("", host: "Build server")
        #expect(Set(build) == ["Payment step", "Fix flaky tests", "Home Chat", "Approve the 2.4 release notes", "Webhook retries", "Coupon codes", "Launch room"])
    }

    @Test func floatingSettingIsRespected() {
        var snap = s
        snap.workspaces.append(BoardWorkspace(id: "Local|floating", floating: true, agents: [BoardAgent(id: "fl|1", title: "Loose idea", updatedAt: NOW)]))
        let fam = family(snap.workspaces)
        #expect(switcherEntries(snap, fam, host: "", floating: true, query: "loose").map(\.agent?.title) == ["Loose idea"])
        #expect(switcherEntries(snap, fam, host: "", floating: false, query: "loose").isEmpty)
    }

    @Test func titlePrefixBeatsScatteredLetters() {
        let t = titles("cart")
        #expect(t.first == "Cart totals")
        let r = titles("rot")
        #expect(r.first == "Rotate the signing keys")
    }

    @Test func fuzzyAcrossWordStarts() {
        // "rps" = Rewrite Product Search.
        #expect(titles("rps").first == "Rewrite product search")
        #expect(titles("flky").first == "Fix flaky tests")
    }

    @Test func matchesProjectWorkspaceBotAndMessage() {
        #expect(titles("payments api").contains("Rotate the signing keys"))      // project display name
        #expect(titles("key-rotation") == ["Rotate the signing keys"])            // workspace name
        #expect(Set(titles("release watcher")) == ["Home Chat", "Approve the 2.4 release notes", "Launch room"]) // bot name
        #expect(titles("webhook secret") == ["Payment step"])                     // last message, substring
    }

    @Test func everyTokenMustMatch() {
        let t = titles("shop cart")
        #expect(t == ["Cart totals"])
        #expect(titles("zzzz").isEmpty)
    }

    @Test func caseAndAccentsFold() {
        #expect(titles("CÁRT").first == "Cart totals")
    }

    @Test func messageIsSubstringOnly() {
        // Scattered letters must not match inside a long reply.
        #expect(fuzzyScore("wbs", "blocked: the sandbox payment provider needs a webhook secret", fuzzy: false) == nil)
        #expect(fuzzyScore("webhook", "needs a webhook secret", fuzzy: false) != nil)
    }

    @Test func fuzzyScoreShape() {
        let start = fuzzyScore("cart", "cart totals")!
        let word = fuzzyScore("tot", "cart totals")!
        let mid = fuzzyScore("art", "cart totals")!
        let scattered = fuzzyScore("ctl", "cart totals")!
        #expect(start > word && word > mid && mid > scattered)
        #expect(fuzzyScore("exact", "exact")! > fuzzyScore("exact", "exact match")!)
        #expect(fuzzyScore("az", "a" + String(repeating: "x", count: 20) + "z") == nil) // too spread out
        #expect(fuzzyScore("x", "abc") == nil)
        #expect(fuzzyScore("", "abc") == 0)
    }

    @Test func tiesKeepPeopleFirstOrder() {
        let a = BoardAgent(id: "w1|a", state: .done, title: "Deploy docs", updatedAt: NOW)
        let b = BoardAgent(id: "w2|b", state: .waiting, title: "Deploy docs", updatedAt: NOW - 10 * MIN)
        var snap = BoardSnapshot()
        snap.workspaces = [BoardWorkspace(id: "w1", repo: "r", name: "one", agents: [a]), BoardWorkspace(id: "w2", repo: "r", name: "two", agents: [b])]
        let t = switcherEntries(snap, family(snap.workspaces), host: "", floating: true, query: "deploy").map(\.agent?.id)
        #expect(t == ["w2|b", "w1|a"])
    }
}

@Suite struct SwitcherPlacesTests {
    let mac = LOCAL_HOST, cachy = "CachyOS"
    func chat(_ id: String, _ title: String, state: AgentState = .done, at: Int64 = NOW) -> BoardAgent {
        BoardAgent(id: id, state: state, title: title, updatedAt: at)
    }
    /// mtcnc on this Mac and on CachyOS (main workspaces with chats), a terminal-only and an empty workspace.
    func snap() -> BoardSnapshot {
        var s = BoardSnapshot()
        s.projects = ["github.com/me/mtcnc": "mtcnc", "github.com/me/notes": ""]
        s.workspaces = [
            BoardWorkspace(id: "Local|m", host: mac, project: "github.com/me/mtcnc", repo: "mtcnc", name: "main", branch: "refs/heads/main", isMain: true,
                           lastAt: NOW - 50 * MIN, agents: [chat("Local|m|1", "mtcnc release checklist", at: NOW - 50 * MIN)]),
            BoardWorkspace(id: "Local|f", host: mac, project: "github.com/me/mtcnc", repo: "mtcnc", name: "fix-spindle", branch: "refs/heads/spindle",
                           lastAt: NOW - 5 * MIN, agents: [chat("Local|f|1", "Spindle speed for mtcnc", state: .waiting, at: NOW - 5 * MIN)]),
            BoardWorkspace(id: "CachyOS|m", host: cachy, project: "github.com/me/mtcnc", repo: "mtcnc", name: "main", branch: "refs/heads/main", isMain: true,
                           lastAt: NOW - 90 * MIN, agents: []),
            BoardWorkspace(id: "CachyOS|t", host: cachy, project: "github.com/me/notes", repo: "notes", name: "scratch", branch: "refs/heads/scratch",
                           lastAt: NOW - 20 * MIN, agents: [BoardAgent(id: "CachyOS|t|p", paneKey: "tab:1", kind: .terminal, title: "htop", updatedAt: NOW - 20 * MIN)]),
            BoardWorkspace(id: "Local|e", host: mac, project: "github.com/me/notes", repo: "notes", name: "empty", lastAt: NOW - 30 * MIN),
        ]
        return s
    }
    func rows(_ q: String, host: String = "", recent: [String] = []) -> [SwitcherEntry] {
        let s = snap()
        return switcherEntries(s, family(s.workspaces), host: host, floating: true, query: q, recent: recent)
    }

    @Test func emptyQueryHidesProjectsAndWorkspaces() {
        let r = rows("")
        #expect(r.allSatisfy { $0.kind == .agent })
        #expect(r.map(\.id) == ["agent:Local|f|1", "agent:CachyOS|t|p", "agent:Local|m|1"])
    }

    @Test func oneProjectRowPerHostOpeningItsMainWorkspace() {
        let p = rows("mtcnc").filter { $0.kind == .project }
        #expect(p.map(\.ws.id).sorted() == ["CachyOS|m", "Local|m"])
        #expect(p.allSatisfy { $0.ws.isMain && $0.project == "mtcnc" && $0.agent == nil })
        #expect(Set(p.map(\.id)) == ["project:Local|github.com/me/mtcnc", "project:CachyOS|github.com/me/mtcnc"])
    }

    @Test func projectNameBeatsItsChats() {
        // Exact name and prefix: the project rows come before the chats whose title starts with it.
        #expect(rows("mtcnc").prefix(2).allSatisfy { $0.kind == .project })
        #expect(rows("mtc").prefix(2).allSatisfy { $0.kind == .project })
        #expect(rows("mtcnc").contains { $0.agent?.title == "mtcnc release checklist" })
        // The host picker keeps one host's row.
        #expect(rows("mtcnc", host: cachy).first?.ws.id == "CachyOS|m")
    }

    @Test func workspacesWithoutAChatAreRows() {
        let w = rows("scratch").first
        #expect(w?.kind == .workspace && w?.ws.id == "CachyOS|t")
        #expect(rows("empty").first?.kind == .workspace)
        // A workspace with a chat is reached through the chat; a main workspace through its project row.
        #expect(!rows("fix-spindle").contains { $0.kind == .workspace })
        #expect(!rows("main").contains { $0.kind == .workspace })
    }

    @Test func recentComesAfterNeedsYouWithoutDuplicates() {
        let recent = ["project:CachyOS|github.com/me/mtcnc", "agent:Local|f|1", "ws:Local|e", "agent:Local|m|1", "agent:gone"]
        let r = rows("", recent: recent)
        #expect(r.map(\.id) == ["agent:Local|f|1", "project:CachyOS|github.com/me/mtcnc", "ws:Local|e", "agent:Local|m|1", "agent:CachyOS|t|p"])
        #expect(r.map(\.section) == [.needsYou, .recent, .recent, .recent, .rest])
        #expect(Set(r.map(\.id)).count == r.count)
        #expect(firstNeedsYou(r)?.id == "agent:Local|f|1")
    }

    @Test func recentIsOnlyATieBreakWhenTyping() {
        // Two equal matches: the recent one first. A better match still wins over a recent one.
        let tie = rows("notes", recent: ["ws:Local|e"]).filter { $0.kind == .workspace }
        #expect(tie.map(\.ws.id) == ["Local|e", "CachyOS|t"])
        let tie2 = rows("notes", recent: ["ws:CachyOS|t"]).filter { $0.kind == .workspace }
        #expect(tie2.map(\.ws.id) == ["CachyOS|t", "Local|e"])
        #expect(rows("mtcnc", recent: ["agent:Local|m|1"]).first?.kind == .project)
        #expect(rows("scratch").allSatisfy { $0.section == .rest })
    }

    @Test func rememberedListIsCappedAndDeduped() {
        var l: [String] = []
        for i in 0..<25 { l = rememberOpened(l, "agent:\(i)") }
        #expect(l.count == RECENT_OPENED_CAP && RECENT_OPENED_CAP == 20)
        #expect(l.first == "agent:24" && l.last == "agent:5")
        l = rememberOpened(l, "agent:10")
        #expect(l.first == "agent:10" && l.filter { $0 == "agent:10" }.count == 1 && l.count == 20)
    }

    @Test func menuBarClick() {
        #expect(menuBarAction(rightClick: true, control: false, needsYou: 3) == .menu)
        #expect(menuBarAction(rightClick: false, control: true, needsYou: 3) == .menu)
        #expect(menuBarAction(rightClick: false, control: false, needsYou: 3) == .switcher)
        #expect(menuBarAction(rightClick: false, control: false, needsYou: 0) == .board)
        #expect(menuBarAction(rightClick: true, control: false, needsYou: 0) == .menu)
    }

    @Test func notifiesOnlyWhatStartedNeedingYou() {
        let s = snap()
        let now = needsYouKeys(s, family(s.workspaces))
        #expect(now == ["agent:Local|f|1"])
        #expect(newlyNeedingYou(before: nil, now: now).isEmpty)           // the first read only sets the baseline
        #expect(newlyNeedingYou(before: [], now: now) == now)
        #expect(newlyNeedingYou(before: Set(now), now: now).isEmpty)
        // A host that goes away keeps its agents in the list, so they are not new when it comes back.
        var stale = s; stale.workspaces[1].staleSince = NOW
        #expect(needsYouKeys(stale, family(stale.workspaces)) == now)
    }

    @Test func demoHasAProjectRow() {
        let s = fixtureSnapshot()
        let r = switcherEntries(s, family(s.workspaces), host: "", floating: true, query: "payments")
        #expect(r.first?.kind == .project && r.first?.project == "Payments API")
    }
}

@Suite struct KeyboardNavTests {
    let s = fixtureSnapshot()
    var f: Family { family(s.workspaces) }
    func content(_ view: ViewName, pinBots: Bool = false) -> BoardContent {
        var q = BoardQuery(view: view, now: NOW); q.filters.hideIdle = true
        return boardContent(s, f, q, pinBots: pinBots)
    }

    @Test func listStopsAreTheCardsInOrder() {
        let c = content(.list)
        let stops = navStops(c, view: .list, f: f, closed: [], expandedBots: [], searching: false)
        #expect(stops.map(\.id) == c.list.map { "card:\($0.agent.id)" })
        #expect(stops.filter(\.isGroup).isEmpty)
    }

    @Test func treeStopsFollowTheTree() {
        let c = content(.tree)
        let stops = navStops(c, view: .tree, f: f, closed: [], expandedBots: [], searching: false)
        #expect(stops.map(\.id) == c.tree.flatMap { n in n.ws.agents.map { "card:\($0.id)" } })
    }

    @Test func projectsHaveHeadersAndSkipClosedGroups() {
        let c = content(.projects)
        let open = navStops(c, view: .projects, f: f, closed: [], expandedBots: [], searching: false)
        #expect(open.first == .group(c.projects[0].key))
        let k = c.projects[0].key
        let closed = navStops(c, view: .projects, f: f, closed: [k], expandedBots: [], searching: false)
        #expect(closed.first == .group(k))
        #expect(closed[1] == .group(c.projects[1].key))
        #expect(closed.filter(\.isGroup).count == c.projects.count)
    }

    @Test func botChatsKeepTheirLimit() {
        let c = content(.projects)
        let researcher = s.workspaces.first { $0.bot == "Researcher" }!
        func count(_ stops: [NavStop]) -> Int { stops.filter { if case .card(_, let w) = $0 { return w == researcher.id } else { return false } }.count }
        let collapsed = navStops(c, view: .projects, f: f, closed: [], expandedBots: [], searching: false)
        let expanded = navStops(c, view: .projects, f: f, closed: [], expandedBots: [botKey(researcher)], searching: false)
        #expect(count(collapsed) < count(expanded))
        #expect(count(expanded) == researcher.agents.count)
    }

    @Test func pinnedBotsComeFirstInEveryView() {
        // The Runs view lists Runs, not workspaces: no Bots group there.
        for v in ViewName.allCases where v != .runs {
            let c = content(v, pinBots: true)
            let stops = navStops(c, view: v, f: f, closed: [], expandedBots: [], searching: false)
            #expect(stops.first == .group(BOTS_PROJECT))
        }
    }

    @Test func moveClampsAndStartsAtTheEnds() {
        let st: [NavStop] = [.group("p"), .card(agent: "a", ws: "w"), .card(agent: "b", ws: "w")]
        #expect(moveSelection(st, from: nil, by: 1) == st[0])
        #expect(moveSelection(st, from: nil, by: -1) == st[2])
        #expect(moveSelection(st, from: st[0], by: 1) == st[1])
        #expect(moveSelection(st, from: st[2], by: 1) == st[2])
        #expect(moveSelection(st, from: st[0], by: -1) == st[0])
        #expect(moveSelection(st, from: .card(agent: "gone", ws: "w"), by: 1) == st[0])
        #expect(moveSelection([], from: nil, by: 1) == nil)
    }

    @Test func groupOfACard() {
        let st: [NavStop] = [.group("p"), .card(agent: "a", ws: "w"), .group("q"), .card(agent: "b", ws: "x")]
        #expect(groupOf(st[1], in: st) == "p")
        #expect(groupOf(st[3], in: st) == "q")
        #expect(groupOf(st[2], in: st) == "q")
        #expect(groupOf(.card(agent: "a", ws: "w"), in: [.card(agent: "a", ws: "w")]) == nil)
    }
}

@Suite struct KeyShortcutTests {
    @Test func defaultIsOptionSpace() {
        #expect(KeyShortcut.defaultSwitcher.display == "⌥Space")
        #expect(KeyShortcut.defaultSwitcher.isValid)
    }

    @Test func displayOrderAndValidity() {
        let all = KeyShortcut(keyCode: 0, modifiers: KeyShortcut.command | KeyShortcut.shift | KeyShortcut.option | KeyShortcut.control)
        #expect(all.display == "⌃⌥⇧⌘A")
        #expect(!KeyShortcut(keyCode: 0, modifiers: 0).isValid)
        #expect(!KeyShortcut(keyCode: 0, modifiers: KeyShortcut.shift).isValid)
        #expect(KeyShortcut(keyCode: 105, modifiers: 0).isValid) // F13
        #expect(KeyShortcut(keyCode: 105, modifiers: 0).display == "F13")
    }

    @Test func roundTripsThroughJSON() throws {
        let k = KeyShortcut(keyCode: 40, modifiers: KeyShortcut.control | KeyShortcut.option)
        let back = try JSONDecoder().decode(KeyShortcut.self, from: JSONEncoder().encode(k))
        #expect(back == k)
        #expect(back.display == "⌃⌥K")
    }
}
