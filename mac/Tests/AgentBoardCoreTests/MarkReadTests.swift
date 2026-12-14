import Foundation
import Testing
@testable import AgentBoardCore

/// "Mark workspace as read": the workspace flag through the CLI, every chat's read mark on the host that runs it.
@Suite struct MarkReadTests {
    typealias FakeOrca = OpeningTests.FakeOrca

    final class Calls: @unchecked Sendable {
        let lock = NSLock()
        var args: [[String]] = []
    }

    func cli(_ calls: Calls, fails: String? = nil) -> CliRunner {
        CliRunner(fake: { args in
            calls.lock.withLock { calls.args.append(args) }
            return fails.map { .failure($0) } ?? .result(JSON.parse(Data("{}".utf8))!)
        })
    }

    let chat = BoardAgent(id: "a", orcaSessionId: "s1", paneKey: "structured-agent-session-s1:leaf-1", kind: .chat, state: .done, unread: true)
    let term = BoardAgent(id: "t", paneKey: "tab-1:leaf-1", kind: .terminal)
    func ws(env: String = "local", host: String = LOCAL_HOST, _ agents: [BoardAgent]) -> BoardWorkspace {
        BoardWorkspace(id: "\(host)|r::/w", host: host, env: env, worktreeId: "r::/w", selector: "id:r::/w", repo: "shop", name: "main",
                       agents: agents)
    }

    @Test func requestReadsEveryPaneOnce() throws {
        let r = try #require(chatReadRequest(ws([chat, term, chat, BoardAgent(id: "x", kind: .terminal)])))
        #expect(r.paneKeys == ["structured-agent-session-s1:leaf-1", "tab-1:leaf-1"])
        #expect(ChatReadRequest.method == "agentActivity.setRead")
        #expect(r.params["read"] as? Bool == true && r.params["paneKeys"] as? [String] == r.paneKeys)
        #expect(chatReadRequest(ws([])) == nil)
    }

    @Test func requestIsCappedAtOrcasLimit() throws {
        let many = (0..<600).map { BoardAgent(id: "\($0)", paneKey: "tab-\($0):leaf", kind: .terminal) }
        #expect(try #require(chatReadRequest(ws(many))).paneKeys.count == ChatReadRequest.maxPanes)
    }

    @Test func clearsTheFlagThenTheChats() async {
        let calls = Calls(), o = FakeOrca()
        let r = await markWorkspaceRead(ws(env: "Server", host: "Server", [chat, term]), cli: cli(calls), via: o)
        #expect(calls.args == [["worktree", "set", "--environment", "Server", "--worktree", "id:r::/w", "--read"]])
        #expect(o.calls == ["read:Server:structured-agent-session-s1:leaf-1,tab-1:leaf-1"])
        #expect(r.ok && r.toast == BoardToast("Marked shop/main read", .success))
    }

    @Test func noAgentsIsTheFlagOnly() async {
        let calls = Calls(), o = FakeOrca()
        let r = await markWorkspaceRead(ws([]), cli: cli(calls), via: o)
        #expect(calls.args.count == 1 && o.calls.isEmpty && r.ok)
    }

    @Test func chatsThatStayUnreadWarn() async {
        let calls = Calls(), o = FakeOrca()
        o.readError = "Server is not connected over OrcaLink"
        let r = await markWorkspaceRead(ws([chat]), cli: cli(calls), via: o)
        #expect(!r.ok && r.toast == BoardToast("Marked shop/main read, but its chats stay unread: Server is not connected over OrcaLink", .warning))
        let none = await markWorkspaceRead(ws([chat]), cli: cli(calls), via: nil)
        #expect(none.toast.tone == .warning)
    }

    @Test func aFailedFlagStopsThere() async {
        let calls = Calls(), o = FakeOrca()
        let r = await markWorkspaceRead(ws([chat]), cli: cli(calls, fails: "boom"), via: o)
        #expect(!r.ok && r.toast == BoardToast("Could not mark shop/main read: boom", .danger) && o.calls.isEmpty)
        let noCli = await markWorkspaceRead(ws([chat]), cli: nil, via: o)
        #expect(noCli.toast.tone == .danger && o.calls.isEmpty)
    }
}
