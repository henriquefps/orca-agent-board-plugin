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
        #expect(Set(res.agents.compactMap(\.title)) == ["Summarise this week's changelog", "Compare three hosting plans", "Home Chat"])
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
        for view in ViewName.allCases {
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
            }
        }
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
}
