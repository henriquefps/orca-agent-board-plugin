import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct RunsParseTests {
    let local = CliHost(env: "local", label: LOCAL_HOST)
    let cachy = CliHost(env: "CachyOS", label: "CachyOS", id: "env-c")

    @Test func timesInBothOrcaFormats() {
        #expect(orcaTime("2026-12-11 13:58:54") == orcaTime("2026-12-11T13:58:54Z"))
        #expect(orcaTime("2026-12-11T14:20:03.343Z") - orcaTime("2026-12-11T14:20:03Z") == 343)
        #expect(orcaTime("") == 0 && orcaTime("yesterday") == 0)
        #expect(orcaTime(sqlTime(NOW)) == NOW / 1000 * 1000)
    }

    @Test func runsAndMirrors() {
        let l = runsFromCli(host: LOCAL_HOST, env: "local", json(REC_LOCAL_RUNS))
        #expect(l.map(\.id) == ["run_aaaa00000001", "run_unbound", "run_aaaa00000002"])
        #expect(l[0].createdAt == orcaTime("2026-12-10T13:15:12Z") && l[0].coordinatorHandle == nil && !l[0].isMirror)
        #expect(coordinatorOfRun(l[2]) == .terminal("term_0000aaaa-0000-0000-0000-000000000001"))
        let r = runsFromCli(host: "CachyOS", env: "CachyOS", json(REC_REMOTE_RUNS))
        #expect(r[0].isMirror && coordinatorOfRun(r[0]) == nil, "a peer: coordinator is the other machine's Run")
        #expect(!r[1].isMirror)
    }

    @Test func workerRowsLocalObservedAndRemote() {
        let d = dispatchesFromCli(host: LOCAL_HOST, json(REC_LOCAL_WORKERS))
        #expect(d.count == 4)
        let live = d[0]
        #expect(live.runId == "run_aaaa00000001" && live.taskId == "task_live" && live.host == LOCAL_HOST)
        #expect(live.workspaceId == "repo-1::/Users/dev/wt/runs-view" && live.orcaSessionId == "sess-live")
        #expect(live.outcome == "in_progress" && live.liveness == "live" && live.provider == "claude" && live.model == "claude-opus-5-5")
        let seen = d[1]
        #expect(seen.observedOnly && seen.host == "CachyOS" && seen.workspaceId == nil, "a server row: states only")
        #expect(d[2].orcaSessionId == nil && d[2].workspaceId == "repo-1::/Users/dev/wt/reply", "released: no resource, workspace from the projection")
        #expect(d[3].workerState == "abandoned" && d[3].terminalHandle == "term_0000bbbb-0000")
        let remote = dispatchesFromCli(host: "CachyOS", json(REC_REMOTE_WORKERS))
        #expect(remote[0].coordinatedFrom == "Studio Mac" && remote[0].host == "CachyOS" && remote[0].orcaSessionId == "sess-remote")
    }

    @Test func tasksWithResultAndSpecTitle() {
        let t = tasksFromCli(json(REC_TASKS))
        #expect(t.map(\.id) == ["task_done", "task_remote", "task_live"])
        #expect(t[0].outcome == "succeeded" && t[0].subject == "PR #21 open")
        #expect(t[0].createdAt == orcaTime("2026-12-11T13:58:54Z") && t[0].completedAt == orcaTime("2026-12-11T14:20:03.343Z"))
        #expect(t[2].dispatchId == "ctx_local_live" && t[2].completedAt == 0)
        let item = RunItem(task: t[2], state: .running, id: "x", at: 0)
        #expect(item.title == "Runs orchestration view", "no title: the spec's first line, without the #")
    }

    @Test func pendingQuestionsAndGatesOnly() {
        let q = questionsFromCli(json(REC_INBOX))
        #expect(q == [RunQuestion(taskId: "task_live", dispatchId: "ctx_local_live", type: "question", text: "Question")])
        let e = questionsFromCli(json(REC_INBOX_FULL))
        #expect(e.count == 1 && e[0].type == "escalation" && e[0].dispatchId == "ctx_local_live", "string payload, numeric handled")
        let g = gatesFromCli(json(REC_GATES)).filter(\.pending)
        #expect(g.map(\.id) == ["gate_2"] && g[0].question == "Keep run_unbound?")
        #expect(coordinatorFromDispatchShow(json(REC_DISPATCH_SHOW)) == .session("sess-coord"))
        #expect(coordinatorFromDispatchShow(json(#"{"dispatch":{"creator_handle":"term_9","creator_orca_session_id":null}}"#)) == .terminal("term_9"))
    }

    /// The recorded hosts as the reader returns them.
    func recorded() -> [RunsHostData] {
        var a = RunsHostData(host: local, runs: runsFromCli(host: LOCAL_HOST, env: "local", json(REC_LOCAL_RUNS)),
                             dispatches: dispatchesFromCli(host: LOCAL_HOST, json(REC_LOCAL_WORKERS)))
        a.tasks["run_aaaa00000001"] = tasksFromCli(json(REC_TASKS))
        a.coordinators["run_aaaa00000001"] = coordinatorFromDispatchShow(json(REC_DISPATCH_SHOW))
        let b = RunsHostData(host: cachy, runs: runsFromCli(host: "CachyOS", env: "CachyOS", json(REC_REMOTE_RUNS)),
                             dispatches: dispatchesFromCli(host: "CachyOS", json(REC_REMOTE_WORKERS)))
        return [a, b]
    }

    @Test func mirrorsMergeIntoTheCoordinatingRun() {
        let runs = mergeRuns(recorded())
        #expect(runs.map(\.id) == ["Local|run_aaaa00000001", "Local|run_unbound", "Local|run_aaaa00000002", "CachyOS|run_bbbb00000002"],
                "the mirror is not a Run of its own")
        let r = runs[0]
        #expect(r.coordinator == .session("sess-coord"))
        let remote = r.dispatches["task_remote"]
        #expect(remote?.host == "CachyOS" && remote?.workspaceId == "repo-9::/home/dev/orca/workspaces/app/cr01")
        #expect(remote?.runId == "run_aaaa00000001" && remote?.orcaSessionId == "sess-remote" && remote?.coordinatedFrom == nil)
        #expect(r.lastAt == orcaTime("2026-12-11 15:02:57"))
        // A Run task-list was not asked about keeps the tasks its workers name.
        #expect(!runs[2].tasksKnown && runs[2].tasks.map(\.id) == ["task_old"])
    }
}

@Suite struct RunsBoardTests {
    let DAY: Int64 = 86_400_000
    let snap = fixtureSnapshot()
    var f: Family { family(snap.workspaces) }
    let pr = demoPrStatuses()
    var runs: [BoardRun] { mergeRuns(demoRuns(now: NOW)) }

    func content(_ edit: (inout RunsQuery) -> Void = { _ in }) -> RunsContent {
        var q = RunsQuery(now: NOW)
        edit(&q)
        return runsContent(runs, snap, f, q, pr: { [pr] in pr.status($0) })
    }
    func states(_ g: RunGroup) -> [String: RunItemState] {
        Dictionary(uniqueKeysWithValues: g.allItems.map { ($0.task.id, $0.state) })
    }

    @Test func runToTasksToDispatchesToWorkspaces() {
        let c = content()
        #expect(c.groups.map(\.run.run.id) == ["run_d1a2b3c4d5e6", "run_b7c8d9e0f1a2"])
        let r1 = c.groups[0]
        #expect(r1.coordinator?.agent.title == "Checkout redesign" && r1.coordinator?.ws.name == "main")
        #expect(r1.items.map(\.task.id) == ["task_cart01", "task_pay001", "task_filt01", "task_flak01", "task_prom01"], "newest first")
        let names = Dictionary(uniqueKeysWithValues: r1.items.map { ($0.task.id, $0.ws?.name ?? "-") })
        #expect(names == ["task_cart01": "cart-totals", "task_pay001": "payment-step", "task_filt01": "search-filters",
                       "task_flak01": "flaky-tests", "task_prom01": "promo-banner"])
        #expect(r1.items.first { $0.task.id == "task_pay001" }?.ws?.host == "Build server", "a worker on the paired server, through the mirror")
        #expect(r1.items.first { $0.task.id == "task_cart01" }?.agent?.id == ws(snap, "cart-totals").agents[0].id)
        #expect(r1.hosts == ["Local", "Build server"])
        #expect(agentModelLabel(r1.items[2].dispatch, agent: r1.items[2].agent) == "claude · sonnet-5-5")
        // Run 2 lives on the build server; its coordinator's terminal is not on the board: no coordinator card.
        let r2 = c.groups[1]
        #expect(r2.run.run.host == "Build server" && r2.coordinator == nil && r2.hosts == ["Build server"])
        #expect(r2.items.first { $0.task.id == "task_docs01" }?.ws == nil, "its workspace is not on the board")
    }

    @Test func classificationOfEveryState() {
        let c = content()
        #expect(states(c.groups[0]) == ["task_cart01": .running, "task_pay001": .needsYou, "task_filt01": .review,
                                         "task_flak01": .failed, "task_prom01": .done])
        #expect(states(c.groups[1]) == ["task_hook01": .done, "task_v1pay1": .gate, "task_docs01": .question])
        let r1 = c.groups[0]
        #expect(r1.counts.running == 1 && r1.counts.waiting == 1 && r1.counts.failed == 1 && r1.counts.done == 2 && r1.counts.review == 1)
        #expect(r1.counts.shown.map(\.status) == [.working, .waiting, .failed, .done])
        #expect(c.groups[1].items.first { $0.state == .gate }?.gate?.question == "Drop the v1 payload now, or keep it for one more release?")
        #expect(c.groups[1].items.first { $0.state == .question }?.label == "asked a question")
    }

    @Test func awaitingReviewNeedsAnOpenUnmergedPr() {
        let t = RunTask(id: "t", status: "completed", outcome: "succeeded")
        let d = RunDispatch(id: "d", outcome: "succeeded", liveness: "exited")
        func st(_ prs: [PrStatus?], gate: RunGate? = nil) -> RunItemState { runItemState(t, d, gate: gate, question: nil, agent: nil, prs: prs).state }
        #expect(st([PrStatus(number: 1, state: .open)]) == .review)
        #expect(st([PrStatus(number: 1, state: .merged), PrStatus(number: 2, state: .open)]) == .review)
        #expect(st([PrStatus(number: 1, state: .merged)]) == .done)
        #expect(st([PrStatus(number: 1, state: .draft)]) == .done, "a draft is not ready for review")
        #expect(st([PrStatus(number: 1, state: .closed)]) == .done)
        #expect(st([nil]) == .done, "no answer from gh: not claimed")
        #expect(st([]) == .done)
        #expect(st([PrStatus(number: 1, state: .open)], gate: RunGate(id: "g", taskId: "t")) == .gate, "a gate comes first")
        // Still running with an open PR: not review yet.
        #expect(runItemState(RunTask(id: "t", status: "dispatched"), RunDispatch(id: "d", outcome: "in_progress", liveness: "live"),
                             gate: nil, question: nil, agent: nil, prs: [PrStatus(number: 1, state: .open)]).state == .running)
    }

    @Test func failedLostStoppedAndEscalated() {
        let running = RunTask(id: "t", status: "dispatched")
        #expect(runFailure(running, RunDispatch(id: "d", outcome: "in_progress", liveness: "lost")) == .lost)
        #expect(runFailure(running, RunDispatch(id: "d", outcome: "in_progress", liveness: "exited")) == .lost)
        #expect(runFailure(running, RunDispatch(id: "d", outcome: "in_progress", liveness: "live")) == nil)
        #expect(runFailure(running, RunDispatch(id: "d", workerState: "abandoned", outcome: "failed")) == .failed)
        #expect(runFailure(running, RunDispatch(id: "d", workerState: "stopped", outcome: "stopped", liveness: "exited")) == .stopped)
        #expect(runFailure(RunTask(id: "t", status: "failed"), nil) == .failed)
        #expect(runFailure(RunTask(id: "t", status: "completed", outcome: "succeeded"), RunDispatch(id: "d", outcome: "succeeded", liveness: "exited")) == nil,
                "a finished worker whose process exited is fine")
        #expect(runItemLabel(.failed, failure: .lost) == "lost" && runItemLabel(.failed, failure: .stopped) == "stopped")
        let q = RunQuestion(taskId: "t", dispatchId: "d", type: "escalation")
        let s = runItemState(running, RunDispatch(id: "d", outcome: "in_progress", liveness: "live"), gate: nil, question: q, agent: nil, prs: [])
        #expect(s.state == .question && runItemLabel(s.state, question: q) == "escalated")
        #expect(runItemStatus(.question) == .waiting && runItemStatus(.gate) == .waiting && runItemStatus(.failed) == .failed)
        // Blocked with no pending gate is not a gate (Orca leaves old tasks blocked after an earlier step stopped).
        #expect(runItemState(RunTask(id: "t", status: "blocked"), nil, gate: nil, question: nil, agent: nil, prs: []).state == .blocked)
        // Queued: not dispatched yet.
        #expect(runItemState(RunTask(id: "t", status: "ready"), nil, gate: nil, question: nil, agent: nil, prs: []).state == .queued)
    }

    @Test func needsYouStaysStrict() {
        // The worker blocked on a prompt is "needs you"; the gate, the question and review are not.
        let c = content()
        #expect(c.counts.needsMe == 1 + 1, "payment step's worker, plus the coordinator whose child waits")
        #expect(c.counts.running == 1 && c.counts.review == 1, "the docs worker asked a question: waiting, not running")
        // The menu bar count and the other views' Needs you pill are the same as without Runs.
        #expect(needsMeCount(snap) == filterCounts(snap, f, BoardQuery()).needsMe)
        let needs = content { $0.filters.needsMe = true }
        #expect(needs.groups.map(\.run.run.id) == ["run_d1a2b3c4d5e6"])
        #expect(needs.groups[0].items.map(\.task.id) == ["task_pay001"] && needs.groups[0].coordinator != nil)
    }

    @Test func reviewAndRunningPills() {
        let review = content { $0.filters.review = true }
        #expect(review.older == 0, "the old Run has nothing to review: no Show older row for it")
        #expect(content { $0.q = "csv importer" }.older == 1, "the old Run matches the search: Show older offers it")
        #expect(review.groups.count == 1 && review.groups[0].items.map(\.task.id) == ["task_filt01"])
        #expect(review.groups[0].coordinator == nil, "the coordinator only passes Needs you")
        #expect(review.groups[0].counts.review == 1, "the header still counts every task")
        let running = content { $0.filters.running = true }
        #expect(running.groups.flatMap(\.items).map(\.task.id) == ["task_cart01"])
    }

    @Test func recentFilteringOfRuns() {
        // Default (Recent off): 14 days. The 40-day-old Run is left out and counted for "Show older".
        let c = content()
        #expect(c.older == 1 && !c.groups.contains { $0.run.run.id == "run_0a1b2c3d4e5f" })
        let older = content { $0.showOlder = true }
        #expect(older.groups.map(\.run.run.id).contains("run_0a1b2c3d4e5f") && older.older == 0)
        #expect(older.groups.last?.run.run.id == "run_0a1b2c3d4e5f", "oldest last")
        // Recent · 1d: Run 1 is busy (running, needs you) and Run 2 waits on a gate: both stay. 30d still hides the 40-day one.
        let day = content { $0.filters.recent = true; $0.filters.recentDays = 1 }
        #expect(day.groups.count == 2)
        let month = content { $0.filters.recent = true; $0.filters.recentDays = 30 }
        #expect(month.older == 1)
        #expect(RunsQuery(filters: { var x = Filters(); x.recent = true; x.recentDays = 3; return x }()).days == 3)
        #expect(RunsQuery().days == RUNS_DEFAULT_DAYS)
    }

    @Test func idleRunAgesOutAtTheBoundary() {
        func run(_ id: String, age: Int64) -> BoardRun {
            BoardRun(run: RunRecord(id: id, createdAt: NOW - age - 1_000),
                     tasks: [RunTask(id: id + "-t", status: "completed", createdAt: NOW - age - 500, completedAt: NOW - age, outcome: "succeeded")])
        }
        let rs = [run("edge", age: 3 * DAY), run("over", age: 3 * DAY + 1), run("fresh", age: DAY)]
        var q = RunsQuery(now: NOW); q.filters.recent = true; q.filters.recentDays = 3
        let c = runsContent(rs, snap, f, q)
        #expect(c.groups.map(\.run.run.id) == ["fresh", "edge"] && c.older == 1)
    }

    @Test func onlyALiveWorkerKeepsAnOldRun() {
        let old = BoardRun(run: RunRecord(id: "old", createdAt: NOW - 30 * DAY),
                           tasks: [RunTask(id: "t", status: "dispatched", createdAt: NOW - 30 * DAY)],
                           dispatches: ["t": RunDispatch(id: "d", taskId: "t", outcome: "in_progress", liveness: "unverifiable")])
        #expect(runsContent([old], snap, f, RunsQuery(now: NOW)).older == 1, "a worker nobody can see is not proof of life")
        var live = old; live.dispatches["t"]?.liveness = "live"
        #expect(runsContent([live], snap, f, RunsQuery(now: NOW)).groups.count == 1)
        var blocked = old; blocked.tasks[0].status = "blocked"; blocked.dispatches = [:]
        #expect(runsContent([blocked], snap, f, RunsQuery(now: NOW)).older == 1)
    }

    @Test func unboundOnlyWithALiveWorker() {
        #expect(!content { $0.showOlder = true }.groups.contains { $0.run.run.id == UNBOUND_RUN })
        let live = BoardRun(run: RunRecord(id: UNBOUND_RUN, createdAt: NOW - DAY),
                            tasks: [RunTask(id: "t", status: "dispatched", createdAt: NOW - 60_000)],
                            dispatches: ["t": RunDispatch(id: "d", taskId: "t", outcome: "in_progress", liveness: "live")])
        #expect(runsContent([live], snap, f, RunsQuery(now: NOW)).groups.count == 1)
        var gone = live; gone.dispatches["t"]?.liveness = "unverifiable"
        #expect(runsContent([gone], snap, f, RunsQuery(now: NOW)).groups.isEmpty)
    }

    @Test func searchMatchesObjectiveTaskBranchAndPr() {
        let byPr = content { $0.q = "#61" }
        #expect(byPr.groups.map(\.run.run.id) == ["run_d1a2b3c4d5e6"] && byPr.groups[0].items.map(\.task.id) == ["task_filt01"])
        #expect(content { $0.q = "61" }.groups.first?.items.map(\.task.id) == ["task_filt01"])
        let branch = content { $0.q = "payment" }
        #expect(branch.groups.flatMap(\.items).map(\.task.id).contains("task_pay001"))
        let objective = content { $0.q = "retiring the v1" }
        #expect(objective.groups.map(\.run.run.id) == ["run_b7c8d9e0f1a2"] && objective.groups[0].items.count == 3, "the whole Run")
        let task = content { $0.q = "retry policy" }
        #expect(task.groups.first?.items.map(\.task.id) == ["task_docs01"])
        #expect(content { $0.q = "nothing like this" }.groups.isEmpty)
    }

    @Test func hostPickerKeepsRunsWithWorkersThere() {
        #expect(content { $0.host = "Build server" }.groups.count == 2, "Run 1 has workers on the build server")
        #expect(content { $0.host = "Local" }.groups.map(\.run.run.id) == ["run_d1a2b3c4d5e6"])
    }

    @Test func staleHostsDoNotCount() {
        var s = snap
        for i in s.workspaces.indices where s.workspaces[i].host == "Build server" { s.workspaces[i].staleSince = NOW - 300_000 }
        let c = runsContent(runs, s, family(s.workspaces), RunsQuery(now: NOW), pr: { [pr] in pr.status($0) })
        let pay = c.groups[0].allItems.first { $0.task.id == "task_pay001" }
        #expect(pay?.state == .running && pay?.ws?.staleSince != nil, "Orca's Run says it runs; the stale chat's prompt no longer counts")
        #expect(c.counts.needsMe == 0)
    }

    @Test func keyboardStopsPerRun() {
        let c = content()
        let stops = runStops(c.groups, closed: [])
        #expect(stops.first == .group(c.groups[0].key))
        #expect(stops[1] == .card(agent: c.groups[0].coordinator!.agent.id, ws: c.groups[0].coordinator!.ws.id), "the coordinator first")
        #expect(stops.filter(\.isGroup).count == 2)
        let closed = runStops(c.groups, closed: [c.groups[0].key])
        #expect(closed.count == stops.count - 6, "a collapsed Run hides its coordinator and 5 workers")
        #expect(Set(stops.map(\.id)).count == stops.count)
        #expect(allCollapsed(keys: c.groupKeys, closed: toggleAll(keys: c.groupKeys, closed: [])), "Collapse all works on Runs")
    }

    @Test func longRunsShowTheNewestAndEverythingUrgent() {
        // 8 finished tasks, then (older) a running one and one awaiting review: 5 newest + the 2 urgent ones.
        var tasks = (0..<8).map { RunTask(id: "done\($0)", status: "completed", createdAt: NOW - Int64($0) * 60_000, outcome: "succeeded") }
        tasks.append(RunTask(id: "busy", status: "dispatched", createdAt: NOW - 3_600_000))
        tasks.append(RunTask(id: "pr", status: "completed", createdAt: NOW - 7_200_000, outcome: "succeeded"))
        let filters = ws(snap, "search-filters")
        let run = BoardRun(run: RunRecord(id: "long", createdAt: NOW - DAY), tasks: tasks,
                           dispatches: ["busy": RunDispatch(id: "d1", taskId: "busy", outcome: "in_progress", liveness: "live"),
                                        "pr": RunDispatch(id: "d2", taskId: "pr", workspaceId: filters.worktreeId, outcome: "succeeded")])
        let g = runsContent([run], snap, f, RunsQuery(now: NOW), pr: { [pr] in pr.status($0) }).groups[0]
        let collapsed = runShownItems(g, expanded: false, searching: false)
        #expect(collapsed.shown.map(\.task.id) == ["done0", "done1", "done2", "done3", "done4", "busy", "pr"] && collapsed.hidden == 3)
        let open = runShownItems(g, expanded: true, searching: false)
        #expect(open.shown.count == 10 && open.hidden == 3, "expanded shows all and keeps the count for Show less")
        #expect(runShownItems(g, expanded: false, searching: true).shown.count == 10)
        #expect(runStops([g], closed: [], expanded: []).count == 1, "no chat on the board for these workers: only the header")
    }

    @Test func aWorkerNeverBorrowsAnotherChat() {
        // A worker in a shared worktree without a session or terminal match: the workspace, but no chat.
        let main = ws(snap, "main")
        let d = RunDispatch(id: "d", host: main.host, workspaceId: main.worktreeId, outcome: "succeeded")
        let found = findWorker(d, in: snap)
        #expect(found.ws?.id == main.id && found.agent == nil)
        var withSession = d; withSession.orcaSessionId = "c-main-old"
        #expect(findWorker(withSession, in: snap).agent?.title == "Old cleanup")
        #expect(findCoordinator(.terminal("term_nope"), host: "Local", in: snap) == nil)
    }

    @Test func coordinatorFromTheRunsMail() {
        let mail = json(#"{"messages":[{"type":"worker_done","from":"structworker_1","to":"run:run_x"},{"type":"status","from":"run:run_x","to":"dispatch:ctx_1"},{"type":"status","from":"orca_session_id:coord-1","to":"dispatch:ctx_2"}]}"#)
        #expect(coordinatorFromInbox(mail) == .session("coord-1"))
        #expect(coordinatorFromInbox(json(REC_INBOX)) == nil)
    }

    @Test func reviewFilterIsSavedAndOldFiltersStillLoad() throws {
        var fl = Filters(); fl.review = true
        let back = try JSONDecoder().decode(Filters.self, from: JSONEncoder().encode(fl))
        #expect(back.review)
        let old = try JSONDecoder().decode(Filters.self, from: Data(#"{"needsMe":true,"recent":true,"recentDays":3}"#.utf8))
        #expect(!old.review && old.needsMe && old.recentDays == 3)
    }
}

@Suite struct RunsReaderTests {
    final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [[String]] = []
        func add(_ a: [String]) { lock.lock(); all.append(a); lock.unlock() }
        var value: [[String]] { lock.lock(); defer { lock.unlock() }; return all }
    }

    func runArg(_ a: [String]) -> String? { a.firstIndex(of: "--run").map { a[$0 + 1] } }

    func runner(_ calls: Calls) -> CliRunner {
        CliRunner { args in
            calls.add(args)
            let env = args.last ?? ""
            switch args.dropFirst().first ?? "" {
            case "run-list": return .result(json(env == "local" ? REC_LOCAL_RUNS : REC_REMOTE_RUNS))
            case "worker-list": return .result(json(env == "local" ? REC_LOCAL_WORKERS : REC_REMOTE_WORKERS))
            case "task-list": return .result(json(args.contains("run_aaaa00000001") ? REC_TASKS : #"{"tasks":[]}"#))
            case "gate-list": return .result(json(REC_GATES))
            case "inbox": return .result(json(REC_INBOX))
            case "dispatch-show": return .result(json(REC_DISPATCH_SHOW))
            default: return .failure("unexpected")
            }
        }
    }

    @Test func readsOnlyAndCaches() async {
        let calls = Calls()
        let cache = RunsCache()
        let hosts = [CliHost(env: "local", label: LOCAL_HOST), CliHost(env: "CachyOS", label: "CachyOS")]
        let now = orcaTime("2026-12-11T15:30:00Z")
        let data = await RunsReader.read(runner(calls), hosts: hosts, now: now, days: 14, cache: cache)
        for c in calls.value {
            #expect(c.first == "orchestration" && RUNS_READ_COMMANDS.contains(c[1]), "read-only: \(c)")
            #expect(c.suffix(2).first == "--environment")
        }
        let runs = mergeRuns(data)
        let r = runs.first { $0.run.id == "run_aaaa00000001" }
        #expect(r?.coordinator == .session("sess-coord"))
        #expect(r?.gates.map(\.id) == ["gate_2"] && r?.questions.count == 1)
        // The mirror is never asked about; the 3-month-old Run only because a worker of it is in the list.
        let asked = calls.value.filter { $0[1] == "task-list" }.compactMap(runArg)
        #expect(!asked.contains("run_bbbb00000001"))
        #expect(Set(asked) == ["run_aaaa00000001", "run_unbound", "run_aaaa00000002", "run_bbbb00000002"])
        // Second read: the finished Runs' tasks and the found coordinator come from the cache; the busy Run is asked again.
        let before = calls.value.count
        _ = await RunsReader.read(runner(calls), hosts: hosts, now: now, days: 14, cache: cache)
        let second = Array(calls.value[before...])
        let again = second.filter { $0[1] == "task-list" }.compactMap(runArg)
        #expect(again == ["run_aaaa00000001"])
        #expect(!second.contains { $0[1] == "dispatch-show" })
    }

    @Test func aHostThatFailsReportsAndOthersStillRead() async {
        let r = CliRunner { args in
            if args.last == "CachyOS" { return .failure("connect ECONNREFUSED") }
            switch args[1] {
            case "run-list": return .result(json(REC_LOCAL_RUNS))
            case "worker-list": return .result(json(REC_LOCAL_WORKERS))
            default: return .result(json("{}"))
            }
        }
        let data = await RunsReader.read(r, hosts: [CliHost(env: "local", label: LOCAL_HOST), CliHost(env: "CachyOS", label: "CachyOS")],
                                         now: orcaTime("2026-12-11T15:30:00Z"), days: 14, cache: RunsCache())
        #expect(data.count == 2 && data[0].error == nil && data[1].error == "connect ECONNREFUSED")
        #expect(mergeRuns(data).contains { $0.run.id == "run_aaaa00000001" })
    }
}
