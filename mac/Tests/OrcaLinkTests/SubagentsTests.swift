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
        #expect(t?.tasks.map(\.isSubagent) == [true, false] && t?.tasks[0].startedAt == 10)
        // Absent keeps the roster; null clears it.
        #expect(ChatTasks(frame: LinkJSON(["type": "batch"])) == nil)
        #expect(ChatTasks(frame: LinkJSON(["backgroundTasks": NSNull()])) == ChatTasks())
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
}
