import Foundation
import Testing
@testable import AgentBoardCore
@testable import AgentBoardLink
@testable import OrcaLink

/// The status stream's frames, in the order Orca 1.4.305 sends them (shapes recorded with AGENTBOARD_LINK_DEBUG=1).
@Suite struct SessionListTests {
    static func frame(_ s: String) -> LinkJSON { LinkJSON(JSONText.decodeObject(s)) }
    static let naming = frame(#"{"type":"snapshot","conversationNames":{},"namingActiveSessionIds":[],"sessions":[]}"#)
    static let sessions = frame(#"{"type":"snapshot","sessions":[{"sessionId":"a","workspaceId":"wt-1"},{"sessionId":"f1","workspaceId":"global-floating-terminal"},{"sessionId":"f2","workspaceId":"global-floating-terminal"}]}"#)

    @Test func connectSequence() {
        var l = SessionList()
        let a = l.apply(Self.naming)
        #expect(!a && l.floatingIds == nil)
        let b = l.apply(Self.frame(#"{"type":"removed","sessionIds":["x"]}"#))
        #expect(b)
        let c = l.apply(Self.sessions)
        #expect(!c, "the first session snapshot is the connection's own read")
        #expect(l.floatingIds == ["f1", "f2"])
    }

    @Test func aNewChatsNamingSnapshotKeepsTheList() {
        var l = SessionList()
        _ = l.apply(Self.naming); _ = l.apply(Self.sessions)
        let a = l.apply(Self.naming)
        #expect(a)
        #expect(l.floatingIds == ["f1", "f2"])
        let b = l.apply(Self.frame(#"{"type":"status","session":{"sessionId":"new","workspaceId":"wt-2","status":"working"}}"#))
        #expect(b)
        #expect(l.order == ["a", "f1", "f2", "new"])
    }

    @Test func statusEventsWithoutTheWorkspaceKeepIt() {
        var l = SessionList()
        _ = l.apply(Self.sessions)
        _ = l.apply(Self.frame(#"{"type":"status","session":{"sessionId":"f1","status":"idle"}}"#))
        #expect(l.floatingIds == ["f1", "f2"])
        _ = l.apply(Self.frame(#"{"type":"status","session":{"sessionId":"f3","workspaceId":"global-floating-terminal"}}"#))
        _ = l.apply(Self.frame(#"{"type":"removed","sessionIds":["f1"]}"#))
        #expect(l.floatingIds == ["f2", "f3"])
    }

    @Test func aLaterSessionSnapshotReplaces() {
        var l = SessionList()
        _ = l.apply(Self.sessions)
        let a = l.apply(Self.frame(#"{"type":"snapshot","sessions":[{"sessionId":"f2","workspaceId":"global-floating-terminal"}]}"#))
        #expect(a)
        #expect(l.order == ["f2"] && l.floatingIds == ["f2"])
    }
}

/// 0.10.0: forks from the status stream, and `bots.list` frames recorded from three hosts (redacted).
@Suite struct ForksAndBotsFramesTests {
    static func frame(_ s: String) -> LinkJSON { LinkJSON(JSONText.decodeObject(s)) }

    @Test func forksFromSessionsAndNamingFrames() {
        var l = SessionList()
        _ = l.apply(Self.frame(#"{"type":"snapshot","conversationNames":[{"sessionId":"n1","conversationName":"x","forkedFrom":{"sessionId":"src0"}}],"namingActiveSessionIds":[],"sessions":[]}"#))
        _ = l.apply(Self.frame(#"{"type":"snapshot","sessions":[{"sessionId":"a","workspaceId":"w","forkedFrom":null},{"sessionId":"b","workspaceId":"w","forkedFrom":{"sessionId":"a","plainName":true}}]}"#))
        #expect(l.forks == ["n1": "src0", "b": "a"])
        // A status event without the field keeps what is known (a fork never changes source).
        _ = l.apply(Self.frame(#"{"type":"status","session":{"sessionId":"b","status":"working"}}"#))
        _ = l.apply(Self.frame(#"{"type":"status","session":{"sessionId":"c","workspaceId":"w","forkedFrom":{"sessionId":"b"}}}"#))
        #expect(l.forks["b"] == "a" && l.forks["c"] == "b")
        _ = l.apply(Self.frame(#"{"type":"removed","sessionIds":["b"]}"#))
        #expect(l.forks["b"] == nil && l.forks["c"] == "b")
        // Its own id is not a source.
        _ = l.apply(Self.frame(#"{"type":"status","session":{"sessionId":"d","forkedFrom":{"sessionId":"d"}}}"#))
        #expect(l.forks["d"] == nil)
    }

    @Test func recordedBotsListFramesParse() throws {
        let url = try #require(Bundle.module.url(forResource: "bots-list", withExtension: "jsonl", subdirectory: "Fixtures"))
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 3)
        var total = 0
        for line in lines {
            let frame = JSON.parse(Data(line.utf8))!["frame"]
            let bots = botsFromList(frame)
            #expect(!bots.isEmpty)
            total += bots.count
            for b in bots {
                #expect(!b.id.isEmpty && !b.name.isEmpty && !b.folderWorkspaceId.isEmpty)
                #expect(b.homeSessionId != nil, "every recorded bot has a Home Chat")
                #expect(b.avatar?.hasPrefix("mascot:") == true)
                #expect(b.uploadVersion == nil && b.boardAvatar(host: "H") == .initial, "mascots draw as the initial circle")
            }
        }
        #expect(total == 7)
    }

    @Test func botsOffMeansNoBots() {
        #expect(botsFromList(JSON.parse(Data(#"{"botsEnabled":false,"bots":[{"id":"a","name":"A"}]}"#.utf8))!).isEmpty)
        #expect(botsFromList(JSON.parse(Data(#"{"bots":[{"id":"a"},{"name":"B"},{"id":"c","name":"C","avatar":"upload:9","chatSessionId":"s"}]}"#.utf8))!)
                == [BotInfo(id: "c", name: "C", avatar: "upload:9", homeSessionId: "s")])
    }

    @Test func redactionKeepsShapeAndDropsValues() {
        let raw: [String: Any] = [
            "bots": [["id": "4f1c2a9e-0000-4000-8000-123456789abc", "name": "Secret Bot", "avatar": "upload:1712345", "chatSessionId": "sess-1",
                      "folderWorkspaceId": "4f1c2a9e-0000-4000-8000-123456789abc", "members": ["alice@example.com"]],
                     ["id": "b2", "name": "Other", "avatar": "mascot:A1"]],
            "needsYou": ["4f1c2a9e-0000-4000-8000-123456789abc": 3],
            "botsEnabled": true,
        ]
        let r = BotsFrame.redacted(raw) as! [String: Any]
        let text = String(decoding: try! JSONSerialization.data(withJSONObject: r, options: [.sortedKeys]), as: UTF8.self)
        #expect(!text.contains("Secret") && !text.contains("alice") && !text.contains("4f1c2a9e") && !text.contains("1712345"))
        let bots = r["bots"] as! [[String: Any]]
        #expect(bots[0]["id"] as? String == bots[0]["folderWorkspaceId"] as? String, "the same id, the same placeholder")
        #expect(bots[0]["avatar"] as? String == "upload:v14" && bots[1]["avatar"] as? String == "mascot:A1")
        #expect(r["botsEnabled"] as? Bool == true)
        #expect((r["needsYou"] as! [String: Any]).keys.allSatisfy { $0.hasPrefix("id-") })
    }
}
