import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct ProfilesTests {
    let s = fixtureSnapshot()
    var f: Family { family(s.workspaces) }
    let shop = "github.com/acme/web-shop", pay = "github.com/acme/payments-api", notes = "\(LOCAL_HOST):/home/dev/notes"

    func q(_ view: ViewName, profile: Set<String>?, _ edit: (inout BoardQuery) -> Void = { _ in }) -> BoardQuery {
        var x = BoardQuery(view: view, now: NOW, profile: profile); edit(&x); return x
    }
    func visible(_ query: BoardQuery) -> [BoardWorkspace] { visibleWorkspaces(s, f, query).map(\.ws) }

    @Test func allIsNoOp() {
        for v in ViewName.allCases where v != .runs {
            #expect(boardContent(s, f, q(v, profile: nil), pinBots: false) == boardContent(s, f, BoardQuery(view: v, now: NOW), pinBots: false))
            #expect(filterCounts(s, f, q(v, profile: nil)) == filterCounts(s, f, BoardQuery(view: v, now: NOW)))
        }
        // An unknown or empty active id is All, too (a deleted profile).
        let ps = [BoardProfile(id: "a", name: "A", members: [shop])]
        #expect(profileScope(ps, active: "") == nil)
        #expect(profileScope(ps, active: "gone") == nil)
        #expect(profileScope(ps, active: "a") == [shop])
    }

    @Test func membershipKeepsOnlyItsProjectsOnEveryHost() {
        let vis = visible(q(.projects, profile: [shop]))
        #expect(!vis.isEmpty)
        #expect(vis.allSatisfy { $0.project == shop })
        // The project is merged across machines: both hosts' Storefront workspaces stay.
        #expect(Set(vis.map(\.host)) == Set(s.workspaces.filter { $0.project == shop }.map(\.host)))
        #expect(Set(vis.map(\.host)).count == 2)
        let groups = projectGroups(s, f, visibleWorkspaces(s, f, q(.projects, profile: [shop])))
        #expect(groups.map(\.key) == [shop])
    }

    @Test func botsAreIncludedByBot() {
        let vis = visible(q(.projects, profile: [profileBotKey("Researcher")]))
        #expect(vis.map(\.bot) == ["Researcher"])
        #expect(vis.allSatisfy { $0.project == BOTS_PROJECT })
        // A bot's own Git worktrees stay with their project, not with the bot.
        for w in s.workspaces where w.workBot != nil { #expect(profileMemberKey(w) == w.project) }
        // Each bot by its name, whatever host it runs on.
        let release = s.workspaces.first { $0.bot == "Release Watcher" }!
        #expect(profileMemberKey(release) == "bot:Release Watcher")
        #expect(inProfile([profileBotKey("Release Watcher")], release))
        #expect(!inProfile([profileBotKey("Researcher")], release))
    }

    @Test func aProjectInSeveralProfiles() {
        let ps = demoProfiles()
        let withShop = ps.filter { $0.members.contains(shop) }
        #expect(withShop.count == 2)
        for p in withShop {
            let vis = visible(q(.list, profile: Set(p.members)))
            #expect(vis.contains { $0.project == shop }, "\(p.name) shows Storefront")
        }
        let side = Set(ps.first { $0.name == "Side business" }!.members)
        #expect(!visible(q(.list, profile: side)).contains { $0.project == pay })
    }

    @Test func emptyProfileShowsNothing() {
        #expect(visible(q(.list, profile: [])).isEmpty)
        #expect(filterCounts(s, f, q(.list, profile: [])) == FilterCounts())
    }

    @Test func countsRespectTheProfile() {
        let all = filterCounts(s, f, q(.list, profile: nil))
        let onlyPay = filterCounts(s, f, q(.list, profile: [pay]))
        let onlyShop = filterCounts(s, f, q(.list, profile: [shop]))
        // Payments API holds the chat that needs you (key rotation); Storefront holds the running cart chat.
        #expect(onlyPay.needsMe >= 1 && onlyPay.needsMe <= all.needsMe)
        #expect(onlyShop.running >= 1)
        #expect(onlyPay.running + onlyShop.running <= all.running)
        // Counted only over the profile's workspaces.
        var expected = FilterCounts()
        for w in s.workspaces where w.project == pay && inScope(q(.list, profile: [pay]), f, w) {
            for a in w.agents {
                if AgentFilterKey.needsMe.test(f, a, w) { expected.needsMe += 1 }
                if AgentFilterKey.running.test(f, a, w) { expected.running += 1 }
                if AgentFilterKey.unread.test(f, a, w) { expected.unread += 1 }
            }
        }
        #expect(onlyPay == expected)
        // Project headers count only what the profile shows.
        let groups = projectGroups(s, f, visibleWorkspaces(s, f, q(.projects, profile: [pay])))
        #expect(groups.map(\.key) == [pay])
        #expect(groups[0].statusCounts.waiting == onlyPay.needsMe)
    }

    @Test func runsFollowTheProfile() {
        let runs = mergeRuns(demoRuns(now: NOW))
        let all = runsContent(runs, s, f, RunsQuery(now: NOW))
        let none = runsContent(runs, s, f, RunsQuery(now: NOW, profile: [notes]))
        #expect(all.groups.count == 2)
        #expect(none.groups.isEmpty && none.counts == RunsFilterCounts())
        let shopRuns = runsContent(runs, s, f, RunsQuery(now: NOW, profile: [shop]))
        #expect(shopRuns.groups.map(\.run.run.id).contains("run_d1a2b3c4d5e6"), "the coordinator and workers in Storefront")
        // The board query carries the profile into the Runs query.
        #expect(RunsQuery(BoardQuery(profile: [shop])).profile == [shop])
        #expect(RunsQuery(BoardQuery()).profile == nil)
    }

    @Test func switcherAndMenuBarIgnoreProfiles() {
        // Neither takes a profile: the switcher lists every project and the menu bar counts every host and project.
        let entries = switcherEntries(s, f, host: "", floating: true, query: "")
        #expect(entries.contains { $0.ws.project == pay })
        #expect(entries.contains { $0.ws.project == shop })
        #expect(needsMeCount(s) == filterCounts(s, f, BoardQuery()).needsMe)
        #expect(needsMeCount(s) > filterCounts(s, f, q(.list, profile: [notes])).needsMe)
    }

    @Test func prefsMigration() throws {
        #expect(decodeProfiles(nil) == [], "no profiles key before 0.10.2: All")
        #expect(decodeProfiles(Data("garbage".utf8)) == [])
        let ps = demoProfiles()
        let data = try JSONEncoder().encode(ps)
        #expect(decodeProfiles(data) == ps)
        #expect(profileScope(decodeProfiles(nil), active: "demo-personal") == nil)
    }

    /// The picker's "No profile" lists and counts every project and bot that is in none, and filing the last one
    /// empties it without leaving the entry.
    @Test func noProfileShowsWhatIsInNone() {
        var p = BoardPrefs()
        #expect(unfiled(s, p.profiles).isEmpty && !inNoProfile(shop, p.profiles), "no profile saved: nothing is marked")

        p.profiles = [BoardProfile(id: "a", name: "A", members: [shop, profileBotKey("Researcher")]), BoardProfile(id: "b", name: "B")]
        #expect(!inNoProfile(shop, p.profiles) && !inNoProfile(profileBotKey("Researcher"), p.profiles))
        #expect(inNoProfile(notes, p.profiles) && inNoProfile(profileBotKey("Release Watcher"), p.profiles))
        let loose = unfiled(s, p.profiles)
        // One per project however many machines and workspaces it has, plus the bot.
        #expect(Set(loose.map(\.key)) == [pay, notes, "github.com/acme/legacy-importer", profileBotKey("Release Watcher")])
        #expect(loose.count == 4)

        p.activeProfile = NO_PROFILE
        let vis = visibleWorkspaces(s, f, p.query(view: .projects, search: "", now: NOW, in: s)).map(\.ws)
        #expect(Set(vis.map(profileMemberKey)).isSubset(of: Set(loose.map(\.key))))
        #expect(vis.contains { $0.project == pay } && vis.contains { $0.bot == "Release Watcher" })
        for c in loose { p.profiles[1] = toggleMember(p.profiles[1], c.key) }
        #expect(unfiled(s, p.profiles).isEmpty)
        #expect(p.activeProfile == NO_PROFILE, "stays, to say that all are filed")
        #expect(visibleWorkspaces(s, f, p.query(view: .projects, search: "", now: NOW, in: s)).isEmpty)
        p.profiles = []
        #expect(p.activeProfile == "", "no profile left: All")
    }

    /// A folder gains a Git remote: its key goes from `<host>:<path>` to the remote, and it stays in its profiles.
    @Test func aProjectThatGainsARemoteKeepsItsProfiles() {
        func board(_ remote: String) -> BoardSnapshot {
            let host = CliHost(env: "local", label: LOCAL_HOST)
            return snapshotFromCli([CliHostData(
                host: host, ps: json(#"{"worktrees":[{"worktreeId":"w1","repoId":"r1","repo":"garden","displayName":"main"}]}"#),
                repos: reposFromCli(host: LOCAL_HOST, json(#"{"repos":[{"id":"r1","path":"/home/dev/garden","gitRemoteIdentity":\#(remote)}]}"#)))])
        }
        let before = board("null"), after = board(#"{"canonicalKey":"github.com/acme/garden"}"#)
        let ps = [BoardProfile(id: "a", name: "A", members: [before.workspaces[0].project, "github.com/acme/garden"]),
                  BoardProfile(id: "b", name: "B", members: [shop])]
        #expect(followRemotes(ps, before) == ps)
        let now = followRemotes([BoardProfile(id: "a", name: "A", members: [shop, before.workspaces[0].project])], after)
        #expect(inProfile(profileScope(now, active: "a"), after.workspaces[0]))
        #expect(unfiled(after, now).isEmpty)
        #expect(followRemotes(ps, after).map(\.members) == [["github.com/acme/garden"], [shop]], "once, when both keys were saved")
    }

    @Test func toggleAndCandidates() {
        var p = BoardProfile(id: "x", name: "X")
        p = toggleMember(p, shop)
        #expect(p.members == [shop])
        p = toggleMember(p, shop)
        #expect(p.members.isEmpty)
        let saved = [BoardProfile(id: "x", name: "X", members: [shop, "github.com/acme/gone-project", "bot:Old bot"])]
        let c = profileCandidates(s, saved)
        let names = c.filter { $0.kind == .project && $0.seen }.map(\.name)
        #expect(names == names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
        #expect(c.filter { $0.kind == .bot && $0.seen }.map(\.key) == ["bot:Release Watcher", "bot:Researcher"])
        #expect(!c.contains { $0.key == BOTS_PROJECT }, "bots are listed by bot, not as one project")
        let gone = c.filter { !$0.seen }
        #expect(gone.map(\.key) == ["github.com/acme/gone-project", "bot:Old bot"])
        #expect(gone.map(\.name) == ["acme/gone-project", "Old bot"])
        #expect(c.first { $0.key == shop }?.seen == true)
        // Two projects with one name each say their machine.
        var two = s
        var other = two.workspaces.first { $0.project == notes }!
        other.id = "Home|notes"; other.host = "Home"; other.project = "Home:/srv/notes"
        two.workspaces.append(other)
        let n = profileCandidates(two, []).filter { $0.name.hasPrefix("notes") }.map(\.name).sorted()
        #expect(n == ["notes · Home", "notes · Local"])
    }
}

@Suite struct MachinesChipTests {
    func h(_ host: String, _ state: HostState, auth: Bool = false) -> HostHealth {
        var x = HostHealth(host: host); x.state = state; if auth { x.problem = .auth }; return x
    }

    @Test func allOnline() {
        let c = machinesChip([h("Local", .online), h("Build", .online), h("Home", .online), h("Win", .online)], picked: "")
        #expect(c == MachinesChip(text: "4", tone: .ok, picked: false))
    }

    @Test func someOffline() {
        let c = machinesChip([h("Local", .online), h("Build", .offline), h("Home", .online), h("Win", .online)], picked: "")
        #expect(c == MachinesChip(text: "3/4", tone: .warning, picked: false))
        let slow = machinesChip([h("Local", .online), h("Home", .degraded)], picked: "")
        #expect(slow == MachinesChip(text: "2", tone: .warning, picked: false), "slow is still up, but amber")
        let auth = machinesChip([h("Local", .online), h("Home", .offline, auth: true)], picked: "")
        #expect(auth == MachinesChip(text: "1/2", tone: .error, picked: false))
        let unread = machinesChip([h("Local", .unknown)], picked: "")
        #expect(unread.tone == .unknown && unread.text == "1")
    }

    @Test func onePicked() {
        let hs = [h("Local", .online), h("Winboat", .offline)]
        #expect(machinesChip(hs, picked: "Winboat") == MachinesChip(text: "Winboat", tone: .warning, picked: true))
        #expect(machinesChip(hs, picked: "Local") == MachinesChip(text: "Local", tone: .ok, picked: true))
        #expect(machinesChip(hs, picked: "Gone").tone == .unknown)
    }
}
