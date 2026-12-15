import AgentBoardCore
import Foundation
import NIOEmbedded
import OrcaLink
import Testing
@testable import EngineKit

/// The chat's subagents: its workers placed on the board, the fallback to child workspaces, and what the browser gets.
extension ChatTests {
    static let now: Int64 = 1_797_000_000_000

    func worker(_ f: [String: Any]) -> ChatWorker {
        ChatWorker(LinkJSON(["dispatchId": "d", "title": "T", "state": "working", "host": "local", "startedAt": 5].merging(f) { $1 }))
    }

    @Test func workersArePlacedOnTheBoard() async throws {
        let snap = demoSnapshot(now: Self.now)
        let ws = try await DemoChat.shared.chatWorkers("c-main-new")
        let vms = subagentWorkers(ws, host: LOCAL_HOST, snap)
        let cart = try #require(vms.first { $0.title == "Cart totals" })
        #expect(cart.state == "working" && cart.machine == LOCAL_HOST && cart.key?.hasSuffix("c-cart") == true && cart.kind == "worker")
        let pay = try #require(vms.first { $0.title == "Payment step" })
        #expect(pay.state == "waiting" && pay.machine == "Build server" && pay.key?.hasSuffix("c-pay") == true)
        let copy = try #require(vms.first { $0.title == "Copy for the empty cart" })
        #expect(copy.state == "done" && copy.machine == LOCAL_HOST && copy.key == nil && copy.endedAt != nil)
        // A machine the phone's chat can't reach gives no key.
        #expect(subagentWorkers(ws, host: LOCAL_HOST, snap) { $0.host == LOCAL_HOST }.first { $0.title == "Payment step" }?.key == nil)
    }

    @Test func workersWithoutACardStillName() {
        let snap = demoSnapshot(now: Self.now)
        // By worktree id only; a remote one found through its environment; a failed one.
        let vms = subagentWorkers([worker(["worktreeId": "repo-shop::/home/dev/code/web-shop-cart"]),
                                   worker(["host": "remote", "hostEnvironmentId": "env-1"]),
                                   worker(["state": "stopped", "settledAt": 9]),
                                   worker(["state": "working", "pendingQuestion": true])], host: LOCAL_HOST, snap)
        #expect(vms[0].key?.hasSuffix("c-cart") == true && vms[0].machine == LOCAL_HOST)
        #expect(vms[1].machine == "Build server" && vms[1].key == nil)
        #expect(vms[2].state == "failed" && vms[2].endedAt == 9)
        #expect(vms[3].state == "waiting")
        // No title from its host (its Task is on the paired server): its chat's title and agent.
        let untitled = subagentWorkers([worker(["dispatchId": "ctx_9", "title": "ctx_9", "worktreeId": "repo-shop::/home/dev/code/web-shop-cart"])], host: LOCAL_HOST, snap)
        let cart = snap.workspaces.first { $0.worktreeId == "repo-shop::/home/dev/code/web-shop-cart" }?.agents.first { structuredSessionId($0) != nil }
        #expect(untitled[0].title == cart?.title && untitled[0].title != "ctx_9" && untitled[0].agent == cart?.agent)
    }

    @Test func olderHostsListTheChildWorkspaces() throws {
        let snap = demoSnapshot(now: Self.now)
        let f = family(snap.workspaces)
        let main = try #require(snap.workspaces.first { $0.agents.contains { $0.title == "Checkout redesign" } })
        let newest = try #require(latestOf(main))
        let kids = subagentChildren(chatKey: newest.id, workspaceId: main.id, f)
        #expect(Set(kids.map(\.title)) == ["Cart totals", "Payment step"])
        #expect(kids.first { $0.title == "Payment step" }?.state == "waiting")
        #expect(kids.first { $0.title == "Cart totals" }?.state == "working" && kids.allSatisfy { $0.kind == "child" })
        // Only the workspace's newest chat lists them.
        let older = try #require(main.agents.last)
        #expect(subagentChildren(chatKey: older.id, workspaceId: main.id, f).isEmpty)
    }

    @Test func theBrowserGetsTasksAndWorkers() async throws {
        let host = FakeChatHost()
        var page = FakeChatHost.page(["m1"])
        page.tasks = ChatTasks(frame: LinkJSON(["backgroundTasks": ["state": "monitoring", "workerDock": ["revision": "1", "open": true],
                                                                    "tasks": [["id": "a1", "kind": "agent", "description": "Explore"],
                                                                              ["id": "c1", "kind": "command", "description": "npm test"]]]]))
        host.snapshots = [page]
        let (s, ch, id, _) = try await openOnFake(host)
        _ = try await lines(ch, wait: 200_000_000)
        #expect(host.workerReads == 1, "read once as the chat opens (none yet: nothing sent)")

        // A new dock revision reads them again, with the roster's subagents.
        host.workers = [worker(["dispatchId": "w1", "title": "Worker one"])]
        let roster = ChatTasks(frame: LinkJSON(["backgroundTasks": ["state": "monitoring", "workerDock": ["revision": "2", "open": true],
                                                                    "tasks": [["id": "a2", "kind": "workflow", "description": "Review"],
                                                                              ["id": "c2", "kind": "monitor", "description": "logs"]]]]))
        host.emit(0, .batch(items: [], removed: [], fence: 2, queued: nil, working: nil, tasks: roster))
        let got = try await lines(ch) { ls in self.frames(ls).contains { $0["workers"] != nil } }
        #expect(frames(got).first { $0["tasks"] != nil }?["tasks"]?.array?.compactMap { $0["id"]?.string } == ["a2"], "subagents only")
        #expect(frames(got).first { $0["workers"] != nil }?["workers"]?.array?.compactMap { $0["title"]?.string } == ["Worker one"])

        // A new board reads them again; the browser hears only a change.
        host.workers = [worker(["dispatchId": "w1", "title": "Worker one"]), worker(["dispatchId": "w2", "title": "Worker two"])]
        s.chats.boardChanged()
        let again = try await lines(ch) { ls in self.frames(ls).contains { $0["workers"] != nil } }
        #expect(frames(again).first { $0["workers"] != nil }?["workers"]?.array?.count == 2)
        s.chats.boardChanged()
        let same = try await lines(ch, wait: 300_000_000)
        #expect(!frames(same).contains { $0["workers"] != nil })
        s.closed(id)
    }

    @Test func aHostWithoutDispatchesFallsBackOnce() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        host.workersError = RPCError(code: "method_not_found", message: "no")
        let (s, ch, id, _) = try await openOnFake(host)
        _ = try await lines(ch, wait: 300_000_000)
        s.chats.boardChanged()
        _ = try await lines(ch, wait: 300_000_000)
        #expect(host.workerReads == 1, "the host is not asked again")
        s.closed(id)
    }

    // A worker the chat's host sent to a paired server comes with no worktree or chat: the machine that runs it places
    // it on the board, asked once.
    @Test func aWorkerOnAPairedServerIsPlacedByTheMachineThatRunsIt() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        host.workers = [ChatWorker(dispatchId: "ctx_r", runId: "run_1", title: "Remote work", state: "working", host: "remote",
                                   hostEnvironmentId: "env-elsewhere", startedAt: 5)]
        host.homes["ctx_r"] = ChatWorkerHome(worktreeId: "repo-shop::/home/dev/code/web-shop-cart", chatSessionId: nil, agent: "codex")
        let (s, ch, id, _) = try await openOnFake(host)
        let got = try await lines(ch) { ls in self.frames(ls).contains { $0["workers"] != nil } }
        let w = try #require(frames(got).first { $0["workers"] != nil }?["workers"]?.array?.first)
        #expect(w["title"]?.string == "Remote work" && w["state"]?.string == "working" && w["agent"]?.string == "codex")
        #expect(w["machine"]?.string == LOCAL_HOST && w["key"]?.string?.hasSuffix("c-cart") == true)
        let asked = host.homeReads
        s.chats.boardChanged()
        _ = try await lines(ch, wait: 300_000_000)
        #expect(host.homeReads == asked, "placed once")
        s.closed(id)
    }
}
