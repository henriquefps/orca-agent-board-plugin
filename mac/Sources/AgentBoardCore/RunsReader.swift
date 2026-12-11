import Foundation

/// How often the Runs view reads the Runs while it is on screen (the agents keep their own, faster cadence).
public let RUNS_REFRESH_SECONDS = 30
/// A finished Run's tasks are asked again at most this often (a running one's on every read).
public let RUNS_TASKS_TTL: TimeInterval = 300
/// A Run whose coordinator could not be found is asked again at most this often.
public let RUNS_COORDINATOR_TTL: TimeInterval = 600

/// The orchestration commands the board may run: all of them read. Nothing that sends, replies, starts, stops,
/// updates or resolves is ever called.
public let RUNS_READ_COMMANDS: Set<String> = ["run-list", "worker-list", "task-list", "gate-list", "inbox", "dispatch-show"]

/// What earlier reads learned, by `<host>|<run id>`.
public final class RunsCache: @unchecked Sendable {
    private let lock = NSLock()
    private var tasks: [String: (at: Date, sig: String, tasks: [RunTask])] = [:]
    private var coordinators: [String: (at: Date, c: RunCoordinator?)] = [:]
    public init() {}

    func tasks(_ key: String) -> (at: Date, sig: String, tasks: [RunTask])? { lock.lock(); defer { lock.unlock() }; return tasks[key] }
    func setTasks(_ key: String, sig: String, _ t: [RunTask]) { lock.lock(); tasks[key] = (Date(), sig, t); lock.unlock() }
    func coordinator(_ key: String) -> (at: Date, c: RunCoordinator?)? { lock.lock(); defer { lock.unlock() }; return coordinators[key] }
    func setCoordinator(_ key: String, _ c: RunCoordinator?) { lock.lock(); coordinators[key] = (Date(), c); lock.unlock() }
}

/// Reads the Runs of every host with the Orca CLI, read-only. Per host and read:
/// - `orchestration run-list --limit 100 --full` and `orchestration worker-list --limit 100 --full` (2 calls);
/// - per candidate Run (inside the period, or with a worker in the list): `task-list --run <id> --full`, only when
///   its workers changed, it still has work going on, or the last answer is older than 5 minutes;
/// - per Run still at work: `gate-list --run <id>` and `inbox --run <id> --limit 50`;
/// - per Run without a `coordinator_handle`, once (again after 10 minutes when not found):
///   `dispatch-show --task <a task with a worker> --full`, whose `creator_orca_session_id` is the coordinator.
public enum RunsReader {
    public static func read(_ run: CliRunner, hosts: [CliHost], now: Int64, days: Int?, cache: RunsCache) async -> [RunsHostData] {
        await withTaskGroup(of: (Int, RunsHostData).self) { group in
            for (i, h) in hosts.enumerated() {
                group.addTask { (i, await readHost(run, host: h, now: now, days: days, cache: cache)) }
            }
            var out: [(Int, RunsHostData)] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    static func orch(_ run: CliRunner, _ cmd: String, _ args: [String], env: String, timeout: TimeInterval = 20) async -> CliAnswer {
        precondition(RUNS_READ_COMMANDS.contains(cmd), "the board only reads orchestration state")
        return await run.run(["orchestration", cmd] + args + ["--environment", env], timeout: timeout)
    }

    static func readHost(_ run: CliRunner, host h: CliHost, now: Int64, days: Int?, cache: RunsCache) async -> RunsHostData {
        async let runsA = orch(run, "run-list", ["--limit", "100", "--full"], env: h.env)
        async let workersA = orch(run, "worker-list", ["--limit", "100", "--full"], env: h.env)
        let (ra, wa) = await (runsA, workersA)
        guard let rj = ra.json else { return RunsHostData(host: h, error: ra.error ?? "no answer") }
        var data = RunsHostData(host: h, runs: runsFromCli(host: h.label, env: h.env, rj),
                                dispatches: wa.json.map { dispatchesFromCli(host: h.label, $0) } ?? [])
        let candidates = runCandidates(data.runs, dispatches: data.dispatches, now: now, days: days)
        let byRun = Dictionary(grouping: data.dispatches, by: \.runId)

        struct RunAnswers: Sendable { var id: String; var tasks: [RunTask]?; var gates: [RunGate]?; var questions: [RunQuestion]?; var coordinator: RunCoordinator?? }
        let answers: [RunAnswers] = await withTaskGroup(of: RunAnswers.self) { group in
            for r in candidates {
                group.addTask {
                    let key = r.key
                    let rows = byRun[r.id] ?? []
                    let sig = rows.map { "\($0.id):\($0.workerState):\($0.dispatchStatus):\($0.outcome ?? "")" }.joined(separator: ",")
                    var a = RunAnswers(id: r.id)
                    var tasks: [RunTask]? = cache.tasks(key)?.tasks
                    let cached = cache.tasks(key)
                    let stale = cached.map { $0.sig != sig || Date().timeIntervalSince($0.at) > RUNS_TASKS_TTL || runIsActive($0.tasks, rows) } ?? true
                    if stale, let j = await orch(run, "task-list", ["--run", r.id, "--full"], env: h.env).json {
                        tasks = tasksFromCli(j)
                        cache.setTasks(key, sig: sig, tasks ?? [])
                    }
                    a.tasks = tasks
                    var mail: JSON?
                    if runIsActive(tasks ?? [], rows) {
                        async let g = orch(run, "gate-list", ["--run", r.id], env: h.env)
                        async let m = orch(run, "inbox", ["--run", r.id, "--limit", "50"], env: h.env)
                        let (gj, mj) = await (g, m)
                        a.gates = gj.json.map(gatesFromCli)
                        a.questions = mj.json.map(questionsFromCli)
                        mail = mj.json
                    }
                    if coordinatorOfRun(r) == nil {
                        if let c = cache.coordinator(key), c.c != nil || Date().timeIntervalSince(c.at) < RUNS_COORDINATOR_TTL {
                            a.coordinator = .some(c.c)
                        } else if let task = rows.first(where: { !$0.observedOnly })?.taskId ?? rows.first?.taskId
                                    ?? tasks?.first(where: { $0.dispatchId != nil || $0.status != "pending" })?.id {
                            let j = await orch(run, "dispatch-show", ["--task", task, "--full"], env: h.env).json
                            // A task dispatched to a paired server has no dispatch here: the Run's mail may still name it.
                            let c = j.flatMap(coordinatorFromDispatchShow) ?? mail.flatMap(coordinatorFromInbox)
                            if j != nil { cache.setCoordinator(key, c) }
                            a.coordinator = .some(c)
                        }
                    }
                    return a
                }
            }
            var out: [RunAnswers] = []
            for await a in group { out.append(a) }
            return out
        }
        for a in answers {
            if let t = a.tasks { data.tasks[a.id] = t }
            if let g = a.gates { data.gates[a.id] = g }
            if let q = a.questions { data.questions[a.id] = q }
            if let c = a.coordinator, let c { data.coordinators[a.id] = c }
        }
        // Runs not asked about (older than the period) stay listed with what `run-list` said, for "Show older".
        return data
    }
}
