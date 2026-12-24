import AgentBoardCore
import AgentBoardLink
import Foundation
import NIOHTTP1

/// `--demo` (or `AGENT_BOARD_DEMO=1`): Core's invented board (two machines, three projects, bots, a fork, children,
/// pull requests, Runs) for screenshots and checks, the same data as the Mac app's demo. Nothing real is read or touched.
enum Demo {
    /// Local over OrcaLink (renames allowed), Build server through the CLI.
    static var links: [LinkStatus] {
        var local = LinkStatus(key: "local", label: LOCAL_HOST, address: "127.0.0.1", phase: .connected)
        local.rename = true
        return [local, LinkStatus(key: "env-1", label: "Build server", address: "build.local", phase: .unpaired)]
    }

    static func snapshot(now: Int64, titles: [String: String]) -> BoardSnapshot {
        var s = demoSnapshot(now: now)
        var t = HealthTracker()
        t.record(HostFetch(host: LOCAL_HOST, at: now, durationMs: 120, via: .link))
        t.record(HostFetch(host: "Build server", at: now, durationMs: 900, via: .cli))
        s.health = t.ordered(s.hosts)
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
