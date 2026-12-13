import AgentBoardCore
import AgentBoardLink
import Foundation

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
        s.at = now
        return s
    }
}
