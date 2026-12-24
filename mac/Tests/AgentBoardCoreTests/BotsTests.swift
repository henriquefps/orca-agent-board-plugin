import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct BotsTests {
    let s = fixtureSnapshot()
    func q(_ view: ViewName, _ edit: (inout BoardQuery) -> Void = { _ in }) -> BoardQuery {
        var x = BoardQuery(view: view); edit(&x); return x
    }

    @Test func botHomeIsTheMarkerNotTheName() {
        #expect(botNameOf(json(#"{"repo":"Bots","bot":"Watchbot","botHome":true}"#)) == "Watchbot")
        // A Git worktree a bot works in carries `bot` but not `botHome`: it stays in its own project.
        #expect(botNameOf(json(#"{"repo":"cf-changelog-watch","bot":"Watchbot"}"#)) == nil)
        // A folder someone named "Bots" is not a bot.
        #expect(botNameOf(json(#"{"repo":"Bots","displayName":"Bots"}"#)) == nil)
        #expect(botNameOf(json(#"{"repo":"Bots","bot":"","botHome":true}"#)) == nil)
        #expect(botNameOf(json(#"{"bot":"X","botHome":"yes"}"#)) == nil)
    }

    @Test func botWorkspacesShareOneProjectAcrossHosts() {
        let bots = s.workspaces.filter(\.isBot)
        #expect(bots.map(\.bot).compactMap { $0 }.sorted() == ["Release Watcher", "Researcher"])
        #expect(Set(bots.map(\.host)) == ["Build server", "Local"])
        #expect(bots.allSatisfy { $0.project == BOTS_PROJECT })
        #expect(s.projects[BOTS_PROJECT] == "Bots")
        let f = family(s.workspaces)
        let groups = projectGroups(s, f, visibleWorkspaces(s, f, q(.projects)))
        let botGroups = groups.filter { $0.name == "Bots" }
        #expect(botGroups.count == 1)
        #expect(botGroups.first?.hosts.sorted() == ["Build server", "Local"])
        #expect(!s.workspaces.filter { !$0.isBot }.contains { $0.project == BOTS_PROJECT })
    }

    @Test func realShapeFromThreeHostsMergesIntoOneGroup() {
        func ps(_ wid: String, _ repoId: String, _ bot: String) -> JSON {
            json(#"{"worktrees":[{"workspaceKind":"folder-workspace","worktreeId":"\#(wid)","repoId":"\#(repoId)","repo":"Bots","bot":"\#(bot)","botHome":true,"displayName":"\#(bot)","agents":[]},{"workspaceKind":"git","worktreeId":"g-\#(wid)","repoId":"r","repo":"tool","bot":"\#(bot)","agents":[]}]}"#)
        }
        let data = [
            CliHostData(host: CliHost(env: "local", label: "Local"), ps: ps("folder:a", "folder-workspace:1", "Incubator")),
            CliHostData(host: CliHost(env: "CachyOS", label: "CachyOS", id: "c"), ps: ps("folder:b", "folder-workspace:2", "Watchbot")),
            CliHostData(host: CliHost(env: "Winboat", label: "Winboat", id: "w"), ps: ps("folder:c", "folder-workspace:3", "Product Updates Watcher")),
        ]
        let snap = snapshotFromCli(data)
        let bots = snap.workspaces.filter { $0.project == BOTS_PROJECT }
        #expect(bots.count == 3 && Set(bots.map(\.host)) == ["Local", "CachyOS", "Winboat"])
        #expect(snap.workspaces.filter { $0.repo == "tool" }.allSatisfy { $0.project != BOTS_PROJECT && !$0.isBot })
    }

    @Test func botChatTitlesComeFromTheChatNotTheBot() {
        let res = s.workspaces.first { $0.bot == "Researcher" }!
        #expect(res.name == "Researcher")
        #expect(Set(res.agents.compactMap(\.title)) == ["Summarise this week's changelog", "Compare three hosting plans", "Home Chat",
                                                         "Draft the onboarding survey", "Check the API rate limits", "Translate the FAQ"])
        #expect(!res.agents.contains { $0.title == "Researcher" })
        // Mapped by the chat's own record: the session id stays the card's id.
        #expect(res.agents.first { $0.title == "Compare three hosting plans" }?.orcaSessionId == "b-res-plans")
        #expect(botChatTitle(activityTitle: "Home", fallback: "Incubator") == "Home Chat")
        #expect(botChatTitle(activityTitle: "  ", fallback: "Incubator") == "Home Chat")
        #expect(botChatTitle(activityTitle: "Clipkeep spike", fallback: "Incubator") == "Clipkeep spike")
        // No activity title (an older Orca): today's title stays.
        #expect(botChatTitle(activityTitle: nil, fallback: "Incubator") == "Incubator")
        // A regular chat never takes the activity title path.
        let a = agentFromCli(wsId: "H|w", json(#"{"orcaSessionId":"x","conversationName":"Real","activity":{"title":"Home"}}"#))
        #expect(a.title == "Real")
    }

    @Test func botsThatNeedYouComeFirstThenByActivity() {
        let f = family(s.workspaces)
        let vis = visibleWorkspaces(s, f, q(.projects)).filter(\.ws.isBot)
        // Researcher is newer (6 min) but Release Watcher (15 min) waits for the person.
        #expect(botNodes(f, vis).map(\.ws.ws.name) == ["Release Watcher", "Researcher"])
        #expect(botNodes(f, vis).allSatisfy { $0.depth == 0 && $0.foreignParent == nil })
        var calm = vis
        for i in calm.indices { calm[i].agents = calm[i].agents.map { var a = $0; if a.state == .waiting { a.state = .done }; return a } }
        for i in calm.indices { calm[i].ws.agents = calm[i].agents }
        #expect(botNodes(family(calm.map(\.ws)), calm).map(\.ws.ws.name) == ["Researcher", "Release Watcher"])
    }

    @Test func pinnedBotsLeaveTheRegularContentInEveryView() {
        let f = family(s.workspaces)
        #expect(boardContent(s, f, q(.runs), pinBots: true).pinned == nil, "the Runs view has no pinned Bots group")
        for view in ViewName.allCases where view != .runs {
            let off = boardContent(s, f, q(view), pinBots: false)
            let on = boardContent(s, f, q(view), pinBots: true)
            #expect(off.pinned == nil)
            #expect(on.pinned?.key == BOTS_PROJECT && on.pinned?.name == "Bots")
            #expect(on.pinned?.nodes.count == 2)
            #expect(on.pinned?.hosts.sorted() == ["Build server", "Local"])
            #expect(on.visible == off.visible, "the counts row still counts bot chats")
            switch view {
            case .list:
                #expect(off.list.contains { $0.ws.ws.isBot })
                #expect(!on.list.contains { $0.ws.ws.isBot })
                #expect(on.list.count + on.pinned!.nodes.reduce(0) { $0 + $1.ws.agents.count } == off.list.count)
            case .tree:
                #expect(off.tree.contains { $0.ws.ws.isBot })
                #expect(!on.tree.contains { $0.ws.ws.isBot })
            case .projects:
                #expect(off.projects.contains { $0.key == BOTS_PROJECT })
                #expect(!on.projects.contains { $0.key == BOTS_PROJECT })
                #expect(on.groupKeys.first == BOTS_PROJECT && on.groupKeys.count == off.groupKeys.count)
            case .runs: break
            }
        }
    }

    @Test func hideBotHomesHidesTheHomeChatAndNothingElse() {
        let f = family(s.workspaces)
        func titles(_ on: Bool) -> Set<String> {
            Set(boardContent(s, f, q(.list) { $0.filters.hideBotHomes = on; $0.filters.hideChildren = false }, pinBots: false).list.compactMap { $0.agent.orcaSessionId })
        }
        #expect(titles(false).subtracting(titles(true)) == ["b-res-home", "b-rel-home"])
        #expect(titles(true).isSuperset(of: ["b-res-plans", "b-rel-notes", "c-price"]), "the bots' other chats and workers stay")
    }

    /// Orca files a bot by "<computer>/<bot id>", each Orca with its own name for the other computers.
    @Test func botsGoWhereTheirOwnComputerFilesThem() {
        func groups(_ name: String, _ keys: String) -> [BotGroup] {
            botGroupsFromList(json(#"{"botSidebarFolders":{"folders":[{"id":"f1","name":"\#(name)","folded":true,"keys":[\#(keys)]}]}}"#))
        }
        var d = demoHostData(now: NOW)
        func filed(_ bot: String) -> String? {
            let snap = snapshotFromCli(d)
            return snap.workspaces.first { $0.bot == bot }?.botGroup.flatMap { id in snap.botGroups.first { $0.id == id }?.name }
        }
        d[0].botGroups = groups("Here", #""local/bot-res","runtime:env-1/bot-rel""#)
        #expect(filed("Researcher") == "Here" && filed("Release Watcher") == "Here", "the only computer that files it")
        d[1].botGroups = groups("There", #""local/bot-rel""#)
        #expect(filed("Researcher") == "Here" && filed("Release Watcher") == "There", "its own computer decides")
    }

    @Test func filtersAndSearchApplyToThePinnedBots() {
        let f = family(s.workspaces)
        let needs = boardContent(s, f, q(.list) { $0.filters.needsMe = true }, pinBots: true)
        #expect(needs.pinned?.nodes.map(\.ws.ws.name) == ["Release Watcher"])
        #expect(needs.pinned?.statusCounts.waiting == 1 && needs.pinned?.statusCounts.total == 1)
        let found = boardContent(s, f, q(.tree) { $0.q = "hosting plans" }, pinBots: true)
        #expect(found.pinned?.nodes.flatMap(\.ws.agents).compactMap(\.title) == ["Compare three hosting plans"])
        #expect(found.tree.isEmpty)
        let none = boardContent(s, f, q(.projects) { $0.q = "storefront" }, pinBots: true)
        #expect(none.pinned == nil, "nothing matches: the whole section hides")
        let other = boardContent(s, f, q(.list) { $0.host = "Build server" }, pinBots: true)
        #expect(other.pinned?.hosts == ["Build server"])
    }

    @Test func chipCountsStillCountBotChats() {
        let f = family(s.workspaces)
        let c = filterCounts(s, f, q(.list))
        #expect(c.needsMe == 3 && c.running == 2)
        #expect(c.unread >= 1)
    }

    // MARK: Chats per bot

    func researcher(_ edit: (inout [BoardAgent]) -> Void = { _ in }) -> (Family, VisibleWorkspace) {
        var w = s.workspaces.first { $0.bot == "Researcher" }!
        edit(&w.agents)
        let f = family(s.workspaces.map { $0.id == w.id ? w : $0 })
        return (f, VisibleWorkspace(ws: w, agents: w.agents, allAgents: w.agents))
    }

    @Test func aBotShowsItsHomeChatThenItsThreeNewestChats() {
        let (f, w) = researcher()
        let c = botChats(f, w, expanded: false, searching: false)
        #expect(c.shown.compactMap(\.title) == ["Home Chat", "Summarise this week's changelog", "Compare three hosting plans", "Draft the onboarding survey"])
        #expect(c.shown.first?.home == true, "the Home Chat is first although it is older than the others")
        #expect(c.hidden == 2, "the Home Chat never counts against the limit")
        let open = botChats(f, w, expanded: true, searching: false)
        #expect(open.shown.count == 6 && open.hidden == 2, "expanded shows all and keeps the count for Show less")
        #expect(open.shown.first?.home == true)
    }

    @Test func aBotWithoutHomeChatShowsNothingThere() {
        let (f, w) = researcher { agents in for i in agents.indices { agents[i].home = false } }
        let c = botChats(f, w, expanded: false, searching: false)
        #expect(c.shown.compactMap(\.title) == ["Summarise this week's changelog", "Compare three hosting plans", "Draft the onboarding survey"])
        #expect(c.hidden == 3)
    }

    @Test func theHomeChatObeysTheFilters() {
        let (f, w) = researcher()
        // "Running" on: only the working chat passes, the idle Home Chat does not show ("Needs you" and the others are strict).
        let running = VisibleWorkspace(ws: w.ws, agents: w.agents.filter { $0.state == .working }, allAgents: w.allAgents)
        #expect(botChats(f, running, expanded: false, searching: false).shown.compactMap(\.title) == ["Summarise this week's changelog"])
    }

    @Test func needsYouAndRunningChatsAlwaysShowInOrder() {
        let (f, w) = researcher { agents in
            agents[4].state = .waiting      // Home Chat, 240 min
            agents[5].state = .working      // Translate the FAQ, 400 min
        }
        let c = botChats(f, w, expanded: false, searching: false)
        #expect(c.shown.compactMap(\.title) == ["Home Chat", "Summarise this week's changelog", "Compare three hosting plans",
                                                 "Draft the onboarding survey", "Translate the FAQ"])
        #expect(c.hidden == 1)
        let others = c.shown.dropFirst().map(\.updatedAt)
        #expect(others == others.sorted(by: >), "the others newest first")
    }

    @Test func noLimitWhileSearchingOrForOtherWorkspaces() {
        let (f, w) = researcher()
        let c = botChats(f, w, expanded: false, searching: true)
        #expect(c.shown.count == 6 && c.hidden == 0)
        let few = botChats(f, w, limit: 10, expanded: false, searching: false)
        #expect(few.shown.count == 6 && few.hidden == 0)
        let main = s.workspaces.first { $0.name == "main" && $0.repo == "web-shop" }!
        let plain = botChats(family(s.workspaces), VisibleWorkspace(ws: main, agents: main.agents, allAgents: main.agents), limit: 1, expanded: false, searching: false)
        #expect(plain.shown.count == 2 && plain.hidden == 0)
    }

    @Test func expandedStateIsKeptPerHostAndBot() {
        var a = BoardWorkspace(id: "Local|x", host: "Local", bot: "Watchbot")
        var b = a; b.id = "CachyOS|x"; b.host = "CachyOS"
        #expect(botKey(a) == "Local|Watchbot" && botKey(a) != botKey(b))
        a.bot = nil; a.name = "plain"
        #expect(botKey(a) == "Local|plain")
    }
}
