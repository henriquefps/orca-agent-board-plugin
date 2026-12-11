import Foundation
import Testing
@testable import AgentBoardLink
@testable import OrcaLink

/// `runtime.clientEvents.subscribe` frames from the 0.9.1 measurement run (this Mac, CachyOS and Winboat, Orca
/// 1.4.305): throwaway worktrees created, renamed, marked unread/read, moved on the kanban, linked to a PR and
/// removed; terminal agents and chats started and stopped. Types and field names as received, values redacted.
private func recorded() throws -> [(at: Date, host: String, frame: LinkJSON)] {
    let url = try #require(Bundle.module.url(forResource: "client-events", withExtension: "jsonl", subdirectory: "Fixtures"))
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map {
        let j = LinkJSON(JSONText.decodeObject(String($0)))
        return (iso.date(from: j["at"].string) ?? .distantPast, j["host"].string, j["frame"])
    }
}

@Suite struct ClientEventTests {
    @Test func refetchesOnSidebarChangesOnly() throws {
        let frames = try recorded()
        #expect(frames.count > 200)
        let types = Set(frames.map { $0.frame["type"].string })
        for t in ["worktreesChanged", "worktreeRowsChanged", "agentListChanged", "pullRequestChanged"] {
            #expect(types.contains(t), "recorded: \(t)")
            #expect(ClientEvent.refetches(frames.first { $0.frame["type"].string == t }!.frame))
        }
        for t in ["ready", "gitStatusChanged", "terminalSideEffects", "activityMarksChanged", "notificationAttentionAcknowledged"] {
            #expect(types.contains(t), "recorded: \(t)")
            #expect(!frames.filter { $0.frame["type"].string == t }.contains { ClientEvent.refetches($0.frame) }, "\(t) is not a board change")
        }
        #expect(ClientEvent.refetches(LinkJSON(["type": "workspaceMetadataSet"])))
        #expect(!ClientEvent.refetches(LinkJSON(["type": "end"])) && !ClientEvent.refetches(LinkJSON([String: Any]())))
    }

    @Test func eachConnectionStartsWithReady() throws {
        var seen: Set<String> = []
        for f in try recorded() where !seen.contains(f.host) {
            seen.insert(f.host)
            #expect(f.frame["type"].string == "ready", "\(f.host)'s first frame")
        }
        #expect(seen == ["Local", "CachyOS", "Winboat"])
    }

    /// The recorded bursts (a create sends worktreesChanged twice within 50 ms, a terminal agent several row and
    /// list changes) become far fewer reads, each due at most 1.5 s after its first event.
    @Test func burstsCollapseThroughTheDebounce() throws {
        let frames = try recorded().filter { ClientEvent.refetches($0.frame) }
        var windows: [String: DebounceWindow] = [:]
        var reads = 0
        func ms(_ d: Date) -> Int64 { Int64(d.timeIntervalSince1970 * 1000) }
        for f in frames {
            let now = ms(f.at)
            for (h, var w) in windows {
                if let due = w.dueAt, due <= now { #expect(w.take(at: due) != nil); reads += 1; windows[h] = w }
            }
            var w = windows[f.host] ?? DebounceWindow()
            w.add(f.host, at: now)
            #expect(w.dueAt! - w.firstAt! <= 1_500)
            windows[f.host] = w
        }
        reads += windows.values.filter { $0.dueAt != nil }.count
        #expect(reads < frames.count * 3 / 4, "\(reads) reads for \(frames.count) events")
        #expect(reads > 0)
    }

    @Test func absentStreamIsNotADrop() {
        for code in ["method_not_found", "invalid_params", "forbidden"] { #expect(ClientEvent.absent(code)) }
        #expect(!ClientEvent.absent("closed") && !ClientEvent.absent("timeout"))
    }
}
