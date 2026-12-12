import Foundation
import Testing
@testable import AgentBoardCore

/// 0.10.4: opening a chat selects its tab with `session.tabs.activate` (`terminal.reveal` only focuses terminal panes).
@Suite struct ChatTabTests {
    let meta = RuntimeMetadata(endpoint: "/tmp/fake.sock", runtimeId: "r1", authToken: "SECRET-TOKEN")
    let chatA = BoardAgent(id: "a", orcaSessionId: "orca_session_id:sess-a", paneKey: "structured-agent-session-sess-a:leaf-1", kind: .chat)

    func local(_ agents: [BoardAgent]) -> BoardWorkspace {
        BoardWorkspace(id: "Local|r::/w", worktreeId: "r::/w", agents: agents)
    }
    func remote(_ agents: [BoardAgent]) -> BoardWorkspace {
        BoardWorkspace(id: "CachyOS|r::/srv/w", host: "CachyOS", env: "CachyOS", worktreeId: "r::/srv/w", environmentId: "env-1", agents: agents)
    }

    @Test func localChatSelectsOnTheHostWindowAfterTheSwitch() {
        let r = chatTabRequest(workspace: local([chatA]), agent: chatA)
        #expect(r == ChatTabRequest(worktree: "id:r::/w", tabId: "agent-session:sess-a", navigation: "host"))
        #expect(r?.params == ["worktree": "id:r::/w", "tabId": "agent-session:sess-a", "navigation": "host"])
        #expect(r?.selectsBeforeSwitch == false)
    }

    @Test func remoteChatSelectsOnPairedClientsBeforeTheSwitch() {
        var bare = chatA; bare.orcaSessionId = "sess-a"  // without the prefix too
        let r = chatTabRequest(workspace: remote([bare]), agent: bare)
        #expect(r == ChatTabRequest(worktree: "id:r::/srv/w", tabId: "agent-session:sess-a", navigation: "clients"))
        #expect(r?.selectsBeforeSwitch == true)
    }

    @Test func noRequestForTerminalsFloatingOrMissingIds() {
        let term = BoardAgent(id: "t", orcaSessionId: "sess-t", paneKey: "tab-1:leaf-1", kind: .terminal)
        #expect(chatTabRequest(workspace: local([term]), agent: term) == nil)
        #expect(chatTabRequest(workspace: local([chatA]), agent: nil) == nil)
        var noId = chatA; noId.orcaSessionId = nil
        #expect(chatTabRequest(workspace: local([noId]), agent: noId) == nil)
        var floating = local([chatA]); floating.floating = true
        #expect(chatTabRequest(workspace: floating, agent: chatA) == nil)
        var noWorktree = remote([chatA]); noWorktree.worktreeId = ""
        #expect(chatTabRequest(workspace: noWorktree, agent: chatA) == nil)
    }

    @Test func requestEncodesAsOneLine() throws {
        let r = chatTabRequest(workspace: local([chatA]), agent: chatA)!
        let d = try RevealCodec.encode(id: "id-1", authToken: "tok", method: ChatTabRequest.method, params: r.params)
        #expect(d.last == 0x0A && d.filter { $0 == 0x0A }.count == 1)
        let j = JSON.parse(d)!
        #expect(j["method"].string == "session.tabs.activate" && j["authToken"].string == "tok")
        #expect(j["params"]["worktree"].string == "id:r::/w" && j["params"]["tabId"].string == "agent-session:sess-a")
        #expect(j["params"]["navigation"].string == "host")
    }

    /// Replies as Orca 1.4.308 sends them (tab list trimmed; ids made up).
    @Test func replyDecoding() {
        func dec(_ s: String) -> TabSelectOutcome { RevealCodec.decodeTabSelect(Data(s.utf8), expectedId: "i") }
        let ok = #"{"id":"i","ok":true,"result":{"worktree":"r::/w","activeTabId":"agent-session:sess-b","activeTabType":"agent-session","tabs":[{"id":"agent-session:sess-a","type":"agent-session","sessionId":"sess-a","isActive":false}]},"_meta":{"runtimeId":"r"}}"#
        #expect(dec(ok) == .selected)  // the list may predate the selection: ok is what counts
        #expect(dec(#"{"id":"i","ok":false,"error":{"code":"runtime_error","message":"tab_not_found"},"_meta":{"runtimeId":"r"}}"#)
                == .failed(code: "runtime_error", message: "tab_not_found"))
        if case .failed(let c, _) = dec(#"{"id":"x","ok":true,"result":{}}"#) { #expect(c == "invalid_runtime_response") } else { Issue.record("id") }
        if case .failed = dec("nope") {} else { Issue.record("garbage") }
        #expect(TabSelectOutcome.selected.summary == "session.tabs.activate: ok")
    }

    @Test func clientSelectsOverTheRuntimeSocket() async {
        let fake = FakeTransport { req in
            let id = JSON.parse(req)!["id"].string
            return [Data(#"{"_keepalive":true}"#.utf8), Data(#"{"id":"\#(id)","ok":true,"result":{"tabs":[]}}"#.utf8)]
        }
        let client = RevealClient(metadata: { meta }, transport: fake, makeId: { "req-9" })
        let out = await client.selectTab(chatTabRequest(workspace: local([chatA]), agent: chatA)!)
        #expect(out == .selected)
        let sent = JSON.parse(fake.sent[0])!
        #expect(sent["id"].string == "req-9" && sent["method"].string == "session.tabs.activate")
        let down = await RevealClient(metadata: { meta }, transport: Failing()).selectTab(chatTabRequest(workspace: local([chatA]), agent: chatA)!)
        #expect(!down.ok && !down.summary.contains("SECRET-TOKEN"))
    }

    @Test func terminalRevealStillSendsItsOwnMethod() async {
        let fake = FakeTransport { req in
            let id = JSON.parse(req)!["id"].string
            return [Data(#"{"id":"\#(id)","ok":true,"result":{"reveal":{"navigated":true}}}"#.utf8)]
        }
        let client = RevealClient(metadata: { meta }, transport: fake)
        let out = await client.reveal(RevealTarget(worktreeId: "w", tabId: "t", leafId: "l", executionHostId: "local"))
        #expect(out == .navigated)
        #expect(JSON.parse(fake.sent[0])!["method"].string == "terminal.reveal")
    }
}
