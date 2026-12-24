import Foundation
import Testing
@testable import AgentBoardCore

/// 0.10.0: the children rule, the Main pill, fork lines, bots by bot (Home Chat, avatars, collapse keys) and renaming.
@Suite struct BoardRulesTests {
    let s = fixtureSnapshot()
    func q(_ view: ViewName = .list, _ edit: (inout Filters) -> Void = { _ in }) -> BoardQuery {
        var f = Filters(); f.hideIdle = false; edit(&f)
        return BoardQuery(view: view, filters: f, now: NOW)
    }
    func names(_ query: BoardQuery) -> Set<String> {
        Set(visibleWorkspaces(s, family(s.workspaces), query).map(\.ws.name))
    }

    // MARK: Hide children

    @Test func hideChildrenHidesOnlySameProjectChildren() {
        let f = family(s.workspaces)
        // cart-totals is a child of web-shop/main (same project); payment-step too, on another host.
        #expect(hiddenAsChild(f, ws(s, "cart-totals")))
        #expect(hiddenAsChild(f, ws(s, "payment-step")), "same project on another host is still the same project")
        // price-check (web-shop) is a child of the Researcher bot's home: another project, it stays.
        #expect(!hiddenAsChild(f, ws(s, "price-check")))
        #expect(!hiddenAsChild(f, ws(s, "main")), "no parent")
        let shown = names(q { $0.hideChildren = true })
        #expect(!shown.contains("cart-totals") && !shown.contains("payment-step"))
        #expect(shown.contains("price-check"))
        #expect(names(q { $0.hideChildren = false }).isSuperset(of: ["cart-totals", "payment-step", "price-check"]))
    }

    @Test func aChildOfAnotherProjectKeepsItsParentLine() {
        let f = family(s.workspaces)
        let w = ws(s, "price-check")
        let r = try! #require(parentRef(s, f, w))
        #expect(r.parent.isBot && r.label == "Bots/Researcher")
        #expect(parentLineText(r) == "child of Bots/Researcher · Summarise this week's changelog")
        let p = parentLineParts(r)
        #expect(p.before == "child of " && p.label == "Bots/Researcher" && p.after == " · Summarise this week's changelog")
    }

    @Test func hideChildrenCountsFollowTheSameRule() {
        let f = family(s.workspaces)
        var x = BoardWorkspace(id: "Local|other", host: "Local", project: "github.com/acme/other", repo: "other", name: "x",
                               parentId: ws(s, "main").id, agents: [BoardAgent(id: "o|1", state: .waiting)])
        var snap = s; snap.workspaces.append(x)
        let ff = family(snap.workspaces)
        #expect(!hiddenAsChild(ff, x), "a child of another project's workspace stays")
        #expect(filterCounts(snap, ff, q { $0.hideChildren = true }).needsMe == filterCounts(s, f, q { $0.hideChildren = true }).needsMe + 1)
        x.project = ws(s, "main").project
        snap.workspaces[snap.workspaces.count - 1] = x
        #expect(hiddenAsChild(family(snap.workspaces), x))
    }

    // MARK: Main

    @Test func mainKeepsPrimaryWorkspacesBotsAndFloating() {
        var snap = s
        snap.workspaces.append(BoardWorkspace(id: "Local|global-floating-terminal", project: "Local:floating", repo: "Floating", name: "floating workspace",
                                              floating: true, agents: [BoardAgent(id: "fl|1", title: "Loose chat")]))
        let f = family(snap.workspaces)
        let vis = visibleWorkspaces(snap, f, q(.projects) { $0.main = true })
        #expect(!vis.isEmpty)
        #expect(vis.allSatisfy { $0.ws.isMain || $0.ws.isBot || $0.ws.floating })
        #expect(vis.contains { $0.ws.isBot } && vis.contains { $0.ws.floating } && vis.contains { $0.ws.name == "main" })
        #expect(!vis.contains { $0.ws.name == "cart-totals" || $0.ws.name == "search-filters" })
        let off = visibleWorkspaces(snap, f, q(.projects))
        #expect(off.count > vis.count)
    }

    @Test func mainIsSavedAndOffByDefault() throws {
        #expect(Filters().main == false)
        var f = Filters(); f.main = true
        let back = try JSONDecoder().decode(Filters.self, from: try JSONEncoder().encode(f))
        #expect(back.main && back[.main])
        let old = Data(#"{"needsMe":true,"hideChildren":false,"hideIdle":true}"#.utf8)
        #expect(try JSONDecoder().decode(Filters.self, from: old).main == false, "filters saved before 0.10.0")
    }

    @Test func theSwitcherIgnoresMain() {
        let f = family(s.workspaces)
        let all = switcherEntries(s, f, host: "", floating: true, query: "")
        #expect(all.contains { !$0.ws.isMain && !$0.ws.isBot }, "the switcher lists every workspace whatever the pills say")
    }

    // MARK: Forks

    @Test func forkLineNamesTheSourceChat() {
        let f = family(s.workspaces)
        let w = ws(s, "search-filters")
        let fork = try! #require(w.agents.first { $0.title == "Checkout copy, shorter variant" })
        #expect(fork.forkedFrom == "c-main-new")
        let r = try! #require(forkRef(f, fork, w))
        #expect(r.title == "Checkout redesign")
        #expect(forkLineText(r, now: NOW) == "forked from Checkout redesign · 4m")
        #expect(forkRef(f, w.agents.first { $0.title == "Search filters" }!, w) == nil, "not a fork")
    }

    @Test func forkFromAChatNotOnTheBoard() {
        let f = family(s.workspaces)
        var a = BoardAgent(id: "x|1", orcaSessionId: "1", forkedFrom: "gone")
        let w = ws(s, "main")
        #expect(forkLineText(try! #require(forkRef(f, a, w)), now: NOW) == "forked from another chat")
        // Same session id on another host: not this chat's source.
        a.forkedFrom = "c-pay"
        #expect(forkRef(f, a, w)?.title == nil)
    }

    @Test func forksComeOnlyFromOrcaLink() {
        var d = demoHostData(now: NOW)
        for i in d.indices { d[i].forks = [:]; d[i].bots = nil }
        let cli = snapshotFromCli(d)
        #expect(!cli.workspaces.flatMap(\.agents).contains { $0.forkedFrom != nil }, "the CLI does not say: nothing is guessed")
    }

    // MARK: Bots

    @Test func homeChatComesFromBotsList() {
        let res = s.workspaces.first { $0.bot == "Researcher" }!
        #expect(res.agents.filter(\.home).map(\.orcaSessionId) == ["b-res-home"])
        // A bots.list whose bot names another home: that chat is the home, whatever its title says.
        var d = demoHostData(now: NOW)
        d[0].bots = [BotInfo(id: "bot-res", name: "Researcher", folderWorkspaceId: "bot-researcher", homeSessionId: "b-res-plans")]
        let snap = snapshotFromCli(d)
        let r2 = snap.workspaces.first { $0.bot == "Researcher" }!
        #expect(r2.agents.filter(\.home).map(\.orcaSessionId) == ["b-res-plans"])
        // A bot with no home chat: none.
        d[0].bots = [BotInfo(id: "bot-res", name: "Researcher", folderWorkspaceId: "bot-researcher")]
        let homeless = snapshotFromCli(d).workspaces.first { $0.bot == "Researcher" }!.agents.filter(\.home)
        #expect(homeless.isEmpty)
        // The CLI (no bots.list): the chat Orca's sidebar titles "Home".
        d[0].bots = nil
        let cli = snapshotFromCli(d).workspaces.first { $0.bot == "Researcher" }!
        #expect(cli.agents.filter(\.home).map(\.orcaSessionId) == ["b-res-home"])
        #expect(cli.avatar == .initial)
    }

    @Test func botsMatchTheirHomeWorkspace() {
        let bots = [BotInfo(id: "a", name: "Alpha", folderWorkspaceId: "f-1"), BotInfo(id: "b", name: "Beta", folderWorkspaceId: "folder:f-2")]
        #expect(botInfo(for: "folder:f-1", name: "x", in: bots)?.id == "a")
        #expect(botInfo(for: "folder:f-2", name: "x", in: bots)?.id == "b")
        #expect(botInfo(for: "folder:zzz", name: "Beta", in: bots)?.id == "b", "falls back to the name")
        #expect(botInfo(for: "folder:zzz", name: "Gamma", in: bots) == nil)
    }

    @Test func avatarKinds() {
        let png = Data([0x89, 0x50, 0x4e, 0x47])
        #expect(BotInfo(id: "a", name: "A", avatar: "upload:7", png: png).boardAvatar(host: "Local") == .image(key: "Local|a|7", png: png))
        #expect(BotInfo(id: "a", name: "A", avatar: "upload:7").boardAvatar(host: "Local") == .initial, "not read yet")
        #expect(BotInfo(id: "a", name: "A", avatar: "mascot:B1").boardAvatar(host: "Local") == .mascot(id: "B1", color: MASCOT_COLOR, outfit: nil))
        #expect(BotInfo(id: "a", name: "A", avatar: "🦊").boardAvatar(host: "Local") == .emoji("🦊"))
        #expect(BotInfo(id: "a", name: "A", avatar: nil).boardAvatar(host: "Local") == .initial)
        #expect(BotInfo(id: "a", name: "A", avatar: "upload:").uploadVersion == nil)
        let res = s.workspaces.first { $0.bot == "Researcher" }!
        #expect(res.avatar == .image(key: "Local|bot-res|3", png: DEMO_AVATAR_PNG))
        #expect(s.workspaces.first { $0.bot == "Release Watcher" }!.avatar == .mascot(id: "A1", color: "#1f2126", outfit: nil))
    }

    @Test func initialCircleColourIsStable() {
        #expect(avatarColorIndex("Researcher", count: 6) == avatarColorIndex("Researcher", count: 6))
        #expect((0..<6).contains(avatarColorIndex("Release Watcher", count: 6)))
        #expect(Set(["Alpha", "Beta", "Gamma", "Delta", "Epsilon", "Zeta", "Eta"].map { avatarColorIndex($0, count: 6) }).count > 1)
        #expect(botInitial(" researcher") == "R" && botInitial("") == "?")
    }

    @Test func collapseKeysCoverEveryBot() {
        let f = family(s.workspaces)
        let c = boardContent(s, f, q(.projects), pinBots: true)
        let bots = c.pinned!.nodes.map(\.ws.ws)
        #expect(c.groupKeys.first == BOTS_PROJECT)
        #expect(Set(bots.map(botGroupKey)).isSubset(of: Set(c.groupKeys)))
        #expect(botGroupKey(bots[0]).hasPrefix("bot:") && botGroupKey(bots[0]) != botGroupKey(bots[1]))
        let closed = toggleAll(keys: c.groupKeys, closed: [])
        #expect(allCollapsed(keys: c.groupKeys, closed: closed) && closed.contains(botGroupKey(bots[0])))
    }

    @Test func stopsHaveAHeaderPerBotAndSkipCollapsedOnes() {
        let f = family(s.workspaces)
        let c = boardContent(s, f, q(.projects), pinBots: true)
        let bots = c.pinned!.nodes.map(\.ws.ws)
        let open = boardStops(c, view: .projects, f: f, closed: [], expandedBots: [], searching: false)
        let k0 = NavStop.group(botGroupKey(bots[0])), k1 = NavStop.group(botGroupKey(bots[1]))
        #expect(open.first == .group(BOTS_PROJECT))
        #expect(open.contains(k0) && open.contains(k1))
        let i0 = open.firstIndex(of: k0)!
        #expect(open[i0 + 1] == .card(agent: bots[0].agents.first(where: \.home)!.id, ws: bots[0].id), "the Home Chat right under its bot")
        #expect(groupOf(open[i0 + 1], in: open) == botGroupKey(bots[0]), "← on a bot's card collapses that bot")
        let shut = boardStops(c, view: .projects, f: f, closed: [botGroupKey(bots[0])], expandedBots: [], searching: false)
        #expect(shut.contains(k0) && !shut.contains { if case .card(_, let w) = $0 { return w == bots[0].id } else { return false } })
        #expect(shut.contains { if case .card(_, let w) = $0 { return w == bots[1].id } else { return false } })
        let all = boardStops(c, view: .projects, f: f, closed: [BOTS_PROJECT], expandedBots: [], searching: false)
        #expect(!all.contains(k0), "the whole Bots group closed: no bot headers")
    }

    // MARK: Rename

    @Test func renameRequests() {
        let r = renameRequest(sessionId: "abc", title: "  New\nname\t here ", current: "Old")
        #expect(r == RenameRequest(method: "agentSession.rename", params: ["sessionId": "abc", "name": "New name here"], optimisticTitle: "New name here"))
        #expect(renameRequest(sessionId: "orca_session_id:abc", title: "X", current: nil)?.params["sessionId"] == "abc")
        #expect(renameRequest(sessionId: "abc", title: " \n ", current: "Old") == nil, "a name can't be empty (Orca's params need one character)")
        #expect(renameRequest(sessionId: "abc", title: "Old", current: "Old") == nil, "nothing changes")
        #expect(renameRequest(sessionId: nil, title: "X", current: nil) == nil)
        #expect(renameRequest(sessionId: "abc", title: String(repeating: "a", count: 300), current: nil)?.params["name"]?.count == 200)
        #expect(normalizedChatName("a\u{0}b") == "a b")
    }

    @Test func renameAvailability() {
        let w = ws(s, "main")
        let chat = w.agents[0]
        #expect(AgentBoardCore.renameAvailability(chat, w, linked: true, capable: true) == .available)
        #expect(AgentBoardCore.renameAvailability(chat, w, linked: false, capable: false) == .needsPairing)
        #expect(AgentBoardCore.renameAvailability(chat, w, linked: true, capable: false) == .unsupported)
        var term = chat; term.kind = .terminal
        #expect(AgentBoardCore.renameAvailability(term, w, linked: true, capable: true) == .notAChat)
        var bare = chat; bare.orcaSessionId = nil
        #expect(AgentBoardCore.renameAvailability(bare, w, linked: true, capable: true) == .notAChat)
    }
}
