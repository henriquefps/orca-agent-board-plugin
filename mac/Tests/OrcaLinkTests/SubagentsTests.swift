import Foundation
import Testing
@testable import OrcaLink

// Shapes from Orca's `OrchestrationSessionWorker` and `AgentSessionBackgroundTaskState` (src/shared), invented values.
@Suite struct SubagentsTests {
    @Test func workerReadsEveryField() {
        let w = ChatWorker(LinkJSON([
            "dispatchId": "ctx_1", "taskId": "task_1", "runId": "run_1", "title": "Payment step", "agent": "claude",
            "state": "working", "activity": "blocked", "liveness": "live", "host": "remote", "hostEnvironmentId": "env-1",
            "worktreeId": "repo::/srv/pay", "address": "orca_session_id:s1", "paneKey": NSNull(), "chatSessionId": "s1",
            "startedAt": 1_797_000_000_000, "settledAt": NSNull(),
        ] as [String: Any]))
        #expect(w.dispatchId == "ctx_1" && w.title == "Payment step" && w.agent == "claude" && w.host == "remote")
        #expect(w.hostEnvironmentId == "env-1" && w.worktreeId == "repo::/srv/pay" && w.chatSessionId == "s1")
        #expect(w.startedAt == 1_797_000_000_000 && w.settledAt == nil)
        #expect(w.running && w.waiting)
    }

    @Test func workerStates() {
        func w(_ f: [String: Any]) -> ChatWorker { ChatWorker(LinkJSON(["dispatchId": "d", "title": "t"].merging(f) { $1 })) }
        #expect(w(["state": "working"]).running && !w(["state": "working"]).waiting)
        #expect(w(["state": "working", "pendingQuestion": true]).waiting)
        #expect(w(["state": "unverifiable"]).running)
        #expect(!w(["state": "completed", "settledAt": 5]).running && w(["state": "completed", "settledAt": 5]).settledAt == 5)
        // An older host: no activity, no host.
        let old = w(["state": "working"])
        #expect(old.activity == nil && old.host == "local" && old.agent == nil)
    }

    @Test func tasksFromFrames() {
        let roster: [String: Any] = ["state": "monitoring", "workerDock": ["revision": "7", "open": true],
                                     "tasks": [["id": "a1", "kind": "agent", "description": "Find the checkout tests", "state": "working", "startedAt": 10],
                                               ["id": "c1", "kind": "command", "name": "npm test"]]]
        let t = ChatTasks(frame: LinkJSON(["type": "batch", "backgroundTasks": roster]))
        #expect(t?.dockRevision == "7")
        #expect(t?.tasks.map(\.id) == ["a1", "c1"] && t?.tasks[0].title == "Find the checkout tests" && t?.tasks[1].title == "npm test")
        #expect(t?.tasks.map(\.kind) == ["agent", "command"] && t?.tasks[0].startedAt == 10 && t?.tasks[1].state == nil)
        // Absent keeps the roster; null clears it.
        #expect(ChatTasks(frame: LinkJSON(["type": "batch"])) == nil)
        #expect(ChatTasks(frame: LinkJSON(["backgroundTasks": NSNull()])) == ChatTasks())
    }

    // Every live kind Orca sends (agent, workflow, command, monitor, unknown); finished ones (`settledTasks`) are not.
    @Test func everyLiveKindNotTheSettledOnes() throws {
        let roster: [String: Any] = [
            "state": "monitoring", "supportsTaskStop": true,
            "tasks": [["id": "c1", "kind": "command", "description": "npm run dev", "state": "working", "startedAt": 1, "stoppable": true],
                      ["id": "m1", "kind": "monitor", "description": "Watch the deploy", "state": "monitoring", "startedAt": 2],
                      ["id": "a1", "kind": "agent", "description": "Explore", "state": "waiting"],
                      ["id": "w1", "kind": "workflow", "name": "review", "state": "blocked"],
                      ["id": "u1", "kind": "mystery"]],
            "settledTasks": [["id": "c0", "kind": "command", "description": "npm test", "state": "done"]],
        ]
        let t = try #require(ChatTasks(frame: LinkJSON(["backgroundTasks": roster])))
        #expect(t.tasks.map(\.id) == ["c1", "m1", "a1", "w1", "u1"])
        #expect(t.tasks.map(\.kind) == ["command", "monitor", "agent", "workflow", "mystery"])
        #expect(t.tasks.map(\.state) == ["working", "monitoring", "waiting", "blocked", nil] && t.tasks[3].title == "review")
        // Only settled ones: nothing runs.
        #expect(ChatTasks(frame: LinkJSON(["backgroundTasks": ["state": "monitoring", "tasks": [], "settledTasks": [["id": "c0", "kind": "command"]]]]))?.tasks == [])
    }

    // The host says work runs that it doesn't list: one task of unknown kind stands for it, so the pill still shows.
    @Test func unlistedWorkStillCounts() throws {
        let only = try #require(ChatTasks(frame: LinkJSON(["backgroundTasks": ["state": "monitoring", "incomplete": true]])))
        #expect(only.tasks.map(\.kind) == ["unknown"] && only.tasks[0].title == "")
        let listed = try #require(ChatTasks(frame: LinkJSON(["backgroundTasks": ["state": "monitoring", "incomplete": true, "tasks": [["id": "c1", "kind": "command"]]]])))
        #expect(listed.tasks.map(\.id) == ["c1"])
    }

    @Test func framesCarryTheRoster() {
        let roster: [String: Any] = ["state": "monitoring", "tasks": [["id": "a1", "kind": "agent", "description": "x"]]]
        guard case .batch(_, _, _, _, _, let tasks) = ChatFrame(LinkJSON(["type": "batch", "batch": ["items": []], "backgroundTasks": roster])) else {
            Issue.record("not a batch"); return
        }
        #expect(tasks?.tasks.count == 1)
        guard case .page(let p) = ChatFrame(LinkJSON(["type": "snapshot", "page": ["items": []], "fence": 1, "backgroundTasks": roster])) else {
            Issue.record("not a page"); return
        }
        #expect(p.tasks?.tasks.first?.id == "a1")
        guard case .batch(_, _, _, _, _, let none) = ChatFrame(LinkJSON(["type": "batch", "batch": ["items": []]])) else { return }
        #expect(none == nil)
    }

    // The host's `sessionWorkers` leaves out what it sent to a paired server; the chat's Run lists it (`workerList`
    // with `includeRemote`: rows with a `server`, no title) and its Tasks title it.
    @Test func remoteWorkersFromTheRun() {
        let server: [String: Any] = ["environmentId": "env-2", "name": "Linux box", "asOf": "2026-12-15T03:01:27Z"]
        let rows = [
            ["dispatchId": "ctx_open", "taskId": "task_a", "runId": "run_1", "dispatchStatus": "dispatched", "workerState": "ready", "server": server, "resource": NSNull()],
            ["dispatchId": "ctx_done", "taskId": "task_b", "runId": "run_1", "dispatchStatus": "completed", "workerState": "succeeded", "server": server],
            ["dispatchId": "ctx_local", "taskId": "task_c", "runId": "run_1", "dispatchStatus": "dispatched", "workerState": "ready"],
            ["dispatchId": "ctx_listed", "taskId": "task_d", "runId": "run_1", "dispatchStatus": "dispatched", "server": server],
            ["dispatchId": "ctx_untitled", "taskId": "task_x", "runId": "run_1", "dispatchStatus": "pending", "server": server],
        ].map { LinkJSON($0) }
        let tasks = [LinkJSON(["id": "task_a", "task_title": "Fix the pill", "display_name": "Fix the pill", "created_at": "2026-12-15 02:30:37"] as [String: Any])]
        let ws = runRemoteWorkers(run: "run_1", rows: rows, tasks: tasks, known: ["ctx_listed"])
        #expect(ws.map(\.dispatchId) == ["ctx_open", "ctx_untitled"])
        #expect(ws[0].title == "Fix the pill" && ws[0].host == "remote" && ws[0].hostEnvironmentId == "env-2" && ws[0].running)
        #expect(ws[0].startedAt == 1_797_301_837_000 && ws[0].runId == "run_1" && ws[0].worktreeId == nil)
        #expect(ws[1].title == "ctx_untitled" && ws[1].startedAt == 0)
    }

    @Test func runsOfTheListedWorkers() {
        func w(_ d: String, _ r: String?) -> ChatWorker { var x = ChatWorker(LinkJSON(["dispatchId": d, "title": "t"])); x.runId = r; return x }
        #expect(chatRuns([w("a", "run_2"), w("b", nil), w("c", "run_2"), w("d", "run_1"), w("e", "run_0")]) == ["run_2", "run_1"])
        #expect(chatRuns([]).isEmpty)
        #expect(orcaEpochMs("2026-12-15T02:30:37Z") == 1_797_301_837_000 && orcaEpochMs("") == 0)
    }

    @Test func homeFromWorkerShow() {
        let show = LinkJSON([
            "dispatchId": "ctx_open", "worktreeId": "repo::/home/me/wt", "startOptions": ["agent": "claude"],
            "effects": [["kind": "worktree", "id": "repo::/home/me/wt", "action": "created_child"],
                        ["kind": "terminal", "role": "agent", "id": "structworker_1", "sessionId": "chat-9", "action": "created"]],
        ] as [String: Any])
        #expect(ChatWorkerHome(show: show) == ChatWorkerHome(worktreeId: "repo::/home/me/wt", chatSessionId: "chat-9", agent: "claude"))
        #expect(ChatWorkerHome(show: LinkJSON(["worktreeId": "x"])) == ChatWorkerHome(worktreeId: "x", chatSessionId: nil, agent: nil))
    }

    // A chat whose workers all run on a paired server: no host call names its Runs, its own `worker-start` calls do.
    @Test func workerStartsFromTheChatsSteps() {
        func step(_ command: String, _ out: String?, kind: String = "tool-call") -> ChatItem {
            var body: [String: Any] = ["kind": kind, "name": "Bash", "input": ["command": command]]
            if let out { body["output"] = ["head": out] }
            return ChatItem(LinkJSON(["itemId": "i", "body": body] as [String: Any]))
        }
        let json = step("orca orchestration worker-start --on build-box --repo name:shop --json",
                        #"{"ok":true,"result":{"dispatchId":"ctx_82f9","taskId":"task_c7","runId":"run_d194","state":"ready"}}"#)
        #expect(json.workerStart == ChatStart(dispatchId: "ctx_82f9", runId: "run_d194"))
        let text = step("orca-ide orchestration worker-start --spec \"Fix it\"", "Worker ctx_1e37 [ready] for task_23a0\nNext: end your turn.")
        #expect(text.workerStart == ChatStart(dispatchId: "ctx_1e37", runId: nil))
        // A refused start, a call still running, another command that prints a Dispatch: none.
        #expect(step("orca orchestration worker-start --json", #"{"ok":false,"error":{"code":"invalid_argument"}}"#).workerStart == nil)
        #expect(step("orca orchestration worker-start --json", nil).workerStart == nil)
        #expect(step("orca orchestration worker-show --dispatch ctx_1e37 --json", #"{"result":{"dispatchId":"ctx_1e37"}}"#).workerStart == nil)
        #expect(ChatItem(LinkJSON(["itemId": "m", "body": ["kind": "message", "role": "assistant",
                                                           "blocks": [["type": "text", "text": "worker-start: Worker ctx_1 [ready]"]]]] as [String: Any])).workerStart == nil)
    }
}
