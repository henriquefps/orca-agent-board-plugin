import Foundation

// The Runs view: Orca's orchestration Runs (a coordinator, its tasks and the workers it dispatched), read from
// `orca orchestration … --json --full` and mapped onto the board's workspaces and agents. Pure: the store fetches,
// this file parses, merges, classifies and filters.
//
// What Orca answers (1.4.305), per host (`--environment local`, then each paired server):
// - `run-list --limit 100 --full`: `runs[]` {id, objective, coordinator_handle, created_at}. A Run whose
//   `coordinator_handle` is `peer:…` is a mirror: a coordinator on another machine dispatched a worker here. Its
//   workers are the coordinating Run's, so the mirror is not shown; its worker rows fill in that Run's dispatches.
// - `worker-list --limit 100 --full`: `workers[]`, newest first. Local rows have `projection` (workspace, provider,
//   outcome, liveness, stage) and `resource.endpointIncarnation` (`structured:<orca session id>`). Rows observed on
//   a paired server carry only `server.name` and the states; their details come from that server's own list.
// - `task-list --run <id> --full`: `tasks[]` {id, task_title, spec, status, created_at, completed_at, result}.
// - `gate-list --run <id>`: `gates[]` {id, taskId, status, question}.
// - `inbox --run <id>`: `messages[]` {type, handled, payload {taskId, dispatchId}}: a `question` or `escalation`
//   not handled yet is a worker waiting on its coordinator.
// - `dispatch-show --task <id> --full`: `dispatch.creator_orca_session_id` / `creator_handle`: the coordinator.

private let DAY_MS: Int64 = 86_400_000

/// How far back the Runs view looks when the Recent filter is off.
public let RUNS_DEFAULT_DAYS = 14
/// The Run Orca files mail from terminals that belong to no Run under.
public let UNBOUND_RUN = "run_unbound"

// MARK: Parsed records

public struct RunRecord: Equatable, Sendable {
    public var id: String
    /// Host label (`Local`, a paired server's name) and its CLI `--environment` name.
    public var host: String
    public var env: String
    public var objective: String
    public var coordinatorHandle: String?
    public var createdAt: Int64
    public init(id: String, host: String = LOCAL_HOST, env: String = "local", objective: String = "", coordinatorHandle: String? = nil,
                createdAt: Int64 = 0) {
        self.id = id; self.host = host; self.env = env; self.objective = objective
        self.coordinatorHandle = coordinatorHandle; self.createdAt = createdAt
    }
    /// A mirror of a Run coordinated from another machine (`coordinator_handle` `peer:…`).
    public var isMirror: Bool { coordinatorHandle?.hasPrefix("peer:") == true }
    public var key: String { "\(host)|\(id)" }
}

public struct RunTask: Equatable, Sendable {
    public var id: String
    public var runId: String
    public var title: String
    public var spec: String
    /// Orca's task status: pending, ready, dispatched, completed, failed, blocked.
    public var status: String
    public var createdAt: Int64
    public var completedAt: Int64
    /// The worker's reported outcome (`result.outcome`) and subject line, when it sent `worker_done`.
    public var outcome: String?
    public var subject: String?
    public var dispatchId: String?
    public init(id: String, runId: String = "", title: String = "", spec: String = "", status: String = "pending", createdAt: Int64 = 0,
                completedAt: Int64 = 0, outcome: String? = nil, subject: String? = nil, dispatchId: String? = nil) {
        self.id = id; self.runId = runId; self.title = title; self.spec = spec; self.status = status; self.createdAt = createdAt
        self.completedAt = completedAt; self.outcome = outcome; self.subject = subject; self.dispatchId = dispatchId
    }
}

public struct RunDispatch: Equatable, Sendable {
    public var id: String
    public var taskId: String
    public var runId: String
    /// Where the worker runs (a host label) and its worktree id there; nil until known.
    public var host: String
    public var workspaceId: String?
    /// worker state (ready, succeeded, failed, stopped, abandoned…), dispatch status, outcome (in_progress,
    /// succeeded, failed, stopped), liveness verdict (live, exited, lost, unverifiable).
    public var workerState: String
    public var dispatchStatus: String
    public var outcome: String?
    public var liveness: String?
    public var provider: String?
    public var model: String?
    public var terminalHandle: String?
    /// The worker chat's Orca session id (from `structured:<id>`).
    public var orcaSessionId: String?
    /// Set on a mirror's rows: the machine that coordinates it.
    public var coordinatedFrom: String?
    /// A row seen through another host's list, with no workspace or agent details.
    public var observedOnly: Bool
    public init(id: String, taskId: String = "", runId: String = "", host: String = LOCAL_HOST, workspaceId: String? = nil,
                workerState: String = "", dispatchStatus: String = "", outcome: String? = nil, liveness: String? = nil,
                provider: String? = nil, model: String? = nil, terminalHandle: String? = nil, orcaSessionId: String? = nil,
                coordinatedFrom: String? = nil, observedOnly: Bool = false) {
        self.id = id; self.taskId = taskId; self.runId = runId; self.host = host; self.workspaceId = workspaceId
        self.workerState = workerState; self.dispatchStatus = dispatchStatus; self.outcome = outcome; self.liveness = liveness
        self.provider = provider; self.model = model; self.terminalHandle = terminalHandle; self.orcaSessionId = orcaSessionId
        self.coordinatedFrom = coordinatedFrom; self.observedOnly = observedOnly
    }
}

public struct RunGate: Equatable, Sendable {
    public var id: String, taskId: String, status: String, question: String
    public init(id: String, taskId: String, status: String = "pending", question: String = "") {
        self.id = id; self.taskId = taskId; self.status = status; self.question = question
    }
    public var pending: Bool { status.isEmpty || status == "pending" || status == "open" }
}

/// A worker's message to its coordinator that nobody handled yet.
public struct RunQuestion: Equatable, Sendable {
    public var taskId: String?, dispatchId: String?
    /// `question` or `escalation`.
    public var type: String
    public var text: String
    public init(taskId: String?, dispatchId: String?, type: String, text: String = "") {
        self.taskId = taskId; self.dispatchId = dispatchId; self.type = type; self.text = text
    }
}

/// Who coordinates a Run: an Orca chat session or a terminal handle.
public enum RunCoordinator: Equatable, Sendable {
    case session(String)
    case terminal(String)
}

/// `2026-12-11 13:58:54` (UTC, Orca's SQLite form) or `2026-12-11T14:07:11.328Z`; 0 when neither.
public func orcaTime(_ s: String) -> Int64 {
    let t = s.trimmingCharacters(in: .whitespaces)
    if t.isEmpty { return 0 }
    var iso = t.replacingOccurrences(of: " ", with: "T")
    if !iso.hasSuffix("Z") && !iso.contains("+") { iso += "Z" }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: iso) { return Int64(d.timeIntervalSince1970 * 1000) }
    f.formatOptions = [.withInternetDateTime]
    if let d = f.date(from: iso) { return Int64(d.timeIntervalSince1970 * 1000) }
    return 0
}

private func payloadOf(_ j: JSON) -> JSON {
    if let s = j.raw as? String, let p = JSON.parse(Data(s.utf8)) { return p }
    return j
}

public func runsFromCli(host: String, env: String, _ j: JSON) -> [RunRecord] {
    j["runs"].array.compactMap { r in
        let id = r["id"].string
        if id.isEmpty { return nil }
        return RunRecord(id: id, host: host, env: env, objective: r["objective"].string, coordinatorHandle: r["coordinator_handle"].optString,
                         createdAt: orcaTime(r["created_at"].string))
    }
}

public func tasksFromCli(_ j: JSON) -> [RunTask] {
    j["tasks"].array.compactMap { t in
        let id = t["id"].string
        if id.isEmpty { return nil }
        let result = payloadOf(t["result"])
        let title = t["task_title"].optString ?? t["display_name"].optString ?? t["title"].string
        return RunTask(id: id, runId: t["run_id"].string, title: title, spec: t["spec"].string,
                       status: t["status"].optString ?? "pending", createdAt: orcaTime(t["created_at"].string),
                       completedAt: orcaTime(t["completed_at"].string), outcome: result["outcome"].optString,
                       subject: result["subject"].optString, dispatchId: t["dispatch_id"].optString)
    }
}

/// `structured:<id>` -> `<id>`.
func sessionOfIncarnation(_ s: String?) -> String? {
    guard let s, s.hasPrefix("structured:") else { return nil }
    let id = String(s.dropFirst("structured:".count))
    return id.isEmpty ? nil : id
}

/// `claude/claude-opus-5-5` -> (claude, claude-opus-5-5).
func splitAgent(_ s: String) -> (String?, String?) {
    let parts = s.split(separator: "/", maxSplits: 1).map(String.init)
    return (parts.first.flatMap { $0.isEmpty ? nil : $0 }, parts.count > 1 ? parts[1] : nil)
}

/// `worker-list --full` rows of one host. `host` is the label of the host that answered.
public func dispatchesFromCli(host: String, _ j: JSON) -> [RunDispatch] {
    j["workers"].array.compactMap { w in
        let id = w["dispatchId"].string
        if id.isEmpty { return nil }
        let p = w["projection"]
        let server = w["server"]
        var d = RunDispatch(id: id, taskId: w["taskId"].string, runId: w["runId"].optString ?? p["runId"].string, host: host)
        d.workerState = w["workerState"].optString ?? w["state"].string
        d.dispatchStatus = w["dispatchStatus"].string
        d.coordinatedFrom = w["coordinatedFrom"].optString
        if !server.isNull {
            d.host = server["name"].optString ?? host
            d.observedOnly = true
            d.outcome = w["outcome"].optString
            return d
        }
        d.workspaceId = p["workspace"]["id"].optString ?? w["resource"]["worktreeId"].optString ?? w["workspace"].optString
        d.outcome = p["outcome"].optString ?? w["outcome"].optString
        d.liveness = p["liveness"]["verdict"].optString ?? (w["liveness"].raw as? String)
        d.provider = p["provider"]["id"].optString
        d.model = p["provider"]["model"].optString
        if d.provider == nil, let a = w["agent"].optString { (d.provider, d.model) = splitAgent(a) }
        d.terminalHandle = w["agentTerminalHandle"].optString ?? w["terminal"].optString
        d.orcaSessionId = sessionOfIncarnation(w["resource"]["endpointIncarnation"].optString)
        return d
    }
}

public func gatesFromCli(_ j: JSON) -> [RunGate] {
    j["gates"].array.compactMap { g in
        let id = g["id"].string
        let task = g["taskId"].optString ?? g["task_id"].string
        if id.isEmpty || task.isEmpty { return nil }
        return RunGate(id: id, taskId: task, status: g["status"].string, question: g["question"].string)
    }
}

/// Unhandled `question` / `escalation` mail from workers.
public func questionsFromCli(_ j: JSON) -> [RunQuestion] {
    j["messages"].array.compactMap { m in
        let type = m["type"].string
        guard type == "question" || type == "escalation" else { return nil }
        let handled = m["handled"].isTrue || (m["handled"].raw as? NSNumber)?.intValue == 1
        if handled { return nil }
        let p = payloadOf(m["payload"])
        let text = p["question"].optString ?? m["subject"].optString ?? m["body"].string
        return RunQuestion(taskId: p["taskId"].optString, dispatchId: p["dispatchId"].optString, type: type, text: text)
    }
}

/// The coordinator as the Run's mail shows it: a message an Orca chat sent to one of the Run's workers.
public func coordinatorFromInbox(_ j: JSON) -> RunCoordinator? {
    for m in j["messages"].array {
        let from = m["from"].optString ?? m["from_handle"].string
        let to = m["to"].optString ?? m["to_handle"].string
        if from.hasPrefix(ORCA_SESSION_PREFIX), to.hasPrefix("dispatch:") || to.hasPrefix("structworker_") {
            return .session(String(from.dropFirst(ORCA_SESSION_PREFIX.count)))
        }
    }
    return nil
}

/// The coordinator a `dispatch-show --task … --full` answer names: its chat session, else its terminal.
public func coordinatorFromDispatchShow(_ j: JSON) -> RunCoordinator? {
    let d = j["dispatch"]
    if let s = d["creator_orca_session_id"].optString { return .session(s) }
    if let h = d["creator_handle"].optString, !h.hasPrefix("peer:") { return .terminal(h) }
    return nil
}

/// The coordinator `run-list` names (`coordinator_handle`), when it is a local terminal or chat.
public func coordinatorOfRun(_ r: RunRecord) -> RunCoordinator? {
    guard let h = r.coordinatorHandle, !h.isEmpty, !r.isMirror else { return nil }
    if h.hasPrefix(ORCA_SESSION_PREFIX) { return .session(String(h.dropFirst(ORCA_SESSION_PREFIX.count))) }
    return .terminal(h)
}

// MARK: What the store collects

/// One host's orchestration answers. `tasks`, `gates`, `questions` and `coordinators` are by Run id.
public struct RunsHostData: Sendable {
    public var host: CliHost
    public var runs: [RunRecord]
    public var dispatches: [RunDispatch]
    public var tasks: [String: [RunTask]]
    public var gates: [String: [RunGate]]
    public var questions: [String: [RunQuestion]]
    public var coordinators: [String: RunCoordinator]
    public var error: String?
    public init(host: CliHost, runs: [RunRecord] = [], dispatches: [RunDispatch] = [], tasks: [String: [RunTask]] = [:],
                gates: [String: [RunGate]] = [:], questions: [String: [RunQuestion]] = [:], coordinators: [String: RunCoordinator] = [:],
                error: String? = nil) {
        self.host = host; self.runs = runs; self.dispatches = dispatches; self.tasks = tasks; self.gates = gates
        self.questions = questions; self.coordinators = coordinators; self.error = error
    }
}

/// A Run with everything known about it, before it meets the board.
public struct BoardRun: Identifiable, Equatable, Sendable {
    public var run: RunRecord
    public var coordinator: RunCoordinator?
    public var tasks: [RunTask]
    /// By task id: the newest dispatch of each task.
    public var dispatches: [String: RunDispatch]
    public var gates: [RunGate]
    public var questions: [RunQuestion]
    /// Whether `task-list` answered for this Run (false: only what `run-list` and `worker-list` said).
    public var tasksKnown: Bool
    public var id: String { run.key }
    public init(run: RunRecord, coordinator: RunCoordinator? = nil, tasks: [RunTask] = [], dispatches: [String: RunDispatch] = [:],
                gates: [RunGate] = [], questions: [RunQuestion] = [], tasksKnown: Bool = true) {
        self.run = run; self.coordinator = coordinator; self.tasks = tasks; self.dispatches = dispatches; self.gates = gates
        self.questions = questions; self.tasksKnown = tasksKnown
    }

    /// The newest moment anything happened in the Run: its creation, a task created or finished.
    public var lastAt: Int64 {
        tasks.reduce(run.createdAt) { max($0, $1.createdAt, $1.completedAt) }
    }
}

/// Merges every host's answers into the Runs to show: mirrors are dropped and their worker rows fill in the
/// dispatches of the Run that coordinates them (matched by dispatch id); worker rows observed through another host's
/// list keep their host and states until that host's own row adds the workspace.
public func mergeRuns(_ data: [RunsHostData]) -> [BoardRun] {
    var detailed: [String: RunDispatch] = [:]
    for d in data { for x in d.dispatches where !x.observedOnly { if detailed[x.id] == nil { detailed[x.id] = x } } }
    var out: [BoardRun] = []
    for d in data {
        var byRun: [String: [RunDispatch]] = [:]
        for x in d.dispatches where x.coordinatedFrom == nil {
            var full = x
            if x.observedOnly, let det = detailed[x.id] {
                full = det
                full.runId = x.runId
                full.taskId = x.taskId.isEmpty ? det.taskId : x.taskId
                full.coordinatedFrom = nil
            }
            byRun[x.runId, default: []].append(full)
        }
        for r in d.runs where !r.isMirror {
            var tasks = d.tasks[r.id] ?? []
            var disp: [String: RunDispatch] = [:]
            // Rows are newest first: the first one of a task is its current dispatch.
            for x in byRun[r.id] ?? [] where disp[x.taskId] == nil { disp[x.taskId] = x }
            let known = d.tasks[r.id] != nil
            if !known {
                tasks = (byRun[r.id] ?? []).map { RunTask(id: $0.taskId, runId: r.id, status: $0.dispatchStatus == "completed" ? "completed" : "dispatched") }
            }
            for i in tasks.indices where tasks[i].dispatchId == nil { tasks[i].dispatchId = disp[tasks[i].id]?.id }
            out.append(BoardRun(run: r, coordinator: d.coordinators[r.id] ?? coordinatorOfRun(r), tasks: tasks, dispatches: disp,
                                gates: (d.gates[r.id] ?? []).filter(\.pending), questions: d.questions[r.id] ?? [], tasksKnown: known))
        }
    }
    return out
}

/// The Runs worth asking `task-list` about: not mirrors, created inside the period (`days`, nil: any age), or with a
/// worker in `worker-list` (its newest dispatches, so an old Run that is still busy counts).
public func runCandidates(_ runs: [RunRecord], dispatches: [RunDispatch], now: Int64, days: Int?) -> [RunRecord] {
    let busy = Set(dispatches.map(\.runId))
    return runs.filter { r in
        if r.isMirror { return false }
        if busy.contains(r.id) { return true }
        guard let days else { return true }
        return r.createdAt >= now - Int64(days) * DAY_MS
    }
}

/// True when a Run has work that can still change (a task that is not completed or failed, or a live worker).
public func runIsActive(_ tasks: [RunTask], _ dispatches: [RunDispatch]) -> Bool {
    tasks.contains { !["completed", "failed"].contains($0.status) } || dispatches.contains { $0.outcome == "in_progress" }
}

// MARK: Items: tasks on the board

public enum RunItemState: String, Sendable, Equatable, CaseIterable {
    /// The worker's chat waits on a prompt (a question tool or a permission): the strict "needs you".
    case needsYou
    /// Blocked on a decision gate.
    case gate
    /// Asked its coordinator a question, or escalated, and nobody answered yet.
    case question
    case failed
    case running
    /// Finished, with an open pull request on its workspace: waiting for the person to review or merge.
    case review
    case done
    /// Not dispatched yet.
    case queued
    /// Orca has the task as `blocked` with no pending gate (an earlier step stopped it): shown quietly.
    case blocked
}

/// Why a worker counts as failed.
public enum RunFailure: String, Sendable, Equatable { case failed, stopped, lost }

/// A task's state, from the most to the least urgent. `agent` is the worker's chat on the board (if found);
/// `prs` the pull requests of its workspace with their status (nil: unknown).
public func runItemState(_ t: RunTask, _ d: RunDispatch?, gate: RunGate?, question: RunQuestion?, agent: BoardAgent?,
                         prs: [PrStatus?]) -> (state: RunItemState, failure: RunFailure?) {
    if let a = agent, isWaiting(a), !isSettled(t, d) { return (.needsYou, nil) }
    if gate != nil { return (.gate, nil) }
    if question != nil { return (.question, nil) }
    if let f = runFailure(t, d) { return (.failed, f) }
    if t.status == "blocked" { return (.blocked, nil) }
    if t.status == "dispatched" || d?.outcome == "in_progress" { return (.running, nil) }
    if t.status == "pending" || t.status == "ready" || (d == nil && t.status != "completed") { return (.queued, nil) }
    if prs.contains(where: { $0?.state == .open }) { return (.review, nil) }
    return (.done, nil)
}

/// Finished: the task completed or the worker reported succeeded.
private func isSettled(_ t: RunTask, _ d: RunDispatch?) -> Bool {
    t.status == "completed" || t.outcome == "succeeded" || d?.outcome == "succeeded"
}

/// Failed: the task or the dispatch failed, the worker was stopped or abandoned, or its process is gone (lost or
/// exited) while the task was still running. A finished worker whose process exited is not a failure.
public func runFailure(_ t: RunTask, _ d: RunDispatch?) -> RunFailure? {
    if t.status == "completed" && t.outcome != "failed" { return nil }
    if t.status == "failed" || t.outcome == "failed" || d?.outcome == "failed" || d?.workerState == "failed" { return .failed }
    if d?.outcome == "stopped" || d?.workerState == "stopped" || d?.workerState == "abandoned" { return .stopped }
    if let d, d.outcome == "in_progress" || t.status == "dispatched", let l = d.liveness, l == "lost" || l == "exited" { return .lost }
    return nil
}

public func runItemLabel(_ s: RunItemState, failure: RunFailure? = nil, question: RunQuestion? = nil) -> String {
    switch s {
    case .needsYou: L("needs you")
    case .gate: L("waiting on a gate")
    case .question: question?.type == "escalation" ? L("escalated") : L("asked a question")
    case .failed:
        switch failure ?? .failed { case .failed: L("failed"); case .stopped: L("stopped"); case .lost: L("lost") }
    case .running: L("running")
    case .review: L("done")
    case .done: L("done")
    case .queued: L("queued")
    case .blocked: L("blocked")
    }
}

/// The card status (icon and colour) a state borrows from the rest of the board.
public func runItemStatus(_ s: RunItemState) -> CardStatus {
    switch s {
    case .needsYou, .gate, .question: .waiting
    case .failed: .failed
    case .running: .working
    case .review, .done, .queued, .blocked: .done
    }
}

/// `claude · opus-5-5`.
public func agentModelLabel(_ d: RunDispatch?, agent: BoardAgent?) -> String? {
    let provider = d?.provider ?? agent?.agent
    var model = d?.model
    if let m = model, let p = provider, m.hasPrefix(p + "-") { model = String(m.dropFirst(p.count + 1)) }
    let parts = [provider, model].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
}

public struct RunItem: Identifiable, Equatable, Sendable {
    public var task: RunTask
    public var dispatch: RunDispatch?
    public var ws: BoardWorkspace?
    public var agent: BoardAgent?
    public var state: RunItemState
    public var failure: RunFailure?
    public var gate: RunGate?
    public var question: RunQuestion?
    /// The Run's key plus the task id.
    public var id: String
    /// When it last changed: the chat's last activity, else the task's end, else its creation.
    public var at: Int64
    public var label: String { runItemLabel(state, failure: failure, question: question) }
    public var title: String {
        let t = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        let firstLine = task.spec.split(separator: "\n").first.map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "# ")) } ?? ""
        return clip(firstLine, 120) ?? agent?.title ?? task.id
    }
}

public struct RunCounts: Equatable, Sendable {
    public var running = 0, waiting = 0, failed = 0, done = 0, review = 0, queued = 0
    public init() {}
    /// What the header shows, in this order: (card status, count).
    public var shown: [(status: CardStatus, count: Int)] {
        [(CardStatus.working, running), (.waiting, waiting), (.failed, failed), (.done, done)].filter { $0.1 > 0 }
    }
}

public func runCounts(_ items: [RunItem]) -> RunCounts {
    var c = RunCounts()
    for i in items {
        switch i.state {
        case .running: c.running += 1
        case .needsYou, .gate, .question: c.waiting += 1
        case .failed: c.failed += 1
        case .review: c.done += 1; c.review += 1
        case .done: c.done += 1
        case .queued, .blocked: c.queued += 1
        }
    }
    return c
}

/// One Run section of the view.
public struct RunGroup: Identifiable, Equatable, Sendable {
    public var run: BoardRun
    /// The coordinator's chat on the board, when found.
    public var coordinator: (agent: BoardAgent, ws: BoardWorkspace)?
    public var items: [RunItem]
    /// Every item before filters and search (the header's counts use these).
    public var allItems: [RunItem]
    /// The Run's host first, then the hosts its workers run on.
    public var hosts: [String]
    public var lastAt: Int64
    public var counts: RunCounts
    /// `closedGroups` key.
    public var key: String { "run:\(run.run.key)" }
    public var id: String { key }
    public static func == (a: RunGroup, b: RunGroup) -> Bool {
        a.run == b.run && a.coordinator?.agent == b.coordinator?.agent && a.coordinator?.ws.id == b.coordinator?.ws.id
            && a.items == b.items && a.allItems == b.allItems && a.hosts == b.hosts && a.lastAt == b.lastAt && a.counts == b.counts
    }
}

/// The board's chat for a coordinator: by Orca session id anywhere, or by terminal handle on the Run's host first.
public func findCoordinator(_ c: RunCoordinator?, host: String, in snap: BoardSnapshot) -> (agent: BoardAgent, ws: BoardWorkspace)? {
    guard let c else { return nil }
    switch c {
    case .session(let id):
        let bare = id.hasPrefix(ORCA_SESSION_PREFIX) ? String(id.dropFirst(ORCA_SESSION_PREFIX.count)) : id
        for w in snap.workspaces { if let a = w.agents.first(where: { $0.orcaSessionId == bare }) { return (a, w) } }
    case .terminal(let h):
        let ordered = snap.workspaces.filter { $0.host == host } + snap.workspaces.filter { $0.host != host }
        for w in ordered { if let a = w.agents.first(where: { $0.terminal == h }) { return (a, w) } }
    }
    return nil
}

/// The worker's workspace (`host` + worktree id) and its chat, by session id or terminal handle. Never the
/// workspace's newest chat by default: workers often share a worktree (`--worktree current`) with other chats.
public func findWorker(_ d: RunDispatch?, in snap: BoardSnapshot) -> (ws: BoardWorkspace?, agent: BoardAgent?) {
    guard let d else { return (nil, nil) }
    var ws: BoardWorkspace?
    if let wid = d.workspaceId { ws = snap.workspaces.first { $0.host == d.host && $0.worktreeId == wid } }
    if let s = d.orcaSessionId {
        if let w = ws, let a = w.agents.first(where: { $0.orcaSessionId == s }) { return (w, a) }
        for w in snap.workspaces { if let a = w.agents.first(where: { $0.orcaSessionId == s }) { return (ws ?? w, a) } }
    }
    if let h = d.terminalHandle, let w = ws, let a = w.agents.first(where: { $0.terminal == h }) { return (w, a) }
    return (ws, nil)
}

public struct RunsQuery: Equatable, Sendable {
    public var host = ""
    public var q = ""
    public var filters = Filters()
    public var now: Int64 = 0
    /// "Show older": no age limit.
    public var showOlder = false
    /// The active profile's members; nil is "All". A Run shows when its coordinator or one of its workers is in it.
    public var profile: Set<String>?
    public init(host: String = "", q: String = "", filters: Filters = Filters(), now: Int64 = 0, showOlder: Bool = false,
                profile: Set<String>? = nil) {
        self.host = host; self.q = q; self.filters = filters; self.now = now; self.showOlder = showOlder; self.profile = profile
    }
    public init(_ b: BoardQuery, showOlder: Bool = false) {
        self.init(host: b.host, q: b.q, filters: b.filters, now: b.now, showOlder: showOlder, profile: b.profile)
    }
    /// The period the view covers: Recent's when it is on, else 14 days.
    public var days: Int { filters.recent ? filters.recentDays : RUNS_DEFAULT_DAYS }
}

public struct RunsContent: Equatable, Sendable {
    public var groups: [RunGroup] = []
    /// Runs left out only because they are older than the period ("Show older" brings them in).
    public var older = 0
    public var counts = RunsFilterCounts()
    public init() {}
    public var groupKeys: [String] { groups.map(\.key) }
}

/// The pills' counts in the Runs view (before the pills themselves filter).
public struct RunsFilterCounts: Equatable, Sendable { public var needsMe = 0, running = 0, review = 0; public init() {} }

private func itemsOf(_ r: BoardRun, _ snap: BoardSnapshot, pr: (BoardPr) -> PrStatus?) -> [RunItem] {
    let tasks = r.tasks.sorted { a, b in a.createdAt != b.createdAt ? a.createdAt > b.createdAt : a.id > b.id }
    return tasks.map { t in
        let d = r.dispatches[t.id]
        let (ws, agent) = findWorker(d, in: snap)
        // A worker on a host that is away keeps its last seen chat on the card, but its state no longer counts.
        let live = ws?.staleSince == nil ? agent : nil
        let gate = r.gates.first { $0.taskId == t.id }
        let question = r.questions.first { q in (q.dispatchId != nil && q.dispatchId == d?.id) || (q.taskId != nil && q.taskId == t.id) }
        let (state, failure) = runItemState(t, d, gate: gate, question: question, agent: live, prs: (ws?.prs ?? []).map(pr))
        // The chat's own time only while it works: a finished task's time is when it finished.
        let busy = state == .running || state == .needsYou
        let at = max(busy ? (live?.updatedAt ?? 0) : 0, t.completedAt, t.createdAt)
        return RunItem(task: t, dispatch: d, ws: ws, agent: agent, state: state, failure: failure, gate: gate, question: question,
                       id: "\(r.run.key)|\(t.id)", at: at)
    }
}

private func itemText(_ i: RunItem) -> String {
    var parts = [i.task.title, i.task.spec, i.task.subject ?? "", i.agent?.title ?? "", i.ws?.branch ?? "", i.ws?.name ?? ""]
    for p in i.ws?.prs ?? [] { parts.append("#\(p.number)"); parts.append(String(p.number)) }
    return parts.joined(separator: " ").lowercased()
}

/// What the Runs view draws: Runs with activity inside the period (Recent's, else 14 days; any age with
/// `showOlder`), newest activity first. A Run with a live worker, or one waiting on the person, a gate or a question,
/// always shows; `run_unbound` only with
/// a live worker. The Needs you / Running / Review pills keep the items that pass (the coordinator card passes Needs
/// you when it needs the person); search matches the objective (the whole Run), or the task's title, spec, branch
/// and PR number.
public func runsContent(_ runs: [BoardRun], _ snap: BoardSnapshot, _ f: Family, _ query: RunsQuery,
                        pr: (BoardPr) -> PrStatus? = { _ in nil }) -> RunsContent {
    var c = RunsContent()
    let q = query.q.trimmingCharacters(in: .whitespaces).lowercased()
    let cutoff = query.now - Int64(query.days) * DAY_MS
    var groups: [RunGroup] = []
    for r in runs {
        let all = itemsOf(r, snap, pr: pr)
        let coord = findCoordinator(r.coordinator, host: r.run.host, in: snap)
        var hosts = [r.run.host]
        for i in all { if let h = i.ws?.host ?? i.dispatch?.host, !hosts.contains(h) { hosts.append(h) } }
        if !query.host.isEmpty && !hosts.contains(query.host) { continue }
        if let scope = query.profile {
            let wss = all.compactMap(\.ws) + (coord.map { [$0.ws] } ?? [])
            if !wss.contains(where: { inProfile(scope, $0) }) { continue }
        }
        let live = all.contains { $0.state == .running && $0.dispatch?.liveness == "live" }
        if r.run.id == UNBOUND_RUN && !live { continue }
        // However old, a Run shows while a worker is live or something waits on a person, a gate or a question.
        let urgent = all.contains { [.needsYou, .gate, .question].contains($0.state) || ($0.state == .running && $0.dispatch?.liveness == "live") }
        // Tasks and workers only: one coordinator chat often serves several Runs, its activity says nothing about this one.
        let lastAt = max(r.lastAt, all.map(\.at).max() ?? 0)
        let tooOld = !query.showOlder && lastAt < cutoff && !urgent
        let coordNeeds = coord.map { $0.ws.staleSince == nil && agentNeedsMe(f, $0.agent, $0.ws) } ?? false

        let fl = query.filters
        let pillsOn = fl.needsMe || fl.running || fl.review
        func passesPills(_ i: RunItem) -> Bool {
            if fl.needsMe && i.state != .needsYou { return false }
            if fl.running && i.state != .running { return false }
            if fl.review && i.state != .review { return false }
            return true
        }
        let objectiveHit = !q.isEmpty && (r.run.objective.lowercased().contains(q) || r.run.id.lowercased().contains(q))
        let items = all.filter { i in passesPills(i) && (q.isEmpty || objectiveHit || itemText(i).contains(q)) }
        var showCoord = coord
        if let co = coord {
            let coordPasses = !pillsOn || (fl.needsMe && !fl.running && !fl.review && coordNeeds)
            let coordMatches = q.isEmpty || objectiveHit || [co.agent.title, co.agent.prompt, co.ws.branch].compactMap { $0 }.joined(separator: " ").lowercased().contains(q)
            if !coordPasses || !coordMatches { showCoord = nil }
        }
        if (pillsOn || !q.isEmpty) && items.isEmpty && showCoord == nil { continue }
        // Older than the period: counted for "Show older" (only when the pills and search would keep it).
        if tooOld { c.older += 1; continue }
        c.counts.needsMe += all.filter { $0.state == .needsYou }.count + (coordNeeds ? 1 : 0)
        c.counts.running += all.filter { $0.state == .running }.count
        c.counts.review += all.filter { $0.state == .review }.count
        groups.append(RunGroup(run: r, coordinator: showCoord, items: items, allItems: all, hosts: hosts, lastAt: lastAt, counts: runCounts(all)))
    }
    c.groups = groups.sorted { a, b in a.lastAt != b.lastAt ? a.lastAt > b.lastAt : a.key < b.key }
    return c
}

/// How many tasks a Run shows before "Show N more".
public let RUN_TASK_LIMIT = 5

/// A Run's tasks to draw: the `limit` newest, plus every one that is running, waits (on the person, a gate or a
/// question) or awaits review, in their order. Expanded, or while searching, all of them; `hidden` says what
/// collapsing leaves out (0 when searching).
public func runShownItems(_ g: RunGroup, limit: Int = RUN_TASK_LIMIT, expanded: Bool, searching: Bool) -> (shown: [RunItem], hidden: Int) {
    if searching { return (g.items, 0) }
    let keep: Set<RunItemState> = [.running, .needsYou, .gate, .question, .review]
    let collapsed = g.items.enumerated().filter { i, it in i < limit || keep.contains(it.state) }.map(\.element)
    return (expanded ? g.items : collapsed, g.items.count - collapsed.count)
}

/// The keyboard stops of the Runs view: each Run's header, then (when open) its coordinator and the items whose chat
/// is on the board, once each.
public func runStops(_ groups: [RunGroup], closed: Set<String>, expanded: Set<String> = [], searching: Bool = false) -> [NavStop] {
    var out: [NavStop] = []
    var seen = Set<String>()
    for g in groups {
        out.append(.group(g.key))
        if closed.contains(g.key) { continue }
        var cards: [NavStop] = []
        if let c = g.coordinator { cards.append(.card(agent: c.agent.id, ws: c.ws.id)) }
        for i in runShownItems(g, expanded: expanded.contains(g.key), searching: searching).shown {
            if let a = i.agent, let w = i.ws { cards.append(.card(agent: a.id, ws: w.id)) }
        }
        for s in cards where !seen.contains(s.id) { seen.insert(s.id); out.append(s) }
    }
    return out
}
