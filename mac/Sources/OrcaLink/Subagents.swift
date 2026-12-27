import Foundation

// The work a chat started that runs elsewhere: the Orca workers it dispatched (`orchestration.sessionWorkers`, what
// Orca's own composer tray and its phone's worker strip read) and its in-session background tasks (the agent's own
// subagent calls, the `backgroundTasks` roster its stream carries). Read tolerantly, as the chat's other models.

extension ChatMethod {
    /// The workers a chat dispatched, newest 50, from the host that runs the chat. No capability: an older host
    /// answers `method_not_found` and the board falls back to the chat's child workspaces.
    public static let sessionWorkers = "orchestration.sessionWorkers"
    /// A Run's workers, with `includeRemote` those it sent to a paired server; and its Tasks (their titles).
    public static let workerList = "orchestration.workerList"
    public static let taskList = "orchestration.taskList"
    /// One Dispatch as the machine that runs it sees it: its worktree and its chat.
    public static let workerShow = "orchestration.workerShow"
}

/// One worker a chat dispatched (`OrchestrationSessionWorker`).
public struct ChatWorker: Codable, Equatable, Sendable {
    public var dispatchId: String
    public var runId: String?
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
        runId = j["runId"].optString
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

    public init(dispatchId: String, runId: String?, title: String, state: String, host: String, hostEnvironmentId: String?, startedAt: Int64) {
        self.dispatchId = dispatchId; self.runId = runId; self.title = title; self.state = state; self.host = host
        self.hostEnvironmentId = hostEnvironmentId; self.startedAt = startedAt
        agent = nil; activity = nil; pendingQuestion = false; worktreeId = nil; chatSessionId = nil; settledAt = nil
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
    /// Finished work only: how it ended (`succeeded`, `failed`, `cancelled`, `unknown`), when, and what it said last (a
    /// failed workflow: why).
    public var outcome: String?
    public var endedAt: Int64?
    public var message: String?
    /// The person sent something since it ended: its failures are no longer news.
    public var seen: Bool?
    /// A workflow's phases and agents.
    public var run: ChatRun?

    public init(_ j: LinkJSON) {
        id = j["id"].string
        kind = j["kind"].optString ?? "unknown"
        title = j["description"].optString ?? j["name"].optString ?? ""
        state = j["state"].optString
        startedAt = j["startedAt"].isNull ? nil : j["startedAt"].int
    }

    /// A child-work view (`AgentChildWorkView`), of `children` or `finishedRuns`. `lastSendAt`: the host's time of the
    /// person's latest message.
    init(view j: LinkJSON, lastSendAt: Int64?) {
        self.init(j)
        startedAt = j["firstObservedAt"].isNull ? nil : j["firstObservedAt"].int
        run = ChatRun(j["workflow"])
        guard j["membership"].string == "settled" else { return }
        state = "done"
        outcome = j["outcome"].optString ?? "unknown"
        endedAt = j["settledAt"].isNull ? j["observedAt"].int : j["settledAt"].int
        message = j["lastMessage"].optString.map { String($0.prefix(600)) }
        seen = lastSendAt.map { (endedAt ?? 0) <= $0 } ?? false
    }
}

/// What a workflow does, as its host counts it (`AgentChildWorkWorkflow`). lib.js reads it against how the run stands.
public struct ChatRun: Codable, Equatable, Sendable {
    /// Counts of every agent dispatched, those the list leaves out included; `queued` have not started.
    public struct Counts: Codable, Equatable, Sendable {
        public var total, done, failed, queued: Int64
        init(_ j: LinkJSON) { total = j["total"].int; done = j["done"].int; failed = j["failed"].int; queued = j["queued"].int }
    }
    public struct Phase: Codable, Equatable, Sendable {
        public var index: Int64
        /// Empty when the agent named none.
        public var title: String
        public var counts: Counts
    }
    public struct Agent: Codable, Equatable, Sendable {
        public var index: Int64
        public var label: String
        /// Its phase's `index`; nil outside every phase.
        public var phase: Int64?
        /// `queued`, `running`, `done`, `failed`.
        public var state: String
        public var model: String?
        /// While it runs: the tool it ran last, and what that call said it does.
        public var tool: String?
        public var activity: String?
        public var tokens: Int64?
        /// Host epoch ms.
        public var startedAt: Int64?
        /// Once it ended.
        public var durationMs: Int64?
        public var error: String?
    }
    public var phases: [Phase]
    public var agents: [Agent]
    /// The agents outside every phase; nil from a host that doesn't count them.
    public var unphased: Counts?

    init?(_ j: LinkJSON) {
        guard !j.isNull else { return nil }
        func int(_ v: LinkJSON) -> Int64? { v.isNull ? nil : v.int }
        phases = j["phases"].array.map { Phase(index: $0["index"].int, title: $0["title"].string, counts: Counts($0)) }
        agents = j["agents"].array.map { a in
            Agent(index: a["index"].int, label: a["label"].string, phase: int(a["phaseIndex"]), state: a["state"].string, model: a["model"].optString,
                  tool: a["toolName"].optString, activity: a["activity"].optString, tokens: int(a["tokens"]), startedAt: int(a["startedAt"]),
                  durationMs: int(a["durationMs"]), error: a["error"].optString)
        }
        unphased = j["unphased"].isNull ? nil : Counts(j["unphased"])
    }
}

/// A chat's background roster as its stream last said (`backgroundTasks`): the live tasks, the finished work still worth
/// reaching, and the revision of its worker dock (it changes when a worker starts, settles or changes state, so the
/// workers are read again). `tasks` holds every live one: hosts that also send their child-work views (`children`) derive
/// `tasks` from them for every reader; a workflow's view, with its phases, stands for its task.
public struct ChatTasks: Codable, Equatable, Sendable {
    public var tasks: [ChatTask]
    /// Subagents that ended well, until the person's next message, and ended workflows, kept past it (`finishedRuns`). Empty
    /// from a host without them: its `settledTasks` are left out, as Orca mobile does.
    public var finished: [ChatTask]
    public var dockRevision: String?

    public init(tasks: [ChatTask] = [], finished: [ChatTask] = [], dockRevision: String? = nil) {
        self.tasks = tasks; self.finished = finished; self.dockRevision = dockRevision
    }

    /// `j` holds `backgroundTasks`: nil when it is absent (unchanged); empty when it is null (none).
    public init?(frame j: LinkJSON) {
        guard j.object.keys.contains("backgroundTasks") else { return nil }
        let b = j["backgroundTasks"], monitoring = b["state"].string == "monitoring"
        let lastSendAt = b["lastSendAt"].isNull ? nil : b["lastSendAt"].int
        let runs = monitoring ? b["children"].array.filter { !$0["workflow"].isNull } : []
        let drawn = Set(runs.compactMap { $0["providerId"].optString })
        let views = runs.map { ChatTask(view: $0, lastSendAt: lastSendAt) }
        tasks = views.filter { $0.outcome == nil } + (monitoring ? b["tasks"].array.map(ChatTask.init).filter { !drawn.contains($0.id) } : [])
        // The host says work runs that it doesn't list (`incomplete`): one task of unknown kind stands for it.
        if tasks.isEmpty, monitoring, b["incomplete"].isTrue { tasks = [ChatTask(LinkJSON(["id": "unlisted", "kind": "unknown"]))] }
        // A subagent that finished under a workflow is counted by the workflow, as in Orca.
        let ended = monitoring ? b["finishedRuns"].array : []
        let agents = Set(ended.filter { $0["workflow"].isNull }.map { $0["id"].string })
        finished = views.filter { $0.outcome != nil } + ended.filter { v in !v["workflow"].isNull || v["parentChildWorkId"].optString.map(agents.contains) ?? true }
            .map { ChatTask(view: $0, lastSendAt: lastSendAt) }.filter { $0.outcome != nil }
        dockRevision = b["workerDock"]["revision"].optString
    }
}

/// A worker the chat started, as its own `worker-start` call printed it: its Dispatch, and its Run when the output
/// was `--json`.
public struct ChatStart: Equatable, Sendable {
    public var dispatchId: String
    public var runId: String?
    public init(dispatchId: String, runId: String?) { self.dispatchId = dispatchId; self.runId = runId }
}

extension ChatItem {
    /// The worker this step started: a shell call of `orchestration worker-start` whose output names its Dispatch
    /// (`--json`: `"dispatchId":"ctx_…"` and `"runId"`; else `Worker ctx_… [state]`).
    public var workerStart: ChatStart? {
        guard kind == "tool-call", summary?.contains("worker-start") == true, let out = output else { return nil }
        guard let d = firstCapture(out, #""dispatchId"\s*:\s*"(ctx_[0-9a-f]+)""#) ?? firstCapture(out, #"Worker (ctx_[0-9a-f]+) \["#) else { return nil }
        return ChatStart(dispatchId: d, runId: firstCapture(out, #""runId"\s*:\s*"(run_[0-9a-f]+)""#))
    }
}

func firstCapture(_ s: String, _ pattern: String) -> String? {
    guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
          let r = Range(m.range(at: 1), in: s) else { return nil }
    return String(s[r])
}

/// Dispatch → Run, as the host's `workerShow` said.
final class RunMemo: @unchecked Sendable {
    private let lock = NSLock()
    private var runs: [String: String] = [:]
    func get(_ d: String) -> String? { lock.withLock { runs[d] } }
    func set(_ d: String, _ r: String) { lock.withLock { runs[d] = r } }
}

/// Where a worker runs, as its own machine says (`orchestration.workerShow`).
public struct ChatWorkerHome: Equatable, Sendable {
    public var worktreeId: String?
    /// Its chat's session id, when it runs in a structured chat.
    public var chatSessionId: String?
    public var agent: String?
    /// The worker's recorded state (`ready`, `succeeded`, `failed`, `stopped`, `abandoned`…); of a paired server's worker,
    /// what the server last said.
    public var state: String?
    public init(worktreeId: String?, chatSessionId: String?, agent: String?, state: String? = nil) {
        self.worktreeId = worktreeId; self.chatSessionId = chatSessionId; self.agent = agent; self.state = state
    }
}

extension OrcaLinkConnection {
    /// The workers chat `sessionId` dispatched, newest first as the host lists them. The host lists only the
    /// Dispatches it runs (`dispatch_contexts`), not those it sent to a paired server (`remote_dispatches`): those
    /// that are still open come from the chat's Runs (`chatRunRemoteWorkers`), first. Its Runs are those of the
    /// workers its own `worker-start` calls printed (`started`, newest last), then those of the listed ones: no host
    /// call tells which Runs a chat whose workers all run on a paired server coordinates.
    public func chatWorkers(_ sessionId: String, started: [ChatStart] = []) async throws -> [ChatWorker] {
        let listed = try await call(ChatMethod.sessionWorkers, params: ["session": sessionId], timeout: 20)["workers"].array.map(ChatWorker.init)
        var runs: [String] = []
        for r in await startedRuns(started) + chatRuns(listed) where !runs.contains(r) && runs.count < 2 { runs.append(r) }
        let remote = (try? await chatRunRemoteWorkers(runs: runs, known: Set(listed.map(\.dispatchId)))) ?? []
        return remote + listed
    }

    /// The Runs of the newest two workers the chat started: the one its `--json` output printed, else the host's
    /// `workerShow` (remembered: a Dispatch never changes Run).
    func startedRuns(_ started: [ChatStart]) async -> [String] {
        var runs: [String] = []
        for s in started.suffix(2).reversed() {
            var run = s.runId ?? startRuns.get(s.dispatchId)
            if run == nil, let r = (try? await call(ChatMethod.workerShow, params: ["dispatch": s.dispatchId], timeout: 20))?["dispatch"]["runId"].optString {
                startRuns.set(s.dispatchId, r)
                run = r
            }
            if let run, !runs.contains(run) { runs.append(run) }
        }
        return runs
    }

    /// The open Dispatches the chat's Runs sent to a paired server and the host left out of its list, newest first:
    /// a Run's workers with `includeRemote` (rows with a `server`), titled by its Tasks.
    func chatRunRemoteWorkers(runs: [String], known: Set<String>) async throws -> [ChatWorker] {
        var out: [ChatWorker] = []
        for run in runs {
            let rows = try await call(ChatMethod.workerList, params: ["run": run, "includeRemote": true, "limit": 100], timeout: 20)["workers"].array
            if !rows.contains(where: { runRemoteWorker($0, known: known) }) { continue }
            let tasks = (try? await call(ChatMethod.taskList, params: ["run": run, "brief": true], timeout: 20)["tasks"].array) ?? []
            out += runRemoteWorkers(run: run, rows: rows, tasks: tasks, known: known)
        }
        return out.sorted { $0.startedAt > $1.startedAt }
    }

    /// Where Dispatch `dispatchId` runs, when this machine runs it; nil when it doesn't know it.
    public func chatWorkerHome(_ dispatchId: String) async throws -> ChatWorkerHome? {
        let w: LinkJSON
        do { w = try await call(ChatMethod.workerShow, params: ["dispatch": dispatchId], timeout: 20)["worker"] } catch let e as RPCError where e.code == "dispatch_not_found" { return nil }
        if w.isNull { return nil }
        return ChatWorkerHome(show: w)
    }
}

extension ChatWorkerHome {
    /// `worker-show`'s `worker`: its worktree, its agent's chat (the agent terminal effect's session), agent and state.
    public init(show w: LinkJSON) {
        worktreeId = w["worktreeId"].optString
        chatSessionId = w["effects"].array.first { $0["kind"].string == "terminal" && $0["role"].string == "agent" }?["sessionId"].optString
        agent = w["startOptions"]["agent"].optString
        state = w["state"].optString
    }
}

/// A Run's worker row (`orchestration.workerList` with `includeRemote`) that is an open Dispatch on a paired server
/// the chat's list left out.
func runRemoteWorker(_ r: LinkJSON, known: Set<String>) -> Bool {
    !r["server"].isNull && ["pending", "dispatched"].contains(r["dispatchStatus"].string) && !known.contains(r["dispatchId"].string)
}

/// Those rows as workers, titled and dated by their Tasks (`orchestration.taskList`).
func runRemoteWorkers(run: String, rows: [LinkJSON], tasks: [LinkJSON], known: Set<String>) -> [ChatWorker] {
    let byId = Dictionary(tasks.map { ($0["id"].string, $0) }, uniquingKeysWith: { a, _ in a })
    return rows.filter { runRemoteWorker($0, known: known) }.map { r in
        let t = byId[r["taskId"].string] ?? LinkJSON(nil)
        return ChatWorker(dispatchId: r["dispatchId"].string, runId: run,
                          title: t["task_title"].optString ?? t["display_name"].optString ?? r["dispatchId"].string,
                          state: "working", host: "remote", hostEnvironmentId: r["server"]["environmentId"].optString,
                          startedAt: orcaEpochMs(t["created_at"].string))
    }
}

/// The Runs of the chat's listed workers, newest first (at most 2: the one it coordinates now, and the one before).
func chatRuns(_ listed: [ChatWorker]) -> [String] {
    var runs: [String] = []
    for w in listed { if let r = w.runId, !runs.contains(r) { runs.append(r) }; if runs.count == 2 { break } }
    return runs
}

/// `2026-12-15 02:30:37` (UTC, Orca's SQLite form) as epoch ms; 0 when it isn't one.
func orcaEpochMs(_ s: String) -> Int64 {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    let iso = s.replacingOccurrences(of: " ", with: "T")
    return f.date(from: iso.hasSuffix("Z") ? iso : iso + "Z").map { Int64($0.timeIntervalSince1970 * 1000) } ?? 0
}
