import Foundation

// The work a chat started that runs elsewhere: the Orca workers it dispatched (`orchestration.sessionWorkers`, what
// Orca's own composer tray and its phone's worker strip read) and its in-session background tasks (the agent's own
// subagent calls, the `backgroundTasks` roster its stream carries). Read tolerantly, as the chat's other models.

extension ChatMethod {
    /// The workers a chat dispatched, newest 50, from the host that runs the chat. No capability: an older host
    /// answers `method_not_found` and the board falls back to the chat's child workspaces.
    public static let sessionWorkers = "orchestration.sessionWorkers"
}

/// One worker a chat dispatched (`OrchestrationSessionWorker`).
public struct ChatWorker: Codable, Equatable, Sendable {
    public var dispatchId: String
    /// The task's title, else its display name.
    public var title: String
    /// `claude`, `codex`…; nil when the host never named one.
    public var agent: String?
    /// The Dispatch's lifecycle: `working`, `completed`, `failed`, `stopped`, `unverifiable`.
    public var state: String
    /// The agent's own state while it runs: `working`, `blocked`, `waiting`, `done`, `unknown` (nil from older hosts).
    public var activity: String?
    /// It asked its coordinator and has no answer yet.
    public var pendingQuestion: Bool
    /// `local` or `remote`, relative to the host that answered.
    public var host: String
    /// The paired server a remote worker runs on, as the answering host names it.
    public var hostEnvironmentId: String?
    public var worktreeId: String?
    /// Its chat's session id, when it runs in a structured chat.
    public var chatSessionId: String?
    /// Epoch ms.
    public var startedAt: Int64
    public var settledAt: Int64?

    public init(_ j: LinkJSON) {
        dispatchId = j["dispatchId"].string
        title = j["title"].optString ?? j["dispatchId"].string
        agent = j["agent"].optString
        state = j["state"].optString ?? "unverifiable"
        activity = j["activity"].optString
        pendingQuestion = j["pendingQuestion"].isTrue
        host = j["host"].optString ?? "local"
        hostEnvironmentId = j["hostEnvironmentId"].optString
        worktreeId = j["worktreeId"].optString
        chatSessionId = j["chatSessionId"].optString
        startedAt = j["startedAt"].int
        settledAt = j["settledAt"].isNull ? nil : j["settledAt"].int
    }

    /// Its Dispatch is open, or out of contact and so possibly open (Orca's `sessionWorkerIsRunning`).
    public var running: Bool { state == "working" || state == "unverifiable" }
    /// It stopped for a prompt of its own, or for an answer from its coordinator.
    public var waiting: Bool { running && (activity == "waiting" || activity == "blocked" || pendingQuestion) }
}

/// One in-session background task (`AgentSessionBackgroundTask`): a subagent call, a workflow, a shell command or a
/// monitor the agent left running.
public struct ChatTask: Codable, Equatable, Sendable {
    public var id: String
    /// `agent`, `workflow`, `command`, `monitor`, `unknown`.
    public var kind: String
    /// What the agent called it (its description), else the provider's name.
    public var title: String
    /// `working`, `monitoring`, `waiting`, `blocked`, `done`, `idle`, `unverifiable` (nil from older hosts).
    public var state: String?
    /// Host epoch ms when it was first seen.
    public var startedAt: Int64?

    public init(_ j: LinkJSON) {
        id = j["id"].string
        kind = j["kind"].optString ?? "unknown"
        title = j["description"].optString ?? j["name"].optString ?? ""
        state = j["state"].optString
        startedAt = j["startedAt"].isNull ? nil : j["startedAt"].int
    }

    /// A subagent: the agent's own subagent or workflow call (shell commands and monitors are not).
    public var isSubagent: Bool { kind == "agent" || kind == "workflow" }
}

/// A chat's background roster as its stream last said (`backgroundTasks`): the live tasks, and the revision of its
/// worker dock (it changes when a worker starts, settles or changes state, so the workers are read again).
public struct ChatTasks: Codable, Equatable, Sendable {
    public var tasks: [ChatTask]
    public var dockRevision: String?

    public init(tasks: [ChatTask] = [], dockRevision: String? = nil) { self.tasks = tasks; self.dockRevision = dockRevision }

    /// `j` holds `backgroundTasks`: nil when it is absent (unchanged); empty when it is null (none).
    public init?(frame j: LinkJSON) {
        guard j.object.keys.contains("backgroundTasks") else { return nil }
        let b = j["backgroundTasks"]
        tasks = b["state"].string == "monitoring" ? b["tasks"].array.map(ChatTask.init) : []
        dockRevision = b["workerDock"]["revision"].optString
    }
}

extension OrcaLinkConnection {
    /// The workers chat `sessionId` dispatched, newest first as the host lists them.
    public func chatWorkers(_ sessionId: String) async throws -> [ChatWorker] {
        try await call(ChatMethod.sessionWorkers, params: ["session": sessionId], timeout: 20)["workers"].array.map(ChatWorker.init)
    }
}
