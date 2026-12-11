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
