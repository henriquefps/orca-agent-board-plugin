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
        let ws = try await DemoChat.shared.chatWorkers("c-main-new", started: [])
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
        #expect(frames(got).first { $0["tasks"] != nil }?["tasks"]?.array?.compactMap { $0["id"]?.string } == ["a2", "c2"], "every kind")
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

    // A host with workflows' phases and finished work, as Orca sends them to a client that declares both capabilities: the
    // phone gets the workflow once with its phases, what finished beside it, and whether the person wrote since. A host
    // without them sends what it always did.
    @Test func theBrowserGetsWorkflowsAndFinishedWork() async throws {
        func view(_ id: String, _ kind: String, _ more: [String: Any]) -> [String: Any] {
            ["id": "child-\(id)", "providerId": id, "kind": kind, "description": id, "state": "working", "membership": "live", "firstObservedAt": 10, "observedAt": 20,
             "stoppable": true, "invocation": ["invocationId": id, "generation": 1]].merging(more) { $1 }
        }
        let ended: [String: Any] = ["state": "done", "membership": "settled", "settledAt": 90]
        let tree: [String: Any] = ["phases": [["index": 1, "title": "Review", "total": 7, "done": 3, "failed": 1, "queued": 2]],
                                   "agents": [["index": 4, "label": "Tone", "phaseIndex": 1, "state": "running", "model": "claude-sonnet-5-5", "toolName": "Read", "activity": "a.ts",
                                               "tokens": 900, "startedAt": 15, "agentId": "a4"],
                                              ["index": 5, "label": "Prices", "phaseIndex": 1, "state": "failed", "durationMs": 7, "error": "Overloaded"]]]
        func roster(_ more: [String: Any]) -> ChatTasks? {
            ChatTasks(frame: LinkJSON(["backgroundTasks": ["state": "monitoring", "tasks": [["id": "run", "kind": "workflow", "description": "run", "state": "working"],
                                                                                           ["id": "sh", "kind": "command", "description": "npm test"]]].merging(more) { $1 }]))
        }
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        let (s, ch, id, _) = try await openOnFake(host)
        host.emit(0, .batch(items: [], removed: [], fence: 2, queued: nil, working: nil, tasks: roster([:])))
        let old = try #require(frames(try await lines(ch) { ls in self.frames(ls).contains { $0["tasks"] != nil } }).first { $0["tasks"] != nil })
        #expect(old["finished"] == nil && old["tasks"]?.array?.allSatisfy { $0["run"] == nil } == true, "an older host: today's rows, nothing new")

        let finished = [view("audit", "workflow", ended.merging(["outcome": "failed", "lastMessage": "Error: no pages", "workflow": tree]) { $1 }),
                        view("sub", "agent", ended.merging(["outcome": "succeeded"]) { $1 }),
                        // A subagent of the finished workflow: the workflow counts it.
                        view("inner", "agent", ended.merging(["outcome": "succeeded", "parentChildWorkId": "child-audit"]) { $1 })]
        func sent(_ lastSendAt: Int) async throws -> WireValue {
            host.emit(0, .batch(items: [], removed: [], fence: 2, queued: nil, working: nil,
                                tasks: roster(["children": [view("run", "workflow", ["workflow": tree]), view("sh", "command", [:])], "finishedRuns": finished, "lastSendAt": lastSendAt])))
            let got = try await lines(ch) { ls in self.frames(ls).contains { $0["finished"] != nil } }
            return try #require(frames(got).first { $0["finished"] != nil })
        }
        let f = try await sent(50)
        #expect(f["tasks"]?.array?.compactMap { $0["title"]?.string } == ["run", "npm test"], "the workflow is there once")
        let run = try #require(f["tasks"]?.array?.first?["run"])
        #expect(run["phases"]?.array?.first?["title"]?.string == "Review" && run["phases"]?.array?.first?["counts"]?["done"]?.int == 3)
        #expect(run["agents"]?.array?.first?["tool"]?.string == "Read" && run["agents"]?.array?.last?["error"]?.string == "Overloaded")
        #expect(f["finished"]?.array?.compactMap { $0["title"]?.string } == ["audit", "sub"])
        #expect(f["finished"]?.array?.first?["outcome"]?.string == "failed" && f["finished"]?.array?.first?["message"]?.string == "Error: no pages")
        #expect(f["finished"]?.array?.first?["seen"]?.bool == false)
        let after = try await sent(91)
        #expect(after["finished"]?.array?.first?["seen"]?.bool == true, "the person wrote after it ended")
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
        host.homes["ctx_r"] = ChatWorkerHome(worktreeId: "repo-shop::/home/dev/code/web-shop-cart", chatSessionId: nil, agent: "codex")
        let (s, ch, id, _) = try await openOnFake(host)
        _ = try await lines(ch, wait: 300_000_000)
        // Started after the chat opened: its frame can't land among the lines the open read.
        host.workers = [ChatWorker(dispatchId: "ctx_r", runId: "run_1", title: "Remote work", state: "working", host: "remote",
                                   hostEnvironmentId: "env-elsewhere", startedAt: 5)]
        s.chats.boardChanged()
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

    // A chat whose workers all run on a paired server: its host lists none, so the workers its own `worker-start`
    // calls printed go to the read, and a new one reads the workers again.
    @Test func aWorkerStartInTheChatReadsTheWorkersWithIt() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        let (s, ch, id, _) = try await openOnFake(host)
        _ = try await lines(ch, wait: 300_000_000)
        #expect(host.started.isEmpty)
        let reads = host.workerReads
        let start = ChatItem(LinkJSON(["itemId": "t1", "sequence": 2, "body": [
            "kind": "tool-call", "name": "Bash", "input": ["command": "orca orchestration worker-start --on build-box --json"],
            "output": ["head": #"{"ok":true,"result":{"dispatchId":"ctx_9a","taskId":"task_1","runId":"run_7b","state":"ready"}}"#],
        ]] as [String: Any]))
        host.workers = [ChatWorker(dispatchId: "ctx_9a", runId: "run_7b", title: "Remote work", state: "working", host: "remote",
                                   hostEnvironmentId: "env-elsewhere", startedAt: 5)]
        host.emit(0, .batch(items: [start], removed: [], fence: 2, queued: nil, working: nil))
        let got = try await lines(ch) { ls in self.frames(ls).contains { $0["workers"] != nil } }
        #expect(host.workerReads == reads + 1)
        #expect(host.started == [ChatStart(dispatchId: "ctx_9a", runId: "run_7b")])
        #expect(frames(got).first { $0["workers"] != nil }?["workers"]?.array?.first?["title"]?.string == "Remote work")
        // The same item again (its later revision) is no new start.
        host.emit(0, .batch(items: [start], removed: [], fence: 3, queued: nil, working: nil))
        _ = try await lines(ch, wait: 300_000_000)
        #expect(host.workerReads == reads + 1)
        s.closed(id)
    }

    // The start is older than the stream's first page: older history is read once for it.
    @Test func aWorkerStartOlderThanTheFirstPageIsFound() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m5", "m6"], hasOlder: true, oldest: 5)]
        let start: [String: Any] = ["itemId": "t1", "sequence": 1, "body": [
            "kind": "tool-call", "name": "Bash", "input": ["command": "orca orchestration worker-start --on build-box"],
            "output": ["head": "Worker ctx_4c [ready] for task_2"],
        ] as [String: Any]]
        host.older[5] = ChatPage(LinkJSON(["items": [start], "hasOlder": true, "window": ["oldest": ["epoch": "e", "sequence": 1]]] as [String: Any]))
        let (s, ch, id, _) = try await openOnFake(host)
        _ = try await lines(ch) { _ in !host.started.isEmpty }
        #expect(host.started == [ChatStart(dispatchId: "ctx_4c", runId: nil)])
        #expect(host.historyReads == 1, "it stops at the page that has one")
        s.chats.boardChanged()
        _ = try await lines(ch, wait: 300_000_000)
        #expect(host.historyReads == 1, "read once")
        s.closed(id)
    }
}
