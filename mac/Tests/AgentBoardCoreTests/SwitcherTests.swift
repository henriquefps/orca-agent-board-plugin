import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct SwitcherTests {
    let s = fixtureSnapshot()
    var f: Family { family(s.workspaces) }
    func titles(_ q: String, host: String = "", floating: Bool = true) -> [String] {
        switcherEntries(s, f, host: host, floating: floating, query: q).map { $0.agent.title ?? "" }
    }

    @Test func emptyQueryIsPeopleFirst() {
        let t = titles("")
        // Needs you (including a parent whose child waits), newest first; then running; then by last activity.
        #expect(Array(t.prefix(4)) == ["Rotate the signing keys", "Checkout redesign", "Payment step", "Approve the 2.4 release notes"])
        #expect(Array(t.dropFirst(4).prefix(2)) == ["Summarise this week's changelog", "Cart totals"])
        #expect(t[6] == "Compare three hosting plans")
        #expect(t.last == "Port the CSV importer")
        #expect(t.count == s.workspaces.flatMap(\.agents).count)
    }

    @Test func pillsAreIgnoredButHostPickerIsRespected() {
        // The board hides children and old workspaces by default; the switcher still has them.
        #expect(titles("").contains("Cart totals"))
        #expect(titles("").contains("Port the CSV importer"))
        let build = titles("", host: "Build server")
        #expect(Set(build) == ["Payment step", "Fix flaky tests", "Home Chat", "Approve the 2.4 release notes", "Webhook retries", "Coupon codes"])
    }

    @Test func floatingSettingIsRespected() {
        var snap = s
        snap.workspaces.append(BoardWorkspace(id: "Local|floating", floating: true, agents: [BoardAgent(id: "fl|1", title: "Loose idea", updatedAt: NOW)]))
        let fam = family(snap.workspaces)
        #expect(switcherEntries(snap, fam, host: "", floating: true, query: "loose").map(\.agent.title) == ["Loose idea"])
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
        #expect(Set(titles("release watcher")) == ["Home Chat", "Approve the 2.4 release notes"]) // bot name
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
        let t = switcherEntries(snap, family(snap.workspaces), host: "", floating: true, query: "deploy").map(\.agent.id)
        #expect(t == ["w2|b", "w1|a"])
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
