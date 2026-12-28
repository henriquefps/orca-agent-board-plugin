import AgentBoardCore
import AgentBoardLink
import Foundation
import NIOHTTP1
import OrcaLink

/// `--demo` (or `AGENT_BOARD_DEMO=1`): Core's invented board (two machines, three projects, bots, a fork, children,
/// pull requests, Runs) for screenshots and checks, the same data as the Mac app's demo. Nothing real is read or touched.
enum Demo {
    /// Core's profiles with the Legacy importer (and the extra bots below) in none, so the board shows the mark.
    static var profiles: [BoardProfile] {
        demoProfiles().map { p in BoardProfile(id: p.id, name: p.name, members: p.members.filter { $0 != "github.com/acme/legacy-importer" }) }
    }

    /// Local over OrcaLink (renames allowed), Build server through the CLI.
    static var links: [LinkStatus] {
        var local = LinkStatus(key: "local", label: LOCAL_HOST, address: "127.0.0.1", phase: .connected)
        local.rename = true
        return [local, LinkStatus(key: "env-1", label: "Build server", address: "build.local", phase: .unpaired)]
    }

    /// `usage.accounts`: two accounts over three computers. Work runs on two of them, Personal is near its limit, and the
    /// third computer is offline. A refresh only makes the numbers new.
    static var accountHosts: [AccountHost] {
        @Sendable func window(_ minutes: Int, _ used: Double, _ hours: Double) -> [String: Any] {
            ["usedPercent": used, "windowMinutes": minutes, "resetsAt": Date().timeIntervalSince1970 * 1000 + hours * 3_600_000]
        }
        @Sendable func reading(_ id: String?, _ at: Double, _ session: [String: Any], _ weekly: [String: Any], _ fable: [String: Any]) -> [String: Any] {
            ["provider": "claude", "status": "ok", "updatedAt": at, "session": session, "weekly": weekly, "fableWeekly": fable,
             "usageMetadata": ["readingAccount": ["accountId": id ?? NSNull(), "runtime": "host"] as [String: Any]]]
        }
        @Sendable func at(_ refresh: Bool, _ minutes: Double) -> Double { Date().timeIntervalSince1970 * 1000 - (refresh ? 0 : minutes * 60_000) }
        return [
            AccountHost(host: LOCAL_HOST) { refresh in
                LinkJSON(["claude": ["accounts": [["id": "w", "email": "me@example.com", "displayName": "Work"], ["id": "p", "email": "personal@example.com", "displayName": "Personal"]],
                                     "activeAccountId": "w"] as [String: Any],
                          "rateLimits": ["claude": reading("w", at(refresh, 12), window(300, 42, 2.25), window(10080, 67, 77), window(10080, 18, 77)),
                                         "inactiveClaudeAccounts": [["accountId": "p", "rateLimits": reading("p", at(refresh, 190), window(300, 93, 0.8), window(10080, 71, 30), window(10080, 55, 30))] as [String: Any]]] as [String: Any]])
            },
            AccountHost(host: "Build server") { refresh in
                LinkJSON(["claude": ["accounts": [Any](), "systemDefaultEmail": "me@example.com"] as [String: Any],
                          "rateLimits": ["claude": reading(nil, at(refresh, 40), window(300, 38, 2.25), window(10080, 66, 77), window(10080, 18, 77))]])
            },
            AccountHost(host: "Laptop", down: L("Offline")) { _ in throw LinkReadError.notConnected },
        ]
    }

    @MainActor static func snapshot(now: Int64, titles: [String: String]) -> BoardSnapshot {
        var s = demoSnapshot(now: now)
        var t = HealthTracker()
        t.record(HostFetch(host: LOCAL_HOST, at: now, durationMs: 120, via: .link))
        t.record(HostFetch(host: "Build server", at: now, durationMs: 900, via: .cli))
        s.health = t.ordered(s.hosts)
        addBots(&s, now: now)
        for i in s.workspaces.indices {
            for j in s.workspaces[i].agents.indices {
                if let title = titles[s.workspaces[i].agents[j].id] { s.workspaces[i].agents[j].title = title }
            }
        }
        // The two bots as mascots, one on a light tile and one on a dark one (Core gives the Researcher an uploaded picture).
        for i in s.workspaces.indices where s.workspaces[i].bot == "Researcher" { s.workspaces[i].avatar = .mascot(id: "K2", color: "#c9b8e8", outfit: nil) }
        let live = DemoChat.shared.liveStates, resting = DemoChat.shared.resting
        for i in s.workspaces.indices {
            for j in s.workspaces[i].agents.indices {
                if resting { s.workspaces[i].agents[j].state = .done }
                guard let l = live[s.workspaces[i].agents[j].orcaSessionId ?? ""] else { continue }
                s.workspaces[i].agents[j].state = l.state
                s.workspaces[i].agents[j].updatedAt = l.at
            }
        }
        s.at = now
        return s
    }

    /// More bots for the phone's Bots tab, besides Core's Researcher (works) and Release Watcher (waits, on Build server): a
    /// group of three, one with two chats that wait, one paused, one idle.
    @MainActor private static func addBots(_ s: inout BoardSnapshot, now: Int64) {
        let minute: Int64 = 60_000
        func bot(_ slug: String, _ name: String, _ emoji: String, _ chats: [(title: String, state: AgentState, ago: Int64, last: String)]) -> BoardWorkspace {
            let ws = "\(LOCAL_HOST)|folder:bot-\(slug)"
            var w = BoardWorkspace(
                id: ws, worktreeId: "folder:bot-\(slug)", selector: "folder:bot-\(slug)", project: BOTS_PROJECT, repo: BOTS_NAME, name: name,
                path: "/home/dev/.orca/bots/\(slug)", lastAt: now - chats.map(\.ago).min()! * minute, bot: name,
                agents: chats.enumerated().map { n, c in
                    let id = "b-\(slug)-\(n)"
                    return BoardAgent(id: "\(ws)|\(id)", sessionId: id, orcaSessionId: id, paneKey: "structured-agent-session-\(id):leaf-\(id)", agent: "claude",
                                      state: c.state, title: n == 0 ? L("Home Chat") : c.title, last: c.last, updatedAt: now - c.ago * minute, home: n == 0)
                }.sorted { $0.updatedAt > $1.updatedAt })
            w.botId = "bot-\(slug)"
            w.botGroup = "\(LOCAL_HOST)|storefront"
            w.avatar = .emoji(emoji)
            return w
        }
        let price = bot("price", "Price Checker", "🏷️", [
            ("", .done, 300, "All 48 prices match the catalogue."),
            ("Two suppliers disagree", .waiting, 42, "The two suppliers list different prices for the oak shelf. Which one should the shop show?"),
            ("Raise the shipping threshold", .waiting, 130, "May I raise the free shipping threshold to 60 in the draft?")])
        let reviews = bot("reviews", "Review Reader", "⭐", [("", .done, 95, "Nine new reviews today, eight of them good. The other one is about a late parcel.")])
        var digest = bot("digest", "Morning Digest", "☕", [("", .done, 2 * 24 * 60, "Good morning. Three orders came in overnight and nothing is late.")])
        digest.botPaused = true
        // In no group, with an app (BotAppsDemo.swift).
        var scout = bot("scout", "Flat Scout", "🔑", [("", .done, 12, L("Four new flats are in the app."))])
        scout.botGroup = nil
        if let home = appHome { scout.path = home }
        // In no group either, with an app that is a page of its own (BotLibraryDemo.swift).
        var shelf = bot("shelf", "Shelf Keeper", "📚", [("", .done, 25, L("Two new suggestions for your next book."))])
        shelf.botGroup = nil
        if let home = libraryHome { shelf.path = home }
        // On Build server, which is away for its app only (`apps.port` in Run.swift).
        var plants = bot("plants", "Plant Sitter", "🪴", [("", .done, 200, L("Two plants are dry."))])
        plants.id = awayBot; plants.host = "Build server"; plants.env = "Build server"; plants.botGroup = nil
        plants.agents[0].id = "\(awayBot)|b-plants-0"
        s.workspaces += [price, reviews, digest, scout] + (appHome == nil ? [] : [plants]) + (libraryHome == nil ? [] : [shelf])
        s.botGroups = [BotGroup(id: "\(LOCAL_HOST)|storefront", name: "Storefront helpers", botIds: [price, reviews, digest].compactMap(\.botId))]
    }

    /// `POST /android/demo {session, phase}` (`--demo` only): a chat starts waiting (`permission`, `permission-long`, `question`) or works
    /// (`working`), an Inbox row asks (`message`), its prompt is answered somewhere else (`answered`), or nothing on the board
    /// runs or waits any more (`rest`, any session). Drives the Android app's check.
    @MainActor
    static func live(_ body: Data, engine: Engine, inbox: Inbox, android: AndroidCenter) async -> Site.Response {
        struct Body: Decodable { var session: String; var phase: String }
        let b = try? JSONDecoder().decode(Body.self, from: body)
        if b?.phase == "rest" {
            DemoChat.shared.rest()
            for r in inbox.rows.values { _ = inbox.archive(r.key, on: true, now: Engine.clock) }
            await engine.refresh()
            return AndroidCenter.json(["ok": true])
        }
        guard let b, let phase = DemoChat.Live(rawValue: b.phase) else { return AndroidCenter.json(["error": "bad request"], .badRequest) }
        DemoChat.shared.setLive(b.session, phase, pick: "allow")
        if phase == .answered, let r = inbox.rows.values.first(where: { $0.key.hasSuffix("|\(b.session)") }) { inbox.sent(cardId: r.cardId, now: Engine.clock) }
        await engine.refresh()
        if phase == .message, inbox.on, let r = inbox.demoAsk(b.session), let t = r.turns.first {
            android.notify(inbox.note(r, t, group: .topLevel), profiles: [])
        }
        return AndroidCenter.json(["ok": true])
    }
}
