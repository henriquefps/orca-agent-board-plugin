import AgentBoardCore
import Foundation
import NIOEmbedded
import NIOWebSocket
import OrcaLink
import Testing
@testable import EngineKit

/// The model, scripted: each rule answers when its words are in a line of the piece, in the lines' order, so the same
/// chat gives the same answers however it is cut in pieces.
final class ScriptedTasks: TaskReader, @unchecked Sendable {
    typealias Rule = (needle: String, change: (_ id: String, _ in: TaskInput) -> [TaskChange])
    private let lock = NSLock()
    private var _inputs: [TaskInput] = []
    var rules: [Rule] = []
    /// The next calls fail with these (nil: that one answers).
    var failures: [String?] = []
    var usage: InboxUsage? = InboxUsage(provider: "anthropic", model: "claude-haiku-5-5", input: 10_000, output: 1000) // $0.0015
    var inputs: [TaskInput] { lock.withLock { _inputs } }

    /// What each comment says, by its words, and the inputs it was read with.
    var comments: [String: TaskCommentAnswer] = [:]
    private var _commented: [TaskCommentInput] = []
    var commented: [TaskCommentInput] { lock.withLock { _commented } }
    func comment(_ i: TaskCommentInput, model: String) async throws -> TaskCommentAnswer {
        let fail = lock.withLock { _commented.append(i); return failures.isEmpty ? nil : failures.removeFirst() }
        if let fail { throw InboxAIError(description: fail) }
        var a = comments[i.comment] ?? TaskCommentAnswer(why: "nothing new")
        a.usage = usage
        return a
    }

    func read(_ i: TaskInput, model: String) async throws -> TaskAnswer {
        let fail = lock.withLock { _inputs.append(i); return failures.isEmpty ? nil : failures.removeFirst() }
        if let fail { throw InboxAIError(description: fail) }
        var out: [TaskChange] = [], opened: [String: String] = [:]
        for l in i.lines { for r in rules where l.text.contains(r.needle) {
            for var c in r.change(l.id, i) {
                // `=Title`: the listed task of that title, or the one this answer opened.
                if c.task.hasPrefix("=") {
                    let t = String(c.task.dropFirst())
                    c.task = i.tasks.first { $0.title == t }?.id ?? opened[t] ?? "none"
                } else if c.task == "new" { opened[c.title] = "new\(opened.count + 1)"; c.task = opened[c.title]! }
                out.append(c)
            }
        } }
        return TaskAnswer(changes: out, usage: usage)
    }
}

final class PsText: @unchecked Sendable {
    private let lock = NSLock()
    private var _text = #"{"worktrees":[]}"#
    var text: String { get { lock.withLock { _text } } set { lock.withLock { _text = newValue } } }
}

/// Invented chats on a fake host, the engine and one browser; time goes a minute at a time.
@MainActor
final class TaskWorld {
    let engine: Engine, server: Server, tasks: Tasks, inbox: Inbox
    let host = FakeChatHost(), model = ScriptedTasks(), ch = EmbeddedChannel(), dir = tempDir()
    let psText: PsText
    /// Each chat's title and time, as the board shows it.
    var board: [String: (title: String, at: Int64)] = [:] { didSet { psText.text = ps() } }
    /// The chats that work now, and those that wait on an approval.
    var working: Set<String> = [] { didSet { host.working = working; psText.text = ps() } }
    /// The chats with a background command still running, whatever their turn does.
    var background: Set<String> = [] { didSet { psText.text = ps() } }
    /// What the board says each chat was last sent.
    var prompts: [String: String] = [:] { didSet { psText.text = ps() } }
    var waiting: Set<String> = [] { didSet { psText.text = ps() } }
    var browser = 0, now = NOW, asks = 0
    var list: [String: WireValue] = [:], settings: WireValue = .null, replies: [String: WireValue] = [:]

    /// `service`: the tasks come from there, not from the ledger.
    init(on: Bool = true, reader: TaskReader? = nil, service: DemoTaskService? = nil) async {
        _ = testSetup
        var o = Engine.Options()
        o.paths = testPaths(tempDir())
        o.pullRequests = false; o.poll = false
        let box = PsText()
        o.cli = CliRunner(fake: { args in
            switch Array(args.prefix(2)) {
            case ["environment", "list"]: return .result(JSON.parse(Data(#"{"environments":[]}"#.utf8))!)
            case ["repo", "list"]: return .result(JSON.parse(Data(#"{"repos":[{"id":"r1","path":"/src/shop","displayName":"Shop","gitRemoteIdentity":{"canonicalKey":"github.com/acme/shop"}}]}"#.utf8))!)
            case ["worktree", "ps"]: return .result(JSON.parse(Data(box.text.utf8))!)
            default: return .failure("unexpected")
            }
        })
        let e = Engine(storage: MemoryPrefsStorage([PrefKey.floatingChats: .bool(false)]), send: { _ in }, options: o)
        engine = e; psText = box
        server = Server(engine: e)
        inbox = Inbox(store: nil)
        tasks = Tasks(engine: e, inbox: inbox, dir: dir)
        tasks.reader = reader ?? model
        tasks.retryDelay = {}
        e.chatPortOverride = host
        e.fanout = { [unowned server] in server.fanout(full: $0) }
        e.onSnapshot = { [unowned server] in server.tasks?.observe($0) }
        tasks.clock = { [unowned self] in self.now }
        inbox.clock = tasks.clock
        server.connectTasks(service.map { TaskService(engine: e, address: URL(string: "https://tasks.example.com")!, dir: tempDir(), call: $0.call) }) { [tasks] in tasks }
        server.taskService?.clock = tasks.clock
        service?.clock = tasks.clock
        browser = server.open(ch)
        server.receive(browser, #"{"type":"client.hello"}"#)
        if service != nil { await poll() } else if on { await send("tasks.setOn", ["on": true]) }
    }

    func step(_ sid: String, _ turn: String?, _ body: [String: Any]) {
        now += 60_000
        let n = host.journals[sid]?.count ?? 0
        host.journals[sid, default: []].append(["itemId": "\(sid)-\(n)", "revision": 1, "sequence": n, "observedAt": now, "body": body,
                                                "turnScope": turn.map { ["kind": "turn", "turnItemId": $0] } ?? ["kind": "thread"]])
    }

    /// One turn: what came in, its steps, the agent's answer. Not read before `read()`.
    func turn(_ sid: String, _ person: String? = nil, mail: [String: Any]? = nil, steps: [(String, String)] = [], _ agent: String) {
        let id = "\(sid)-turn-\(host.journals[sid]?.count ?? 0)"
        step(sid, nil, mail ?? DemoChat.text("user", person ?? ""))
        for s in steps { step(sid, id, DemoChat.tool("Bash", ["command": s.0], s.1)) }
        step(sid, id, DemoChat.text("assistant", agent))
        board[sid] = (board[sid]?.title ?? sid, now)
    }

    /// The machine is read again, and the chats that ended a turn after it.
    func read() async {
        await engine.refresh()
        await settle()
    }

    /// The task service is asked what changed.
    func poll() async {
        await server.taskService?.sync()
        await settle()
    }

    /// What `orca worktree ps` says of the board now.
    func ps() -> String {
        let agents: [[String: Any]] = board.map { sid, c in
            let turn = working.contains(sid) ? "working" : waiting.contains(sid) ? "waiting" : "done"
            return ["paneKey": "structured-agent-session-\(sid):leaf", "orcaSessionId": sid, "agentType": "claude", "state": turn == "done" && background.contains(sid) ? "working" : turn, "mainAgent": ["state": turn, "stateStartedAt": c.at], "conversationName": c.title, "prompt": prompts[sid] ?? "", "updatedAt": c.at, "children": []]
        }
        let w: [String: Any] = ["worktreeId": "r1::/src/shop", "repoId": "r1", "repo": "shop", "path": "/src/shop", "branch": "refs/heads/main", "displayName": "main", "isMainWorktree": true, "agents": agents]
        return String(decoding: try! JSONSerialization.data(withJSONObject: ["worktrees": [w]]), as: UTF8.self)
    }
    static let card = "Local|r1::/src/shop|"

    func settle() async {
        for _ in 0..<1000 where !tasks.idle || server.taskService?.sending ?? 0 > 0 || engine.inputs.refreshing { try? await Task.sleep(nanoseconds: 10_000_000) }
        engine.emit()
        drain()
    }

    /// The browser's list, from the `tasks` lines it got.
    func drain() {
        while let f = try? ch.readOutbound(as: WebSocketFrame.self) {
            guard let v = WireValue.parse(Data(String(buffer: f.data).utf8)) else { continue }
            if v["type"]?.string == "reply", let id = v["id"]?.string { replies[id] = v }
            guard v["type"]?.string == "tasks" else { continue }
            if v["full"] == .bool(true) { list = [:] }
            for t in v["tasks"]?.array ?? [] { list[t["id"]!.string!] = t }
            for r in v["removed"]?.strings ?? [] { list[r] = nil }
            settings = v
        }
    }

    @discardableResult
    func send(_ type: String, _ fields: [String: Any]) async -> WireValue? {
        asks += 1
        let data = try! JSONSerialization.data(withJSONObject: fields.merging(["type": type, "id": "\(asks)"]) { $1 })
        server.receive(browser, String(decoding: data, as: UTF8.self))
        for _ in 0..<1000 { drain(); if replies["\(asks)"] != nil { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
        await settle()
        return replies["\(asks)"]
    }

    func task(_ title: String) -> WireValue? { list.values.first { $0["title"]?.string == title } }
    func id(_ title: String) -> String { task(title)?["id"]?.string ?? "" }
    /// The ledger's state: `stopped` is one in progress that nobody works on now.
    func state(_ title: String) -> String? { task(title).flatMap(Self.state) }
    static func state(_ t: WireValue) -> String? { t["stopped"] == .bool(true) ? "doing" : t["state"]?.string }
    /// Title, state and steps of every task.
    var summary: [String] {
        list.values.map { t in "\(t["title"]!.string!): \(Self.state(t)!) " + (t["steps"]?.array ?? []).map { $0["done"] == .bool(true) ? "x" : "-" }.joined() }.sorted()
    }

    /// Orca's mail as a chat gets it, with the ids it carries.
    static func mail(from sid: String, type: String, id: String = "msg_1", _ subject: String, body: String = "") -> [String: Any] {
        let head = "──── From: \(sid.uppercased()) (orca_session_id:\(sid)) (\(type)) ────\nSubject: "
        let text = head + subject + "\n" + body + "\n[Reply: orca orchestration reply --id \(id) --body \"...\"]\n"
        let s0 = head.utf16.count, s1 = s0 + subject.utf16.count
        return ["kind": "message", "role": "user", "blocks": [["type": "text", "text": text]],
                "from": ["kind": "agent", "senders": [["party": ["address": "orca_session_id:\(sid)"], "name": sid]],
                         "orchestration": ["message": "mail-notice", "messages": [["messageId": id, "from": "orca_session_id:\(sid)", "content": ["subject": [s0, s1], "body": [s1 + 1, s1 + 1 + body.utf16.count]]]]]]]
    }
}

@MainActor
@Suite struct TasksTests {
    /// A chat about one task: the export button.
    static func asked(_ w: TaskWorld) async {
        w.model.rules = [("Add the export button", { l, _ in [TaskChange(task: "new", evidence: l, quote: "Add the export button", title: "Export button", state: .doing)] })]
        w.turn("a", "Add the export button to the orders page", "On it: the button is in, the format is next.")
        await w.read()
    }

    @Test func aProposalBecomesATaskOnlyOnceThePersonSaysYes() async throws {
        let w = await TaskWorld()
        // The model jumps the gun and calls the agent's offer a task: the engine refuses it, whatever the state.
        w.model.rules = [
            ("I could cache the images", { l, _ in [TaskChange(task: "new", evidence: l, title: "Cache the images", state: .todo)] }),
            ("Sim", { l, i in i.before?.text.contains("cache the images") == true ? [TaskChange(task: "new", evidence: l, quote: "Sim", title: "Cache the images", state: .doing)] : [] }),
        ]
        w.turn("a", "Why is the page slow?", "The images. I could cache the images in the browser. Want it?")
        await w.read()
        #expect(w.list.isEmpty && w.model.inputs.count == 1)
        w.turn("a", "What would it cost?", "Nothing, it is only a header. I could cache the images today.")
        await w.read()
        #expect(w.list.isEmpty)
        w.turn("a", "Sim", "Started.")
        await w.read()
        let t = try #require(w.task("Cache the images"))
        #expect(TaskWorld.state(t) == "doing" && t["project"]?.string == "Shop")
        // Its history opens the chat at the "Sim", in his words; the call read that turn and the message before it alone.
        let e = try #require(t["history"]?.array?.first)
        #expect(e["text"]?.string == "Sim" && e["by"]?.string == "person" && e["chat"]?.string == "a" && e["item"]?.string == "a-4")
        #expect(t["chats"]?.array?.first?["cardId"]?.string == TaskWorld.card + "a" && t["chats"]?.array?.first?["role"]?.string == "asked")
        #expect(w.model.inputs.last?.lines.map(\.text) == ["Sim", "Started."])
    }

    static let plan: [ScriptedTasks.Rule] = [
        ("do the header, then the footer, then the menu", { l, _ in [TaskChange(task: "new", evidence: l, title: "Header, footer and menu", state: .doing,
                                                                             steps: [.init(title: "Header"), .init(title: "Footer"), .init(title: "Menu")])] }),
        ("The header is done", { l, _ in [TaskChange(task: "=Header, footer and menu", evidence: l, quote: "The header is done", steps: [.init(n: 1, done: true)])] }),
        // The model says nothing of the plan it leaves half done: the engine parks it.
        ("look at the login bug", { l, _ in [TaskChange(task: "new", evidence: l, quote: "look at the login bug", title: "Login bug", state: .doing)] }),
        ("not now, leave it", { l, _ in [TaskChange(task: "=Login bug", evidence: l, quote: "not now, leave it", state: .parked)] }),
        ("back to the plan", { l, _ in [TaskChange(task: "=Header, footer and menu", evidence: l, state: .doing)] }),
        ("Footer and menu are in", { l, _ in [TaskChange(task: "=Header, footer and menu", evidence: l, state: .done, steps: [.init(n: 2, done: true), .init(n: 3, done: true)])] }),
    ]
    static func planned(_ w: TaskWorld) {
        w.turn("a", "do the header, then the footer, then the menu", "The header is done. Next the footer.")
        w.turn("a", "First look at the login bug", "Looking: the token expires too early. Shall I fix it?")
        w.turn("a", "not now, leave it", "Fine.")
    }

    @Test func aDivertedPlanStaysOnTheListWithItsSteps() async throws {
        let w = await TaskWorld()
        w.model.rules = Self.plan
        await w.read()
        Self.planned(w)
        await w.read()
        #expect(w.summary == ["Header, footer and menu: parked x--", "Login bug: parked "])
        let t = try #require(w.task("Header, footer and menu"))
        #expect(t["steps"]?.array?.first?["proof"]?.string == "The header is done")
        #expect(t["history"]?.array?.first?["text"]?.string == "look at the login bug", "what parked it")
        #expect(w.task("Login bug")?["history"]?.array?.first?["text"]?.string == "not now, leave it")
        // Quiet once nobody mentions it for days, by itself.
        w.now += Tasks.quietMs
        await w.settle()
        #expect(w.task("Login bug")?["quiet"] == .bool(true))
    }

    /// The same chat read turn by turn, and later from its history in small pieces: one list. The history is measured first,
    /// asks the model only when started, and goes on where it stopped.
    @Test func theHistoryInPiecesEndsWithTheSameList() async throws {
        let live = await TaskWorld()
        live.model.rules = Self.plan
        for part in 0..<4 {
            if part < 1 { Self.planned(live) } else { live.turn("a", part == 2 ? "back to the plan" : "thanks", part == 2 ? "Footer and menu are in." : "Ok.") }
            await live.read()
        }

        let w = await TaskWorld(on: false)
        w.model.rules = Self.plan
        Self.planned(w)
        for _ in 0..<3 { w.turn("a", "thanks", String(repeating: "A long report. ", count: 600)) }
        w.turn("a", "back to the plan", "Footer and menu are in.")
        w.turn("a", "thanks", "Ok.")
        w.turn("worker", mail: DemoChat.mail(from: ["address": "orca_session_id:a", "name": "a"], type: "handoff", subject: "s", body: "b"), "Done.")
        await w.read()
        await w.send("tasks.setOn", ["on": true])
        await w.read()
        #expect(w.model.inputs.isEmpty && w.list.isEmpty, "the past is not read by itself")
        let plan = try #require(await w.send("tasks.planHistory", ["days": 7])?["result"])
        #expect(plan["chats"]?.array?.map { $0["chat"]?.string } == ["a"], "only the chats he types in")
        #expect(plan["messages"]?.int == 16 && plan["pieces"]?.int == 2 && (plan["usd"]?.double ?? 0) > 0 && w.model.inputs.isEmpty)
        #expect(await w.send("tasks.startHistory", ["chats": ["a"]])?["ok"] == .bool(true))
        #expect(w.summary == live.summary && w.summary == ["Header, footer and menu: done xxx", "Login bug: parked "])
        #expect(w.settings["history"]?["done"]?.int == 2 && w.settings["history"]?["running"] == .bool(false) && w.settings["history"]?["ended"] == nil)
        #expect(w.model.inputs.count == 2 && w.model.inputs[1].tasks.map(\.title).sorted() == ["Header, footer and menu", "Login bug"], "the list is carried forward")
        // Read once: nothing is left, and the next turn is read alone.
        #expect(await w.send("tasks.planHistory", ["days": 7])?["result"]?["pieces"]?.int == 0)
        w.turn("a", "and now?", "Nothing left.")
        await w.read()
        #expect(w.model.inputs.count == 3 && w.model.inputs[2].lines.count == 2)
    }

    @Test func aHistoryThatFailsGoesOnFromWhereItStopped() async throws {
        let w = await TaskWorld()
        w.model.rules = Self.plan
        await w.read()
        w.board["a"] = ("a", w.now - 1)
        Self.planned(w)
        for _ in 0..<3 { w.turn("a", "thanks", String(repeating: "A long report. ", count: 600)) }
        w.turn("a", "back to the plan", "Footer and menu are in.")
        w.tasks.onSince = w.now
        await w.read()
        // The API is down for the second piece and its retry.
        w.model.failures = [nil, "HTTP 529", "HTTP 529"]
        await w.send("tasks.startHistory", ["chats": ["a"]])
        #expect(w.settings["history"]?["ended"]?.string == "failed" && w.summary == ["Header, footer and menu: parked x--", "Login bug: parked "])
        await w.send("tasks.startHistory", ["chats": ["a"]])
        #expect(w.summary == ["Header, footer and menu: done xxx", "Login bug: parked "] && w.model.inputs.count == 4, "the first piece is not read again")
    }

    @Test func workHandedToAnotherChatWaitsForItsAnswer() async throws {
        let w = await TaskWorld()
        w.board["worker"] = ("Totals", w.now); w.board["lost"] = ("Copy", w.now)
        w.host.workers = [ChatWorker(LinkJSON(["dispatchId": "ctx_aa1", "title": "Totals", "state": "working", "host": "local", "chatSessionId": "worker", "startedAt": 5]))]
        w.model.rules = [
            ("Fix the totals", { l, _ in [TaskChange(task: "new", evidence: l, title: "Cart totals", state: .doing)] }),
            ("Ask the copy chat", { l, _ in [TaskChange(task: "new", evidence: l, title: "Empty cart text", state: .doing)] }),
        ]
        await w.read()
        w.turn("a", "Fix the totals, with a worker", steps: [("orca orchestration worker-start --spec x --task-title Totals", #"{"dispatchId":"ctx_aa1","runId":"run_1"}"#)], "A worker has it.")
        w.turn("b", "Ask the copy chat for a text", steps: [(#"orca orchestration send --to orca_session_id:lost --type question --subject "Text?""#, "Sent msg_9f")], "Asked.")
        await w.read()
        func other(_ title: String) -> WireValue? { w.task(title)?["chats"]?.array?.last }
        #expect(other("Cart totals")?["id"]?.string == "worker" && other("Cart totals")?["role"]?.string == "works" && other("Cart totals")?["waiting"]?.int != nil)
        #expect(other("Cart totals")?["cardId"]?.string == TaskWorld.card + "worker" && other("Cart totals")?["title"]?.string == "Totals")
        // The worker's own chat: he never typed there, so no model reads it.
        let calls = w.model.inputs.count
        w.turn("worker", mail: DemoChat.mail(from: ["address": "orca_session_id:a", "name": "a"], type: "dispatch", subject: "Totals", body: "Fix the totals"), "Done.")
        await w.read()
        #expect(w.model.inputs.count == calls && w.list.count == 2)
        // It asks something: still awaited. It reports: the loop closes. The other chat never answers.
        w.turn("a", mail: TaskWorld.mail(from: "worker", type: "question", "Per line?"), "Told it.")
        await w.read()
        #expect(other("Cart totals")?["waiting"]?.int != nil)
        w.turn("a", mail: TaskWorld.mail(from: "worker", type: "worker_done", "Totals done", body: #"{"dispatchId":"ctx_aa1"}"#), "The worker finished.")
        await w.read()
        #expect(other("Cart totals")?["waiting"] == nil)
        #expect(w.task("Cart totals")?["history"]?.array?.contains { $0["what"]?.string == "answered" && $0["item"]?.string?.hasPrefix("a-") == true } == true)
        #expect(w.model.inputs.last?.lines.first?.task == "t1", "the model is told which task the report is about")
        #expect(other("Empty cart text")?["id"]?.string == "lost" && other("Empty cart text")?["role"]?.string == "consulted" && other("Empty cart text")?["waiting"]?.int != nil)
        #expect(w.state("Empty cart text") == "doing")
    }

    /// Chat `a` asked for the totals and started worker `ctx_aa1` on them.
    static func handedOff(_ w: TaskWorld) async {
        w.board["worker"] = ("Totals", w.now)
        w.host.workers = [worker("working")]
        w.model.rules = [("Fix the totals", { l, _ in [TaskChange(task: "new", evidence: l, title: "Cart totals", state: .doing)] })]
        await w.read()
        w.turn("a", "Fix the totals, with a worker", steps: [("orca orchestration worker-start --spec x --task-title Totals", #"{"dispatchId":"ctx_aa1","runId":"run_1"}"#)], "A worker has it.")
        await w.read()
    }
    static func worker(_ state: String) -> ChatWorker {
        ChatWorker(LinkJSON(["dispatchId": "ctx_aa1", "title": "Totals", "state": state, "host": "local", "chatSessionId": "worker", "startedAt": 5]))
    }
    static func report(_ outcome: String) -> [String: Any] {
        TaskWorld.mail(from: "worker", type: "worker_done", "Totals", body: #"[Payload: {"taskId":"task_1","dispatchId":"ctx_aa1","outcome":"\#(outcome)"}]"#)
    }
    /// What the task's history says came back, and whether it still awaits the worker and shows in progress.
    static func came(_ w: TaskWorld) -> String {
        let t = w.task("Cart totals")
        let said = (t?["history"]?.array ?? []).compactMap { $0["what"]?.string }.filter { ["answered", "failed", "stopped"].contains($0) }
        let waits = t?["chats"]?.array?.contains { $0["waiting"]?.int != nil } == true
        return "\(said.joined(separator: " "))|\(waits ? "waiting" : "closed")|\(t?["stopped"] == .bool(true) ? "nobody" : t?["state"]?.string ?? "")"
    }

    @Test(arguments: [("failed", "failed"), ("succeeded", "answered")])
    func aWorkersReportSaysHowItWent(_ outcome: String, _ said: String) async throws {
        let w = await TaskWorld()
        await Self.handedOff(w)
        // A model that takes any report for the work finished: a failed one finishes nothing.
        w.model.rules = [("Totals", { l, _ in outcome == "failed" ? [TaskChange(task: "=Cart totals", evidence: l, state: .done)] : [] })]
        w.turn("a", mail: Self.report(outcome), "Noted.")
        await w.read()
        #expect(Self.came(w) == "\(said)|closed|nobody" && w.list.count == 1)
    }

    @Test(arguments: ["failed", "stopped"])
    func aWorkerThatIsGoneWithoutAReportClosesItsWaitAtOnce(_ state: String) async throws {
        let w = await TaskWorld()
        await Self.handedOff(w)
        // Out of contact, or done with its report still on the way: it is still awaited.
        for unsure in ["unverifiable", "completed"] {
            w.host.workers = [Self.worker(unsure)]; w.now += 60_000
            await w.read()
            #expect(Self.came(w) == "|waiting|doing")
        }
        w.host.workers = [Self.worker(state)]; w.now += 60_000
        await w.read()
        #expect(Self.came(w) == "\(state)|closed|nobody" && w.list.count == 1)
        // Nothing is awaited now, so nothing is asked.
        let reads = w.host.workerReads
        w.now += 60_000
        await w.read()
        #expect(w.host.workerReads == reads)
    }

    /// A paired server's worker leaves the list once it settled: this machine's record of it says how.
    @Test func aPairedServersWorkerThatWasStoppedIsNotAwaited() async throws {
        let w = await TaskWorld()
        await Self.handedOff(w)
        w.host.workers = []
        w.host.homes["ctx_aa1"] = ChatWorkerHome(worktreeId: nil, chatSessionId: nil, agent: nil, state: "abandoned")
        w.now += 60_000
        await w.read()
        #expect(Self.came(w) == "stopped|closed|nobody")
    }

    /// The model parks what the chat had delivered or passed on, quoting the request that came next: neither was put aside.
    @Test func aNewRequestDoesNotParkWhatWasDeliveredOrHandedOff() async throws {
        let w = await TaskWorld()
        w.board["app"] = ("App", w.now)
        w.model.rules = [
            ("Add the search", { l, _ in [TaskChange(task: "new", evidence: l, title: "Search", state: .doing)] }),
            ("pass the search to the app chat", { l, _ in [TaskChange(task: "new", evidence: l, title: "Search in the app", state: .doing)] }),
            ("Sent another agent", { l, _ in [TaskChange(task: "=Search in the app", evidence: l, handoffs: [l])] }),
            ("fix the footer", { l, _ in [TaskChange(task: "new", evidence: l, quote: "fix the footer", title: "Footer", state: .doing),
                                          TaskChange(task: "=Search in the app", evidence: l, quote: "Now fix the footer", state: .parked)] }),
            ("not now, leave the footer", { l, _ in [TaskChange(task: "=Footer", evidence: l, quote: "not now, leave the footer", state: .parked),
                                                     TaskChange(task: "new", evidence: l, quote: "check the prices", title: "Prices", state: .doing)] }),
            ("carries the search and the footer", { l, _ in ["=Search", "=Footer"].map { TaskChange(task: $0, evidence: l, state: .done) } }),
            ("The app has it", { l, _ in [TaskChange(task: "=Search in the app", evidence: l, state: .done)] }),
        ]
        await w.read()
        w.turn("a", "Add the search", "It is in and merged.")
        await w.read()
        w.turn("a", "pass the search to the app chat", steps: [(#"orca orchestration send --to orca_session_id:app --subject "Search""#, "Sent msg_7a")], "Passed on.")
        await w.read()
        w.turn("a", "Now fix the footer", "Half of it is done.")
        await w.read()
        #expect(w.summary == ["Footer: doing ", "Search in the app: doing ", "Search: doing "])
        #expect(w.task("Search in the app")?["chats"]?.array?.last?["waiting"]?.int != nil, "it waits on the app's chat")
        // His own "not now" parks, also next to another request; the release then finishes what it carries, parked or not.
        w.turn("a", "not now, leave the footer. check the prices", "Looking.")
        await w.read()
        #expect(w.state("Footer") == "parked")
        w.turn("a", "thanks", "v2 is out and carries the search and the footer.")
        w.turn("a", mail: TaskWorld.mail(from: "app", type: "status", id: "msg_7b", "Search", body: "The app has it."), "The app chat finished.")
        await w.read()
        #expect(w.summary == ["Footer: done ", "Prices: doing ", "Search in the app: done ", "Search: done "])
    }

    /// The model calls a plan done once it is written, with every phase ticked: it is the work, and none of it is done yet.
    @Test func aPlanIsTheWorkWithItsPhasesAsSteps() async throws {
        let w = await TaskWorld()
        w.model.rules = [
            ("write a plan to change the payments", { l, _ in [TaskChange(task: "new", evidence: l, title: "Write a payments plan", state: .doing)] }),
            ("Phase 1: wrap", { l, _ in [TaskChange(task: "=Write a payments plan", evidence: l, title: "Change the payments", state: .done, expects: "Say when to start.",
                                                    steps: [.init(title: "Phase 1", done: true), .init(title: "Phase 2", done: true), .init(title: "Phase 3", done: true)], plan: true)] }),
            ("start with phase 1", { l, _ in [TaskChange(task: "new", evidence: l, title: "Phase 1", state: .doing)] }),
            ("Phase 1 is merged", { l, _ in [TaskChange(task: "=Change the payments", evidence: l, links: [.init(ref: "#21", step: 1)])] }),
            ("stop there for now", { l, _ in [TaskChange(task: "=Change the payments", evidence: l, quote: "stop there for now", state: .parked)] }),
        ]
        await w.read()
        w.turn("a", "write a plan to change the payments", "Phase 1: wrap the old code. Phase 2: connect the new one. Phase 3: move everyone.")
        await w.read()
        #expect(w.summary == ["Change the payments: you ---"] && w.task("Change the payments")?["expects"]?.string == "Say when to start.")
        w.turn("a", "start with phase 1", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/21\n"), ("gh pr merge 21 --squash", "Merged")], "Phase 1 is merged (#21).")
        await w.read()
        #expect(w.summary == ["Change the payments: doing x--"])
        w.turn("a", "stop there for now", "Ok.")
        await w.read()
        #expect(w.summary == ["Change the payments: parked x--"])
        #expect(w.task("Change the payments")?["steps"]?.array?.first?["proof"]?.string == "PR #21")
    }

    /// How the agent goes about one request is no plan of his: the model's steps are left out, and the release ends the task.
    @Test func howTheAgentDoesOneRequestIsNotSteps() async throws {
        let w = await TaskWorld()
        w.model.rules = [
            ("Build a tool that prints", { l, _ in [TaskChange(task: "new", evidence: l, title: "Label printing tool", state: .doing,
                                                               steps: [.init(title: "Create the repository"), .init(title: "Read the orders"), .init(title: "Write the tests")])] }),
            ("go on", { l, _ in [TaskChange(task: "=Label printing tool", evidence: l, steps: [.init(title: "Create the repository"), .init(title: "Read the orders"), .init(title: "Write the tests")])] }),
            ("v0.1.0 is out", { l, _ in [TaskChange(task: "=Label printing tool", evidence: l, state: .done, steps: [.init(n: 1, done: true)])] }),
        ]
        await w.read()
        w.turn("a", "Build a tool that prints the day's labels", "My way:\n1. Create the repository.\n2. Read the orders.\n3. Write the tests.\n\nThe repository is there.")
        await w.read()
        #expect(w.summary == ["Label printing tool: doing "])
        w.turn("a", "go on", "v0.1.0 is out, it prints the labels.")
        await w.read()
        #expect(w.summary == ["Label printing tool: done "])
    }

    /// The model ticks half of a plan that shipped whole, and parks it on his next request; a release of one phase ends only it.
    @Test func aReleaseTicksWhatItCarriesWhateverTheModelTicked() async throws {
        let w = await TaskWorld()
        w.model.rules = [
            ("Approved", { l, _ in [TaskChange(task: "new", evidence: l, title: "Customer area", state: .doing, steps: ["Login", "Orders", "Tracking", "Returns"].map { .init(title: $0) })] }),
            ("Customer area is out", { l, _ in [TaskChange(task: "=Customer area", evidence: l, steps: [.init(n: 1, done: true), .init(n: 3, done: true)])] }),
            ("fix the search", { l, _ in [TaskChange(task: "new", evidence: l, quote: "fix the search", title: "Search", state: .doing)] }),
            ("Yes, both phases", { l, _ in [TaskChange(task: "new", evidence: l, title: "Refunds", state: .doing, steps: [.init(title: "Order lines"), .init(title: "Shipping costs")])] }),
            ("out with phase 1", { l, _ in [TaskChange(task: "=Refunds", evidence: l, state: .done)] }),
        ]
        await w.read()
        w.turn("a", "What do you propose for the customer area?", "In this order:\n1. Login with a code.\n2. List of orders.\n3. Tracking.\n4. Returns.\nShall I?")
        w.turn("a", "Approved", "A worker has it.")
        await w.read()
        w.turn("a", mail: TaskWorld.mail(from: "worker", type: "status", "Customer area is out", body: "v3.0.0 is live with the login, the orders, tracking and returns."), "It is live.")
        w.turn("a", "Now fix the search", "On it.")
        await w.read()
        #expect(w.summary == ["Customer area: done xxxx", "Search: doing "])
        #expect(w.task("Customer area")?["steps"]?.array?.allSatisfy { $0["proof"]?.string == "v3.0.0" } == true)
        w.turn("b", "How would you do the refunds?", "Phase 1: order lines. Phase 2: shipping costs. Shall I start?")
        w.turn("b", "Yes, both phases", "v3.1.0 is out with phase 1.\nPhase 2: shipping costs.")
        await w.read()
        #expect(w.summary.contains("Refunds: doing x-"), "the model called it done: \(w.summary)")
    }

    /// Merged, and only he can release it: the model calls both features done, and the ask stays, once, until he does it.
    @Test func whatOnlyHeCanDoOutlivesTheMerge() async throws {
        let w = await TaskWorld()
        w.model.rules = [
            ("Add gift wrapping", { l, _ in [TaskChange(task: "new", evidence: l, title: "Gift wrapping", state: .doing)] }),
            ("Gift wrapping is merged", { l, _ in [TaskChange(task: "=Gift wrapping", evidence: l, state: .done, status: "Ready for the production release.", links: [.init(ref: "#81")])] }),
            ("add the delivery date", { l, _ in [TaskChange(task: "new", evidence: l, title: "Delivery date", state: .doing)] }),
            ("The delivery date is merged", { l, _ in ["=Gift wrapping", "=Delivery date"].map { TaskChange(task: $0, evidence: l, state: .done, expects: "Authorize the release of v2.4.0.", links: [.init(ref: "#82")]) } }),
            ("I released it", { l, _ in [TaskChange(task: "=Delivery date", evidence: l, state: .done)] }),
        ]
        await w.read()
        w.turn("a", "Add gift wrapping", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/81\n"), ("gh pr merge 81 --squash", "Merged")],
               "Gift wrapping is merged (#81). It goes to production once released, and only you can press that button.")
        await w.read()
        #expect(w.summary == ["Gift wrapping: you "])
        #expect(w.task("Gift wrapping")?["expects"]?.string == "It goes to production once released, and only you can press that button")
        w.turn("a", "add the delivery date", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/82\n"), ("gh pr merge 82 --squash", "Merged")],
               "The delivery date is merged (#82). v2.4.0 carries both and needs your authorization.")
        await w.read()
        #expect(w.summary == ["Delivery date: you ", "Gift wrapping: done "])
        w.turn("a", "I released it", "Good.")
        await w.read()
        #expect(w.summary == ["Delivery date: done ", "Gift wrapping: done "])
    }

    /// The model opens a second task for one step of the plan: it stays one task, waiting once.
    @Test func aStepOfAnOpenTaskIsNotASecondTask() async throws {
        let w = await TaskWorld()
        w.model.rules = [
            ("Build the sales page", { l, _ in [TaskChange(task: "new", evidence: l, title: "Sales page", state: .doing,
                                                           steps: [.init(title: "The page"), .init(title: "Run the database migrations"), .init(title: "Publish")])] }),
            ("Shall I publish?", { l, _ in [TaskChange(task: "=Sales page", evidence: l, state: .you, expects: "Say whether to publish.", steps: [.init(n: 1, done: true)])] }),
            ("get the migrations ready", { l, _ in [TaskChange(task: "new", evidence: l, title: "Run the migrations", state: .you, expects: "Say whether to run them and publish.")] }),
        ]
        await w.read()
        w.turn("a", "Build the sales page: first the page, then run the database migrations, then publish", "The page is ready. Shall I publish?")
        await w.read()
        w.turn("a", "get the migrations ready", "They are. I only need your word.")
        await w.read()
        #expect(w.summary == ["Sales page: you x--"])
        #expect(w.task("Sales page")?["expects"]?.string == "Say whether to run them and publish.")
    }

    /// Other agents' mail asks for things, and the model takes each for a request: only what the person typed opens a task.
    @Test func onlyHisOwnWordsCreateATask() async throws {
        let w = await TaskWorld()
        let asks: ScriptedTasks.Rule = ("Answer the questions", { l, _ in [TaskChange(task: "new", evidence: l, title: "Answer the proposal questions", state: .doing)] })
        w.model.rules = [
            asks,
            ("Add the export button", { l, _ in [TaskChange(task: "new", evidence: l, title: "Export button", state: .doing)] }),
            ("Which format", { l, _ in [TaskChange(task: "=Export button", evidence: l, state: .you, expects: "Say which format the button exports.")] }),
            ("yes, do the proposal", { l, _ in [TaskChange(task: "new", evidence: l, title: "Proposal answers", state: .doing)] }),
        ]
        await w.read()
        // A chat with no task: not even a call.
        w.turn("c", mail: TaskWorld.mail(from: "b", type: "question", id: "msg_q0", "Answer the questions"), "Answering.")
        await w.read()
        #expect(w.list.isEmpty && w.model.inputs.isEmpty)
        w.turn("a", "Add the export button, with a worker", steps: [("orca orchestration worker-start --spec x --task-title Button", #"{"dispatchId":"ctx_aa1","runId":"run_1"}"#)], "A worker has it.")
        await w.read()
        // Beside a listed task, with an answer sent back: nothing is added, and the sender does not join that task.
        w.turn("a", mail: TaskWorld.mail(from: "b", type: "question", id: "msg_q1", "Answer the questions"), steps: [("orca orchestration reply --id msg_q1 --body x", "Sent msg_r1")], "Answered.")
        await w.read()
        #expect(w.summary == ["Export button: doing "])
        #expect(w.task("Export button")?["chats"]?.array?.count == 2)
        // Mail about the listed task still moves it.
        w.turn("a", mail: TaskWorld.mail(from: "worker", type: "question", id: "msg_q2", "Which format?"), "Asking you.")
        await w.read()
        #expect(w.summary == ["Export button: you "])
        w.turn("a", "yes, do the proposal", "On it.")
        w.turn("a", mail: TaskWorld.mail(from: "worker", type: "worker_done", id: "msg_d", "Button done", body: #"{"dispatchId":"ctx_aa1"}"#), "The worker finished.")
        await w.read()
        #expect(w.summary.count == 2 && w.task("Proposal answers")?["history"]?.array?.last?["by"]?.string == "person")
        #expect(w.task("Export button")?["chats"]?.array?.last?["waiting"] == nil)
        // Only finished tasks in the chat: mail about none of them is not read.
        for t in ["Export button", "Proposal answers"] { await w.send("tasks.setState", ["task": w.id(t), "state": "done"]) }
        let calls = w.model.inputs.count
        w.turn("a", mail: TaskWorld.mail(from: "b", type: "status", id: "msg_n", "News"), "Noted.")
        await w.read()
        #expect(w.model.inputs.count == calls && w.list.count == 2)
    }

    /// The model names only the agent's report of a finished request: the request still opens it.
    @Test func aRequestFinishedInItsTurnIsKept() async throws {
        let w = await TaskWorld()
        w.model.rules = [("The link is fixed", { l, _ in [TaskChange(task: "new", evidence: l, quote: "The link is fixed", title: "Footer link", state: .done)] })]
        await w.read()
        w.turn("a", "Fix the footer link", "The link is fixed.")
        await w.read()
        #expect(w.state("Footer link") == "done")
        #expect(w.task("Footer link")?["history"]?.array?.map { $0["text"]?.string } == ["The link is fixed", "Fix the footer link"])
    }

    @Test func aMergedPullRequestAndAReleaseFinishWithNoMessage() async throws {
        let w = await TaskWorld()
        w.model.rules = [
            ("Add the export button", { l, _ in [TaskChange(task: "new", evidence: l, title: "Export button", state: .doing)] }),
            // An agent that says "done" while its pull request is open does not finish it.
            ("All done, see #12", { l, _ in [TaskChange(task: "=Export button", evidence: l, state: .done, links: [.init(ref: "#12")])] }),
            ("in two phases, lines", { l, _ in [TaskChange(task: "new", evidence: l, title: "Refunds", state: .done, steps: [.init(title: "Lines"), .init(title: "Shipping")])] }),
            ("goes out in v2.3.0", { l, _ in [TaskChange(task: "=Refunds", evidence: l, links: [.init(ref: "v2.3.0", step: 1), .init(ref: "#99")])] }),
        ]
        await w.read()
        w.turn("a", "Add the export button", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/12\n")], "All done, see #12.")
        w.turn("b", "Do the refunds in two phases, lines and shipping", "Phase 1 goes out in v2.3.0.")
        await w.read()
        #expect(w.state("Export button") == "doing" && w.task("Export button")?["links"]?.array?.first?["state"]?.string == "open")
        #expect(w.task("Refunds")?["links"]?.array?.count == 1, "#99 is nowhere in the turn: the model made it up")
        let calls = w.model.inputs.count
        w.now += 3_600_000
        w.engine.inputs.prs.store(owner: "acme", name: "shop", asked: [12], answer: [12: PrStatus(number: 12, state: .merged, mergedAt: w.now)], at: w.now)
        w.tasks.released("acme/shop", [GitHubRelease(tag: "shop-v2.3.0", url: "https://github.com/acme/shop/releases/tag/shop-v2.3.0", at: w.now)])
        await w.read()
        #expect(w.state("Export button") == "done" && w.model.inputs.count == calls)
        let e = try #require(w.task("Export button")?["history"]?.array?.first)
        #expect(e["by"]?.string == "fact" && e["text"]?.string == "PR #12" && e["state"]?.string == "done")
        #expect(w.task("Refunds")?["steps"]?.array?.first?["proof"]?.string == "v2.3.0" && w.summary.contains("Refunds: doing x-"), "one step of two")
    }

    /// A chat of another profile opens too (a notification): the phone gets its tasks, told apart from the profile's own.
    @Test func aTaskOutsideTheProfileComesMarked() async throws {
        let w = await TaskWorld()
        await w.read()
        await Self.asked(w)
        #expect(w.task("Export button")?["outside"] == .bool(false))
        w.engine.updatePrefs { $0.profiles = [BoardProfile(id: "p", name: "Other", members: ["elsewhere"]), BoardProfile(id: "q", name: "Shop", members: ["github.com/acme/shop"])] }
        await w.send("profiles.set", ["profile": "p"])
        #expect(w.task("Export button")?["outside"] == .bool(true))
        await w.send("profiles.set", ["profile": "q"])
        #expect(w.task("Export button")?["outside"] == .bool(false))
    }

    @Test func hisCorrectionsStick() async throws {
        let w = await TaskWorld()
        await w.read()
        await Self.asked(w)
        w.model.rules += [
            ("still working", { l, _ in [TaskChange(task: "=Orders export", evidence: l, state: .doing)] }),
            ("reopen it", { l, _ in [TaskChange(task: "=Orders export", evidence: l, quote: "reopen it", state: .doing)] }),
        ]
        // The turn ended before he marked it done, and is read after.
        w.turn("a", "And the format?", "I am still working on it.")
        w.now += 60_000
        await w.send("tasks.rename", ["task": w.id("Export button"), "title": "Orders export"])
        await w.send("tasks.setState", ["task": w.id("Orders export"), "state": "done"])
        await w.read()
        #expect(w.state("Orders export") == "done")
        w.turn("a", "The file is empty, reopen it", "Looking.")
        await w.read()
        #expect(w.state("Orders export") == "doing" && w.list.count == 1)
        #expect(w.task("Orders export")?["history"]?.array?.prefix(2).map { $0["by"]?.string } == ["person", "app"], "the later evidence is in the history")
        // Kept for the next start.
        let again = Tasks(engine: w.engine, inbox: w.inbox, dir: w.dir)
        #expect(again.on && again.tasks.values.map(\.title) == ["Orders export"] && again.chats["a"] == w.tasks.chats["a"])
        let file = "\(w.dir)/\(w.id("Orders export")).json"
        #expect((try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int) == 0o600)
    }

    /// He picks an option on the agent's question card instead of typing: the card is read while it waits, and again with
    /// his pick, which counts as his word.
    @Test func anOptionPickedOnACardIsHisWord() async throws {
        let w = await TaskWorld()
        await w.read()
        await Self.asked(w)
        w.model.rules += [
            ("Asks: Which format?", { l, i in i.tasks.first?.state == .doing ? [TaskChange(task: "=Export button", evidence: l, state: .you, expects: "Pick the format.")] : [] }),
            ("CSV, for Excel", { l, i in i.lines.first { $0.id == l }?.who == .person ? [TaskChange(task: "=Export button", evidence: l, state: .doing)] : [] }),
        ]
        func card(_ resolution: [String: Any]) -> [String: Any] {
            ["kind": "question", "question": "Which format?", "resolution": resolution, "questions": [["id": "q", "question": "Which format?", "multiSelect": false,
                "options": [["id": "q:csv", "label": "CSV, for Excel"], ["id": "q:json", "label": "JSON"]]]]]
        }
        w.step("a", nil, DemoChat.text("user", "go on"))
        w.step("a", "t2", card(["state": "pending"]))
        w.board["a"]?.at = w.now
        await w.read()
        #expect(w.state("Export button") == "you" && w.task("Export button")?["expects"]?.string == "Pick the format.")
        w.host.journals["a"]?[3]["body"] = card(["state": "resolved", "answers": [["questionId": "q", "optionIds": ["q:csv"]]]])
        w.step("a", "t2", DemoChat.text("assistant", "CSV it is."))
        w.board["a"]?.at = w.now
        await w.read()
        #expect(w.state("Export button") == "doing" && w.task("Export button")?["expects"]?.string == "")
        #expect(w.task("Export button")?["history"]?.array?.first?["text"]?.string == "CSV, for Excel")
    }

    /// Sonnet 5.6 is the ledger's alone: picked, it reads the next turn, and its calls have a price.
    @Test func sonnet56ReadsTheLedgerAndHasAPrice() async throws {
        let w = await TaskWorld()
        await w.send("tasks.setModel", ["model": "claude-sonnet-5-6"])
        #expect(w.settings["model"]?.string == "claude-sonnet-5-6")
        w.model.usage = InboxUsage(provider: "anthropic", model: "claude-sonnet-5-6", input: 10_000, output: 1000)
        await Self.asked(w)
        #expect(w.settings["usd"]?.double == 0.03 && w.settings["unknown"]?.int == 0)
        #expect(Tasks(engine: w.engine, inbox: w.inbox, dir: w.dir).model == "claude-sonnet-5-6", "kept for the next start")
        let body = ClaudeTaskReader.body(try #require(w.model.inputs.last), model: "claude-sonnet-5-6")
        #expect((body["output_config"] as? [String: Any])?["effort"] as? String == "low")
        w.inbox.setModel(part: "brief", model: "claude-sonnet-5-6")
        #expect(w.inbox.models.brief == "claude-haiku-5-5", "the Inbox keeps its own")
    }

    /// A chat with two tasks: that it works, waits or ends a turn says nothing about them. Only what a turn changed moves.
    @Test func aTaskChangesOnlyWithWhatTheEngineReadAboutIt() async throws {
        let w = await TaskWorld()
        w.model.rules = [
            ("Add the export button", { l, _ in [TaskChange(task: "new", evidence: l, title: "Export button", state: .doing)] }),
            ("and the footer link", { l, _ in [TaskChange(task: "new", evidence: l, title: "Footer link", state: .doing)] }),
            ("The CSV half is in", { l, _ in [TaskChange(task: "=Export button", evidence: l, status: "Half of it.")] }),
        ]
        await w.read()
        w.turn("a", "Add the export button", "On it.")
        w.turn("a", "and the footer link", "Next.")
        await w.read()
        func shows(_ title: String) -> [String] { ["state", "stopped", "changedAt"].map { "\(w.task(title)?[$0].map { "\($0)" } ?? "none")" } }
        let export = shows("Export button"), footer = shows("Footer link")
        w.now += 60_000
        w.working = ["a"]
        await w.read()
        #expect(shows("Export button") == export && shows("Footer link") == footer, "it works")
        w.working = []
        w.waiting = ["a"]
        w.board["a"]?.at += 1
        await w.read()
        #expect(shows("Export button") == export && shows("Footer link") == footer, "it waits on a question nobody read a task into")
        w.waiting = []
        w.turn("a", "go on", "The CSV half is in.")
        await w.read()
        #expect(shows("Export button")[2] != export[2] && shows("Footer link") == footer)
    }

    /// Who has the ball: what the messages call in progress shows so by hand, with an answer owed or with checks running.
    @Test func inProgressByHandAnOwedAnswerOrRunningChecks() async throws {
        let w = await TaskWorld()
        w.model.rules = [
            ("Half of it", { l, _ in [TaskChange(task: "=Export button", evidence: l, status: "Half of it.")] }),
            ("hand the tests over", { l, i in [TaskChange(task: "=Export button", evidence: l, handoffs: i.lines.filter { $0.handoff != nil }.map(\.id))] }),
            ("Opened #12", { l, _ in [TaskChange(task: "=Export button", evidence: l, links: [.init(ref: "#12")])] }),
        ]
        let kept = w.model.rules
        await w.read()
        await Self.asked(w)
        w.model.rules += kept
        func shows() -> String { "\(w.task("Export button")?["state"]?.string ?? "none")\(w.task("Export button")?["stopped"] == .bool(true) ? ", stopped" : "")" }
        func changed() -> Int { w.task("Export button")?["changedAt"]?.int ?? 0 }
        /// The engine reads the board again, with no new turn.
        func again() async { w.board["a"]?.at += 1; await w.read() }
        #expect(shows() == "you, stopped", "the turn ended with work left and no question")
        // By hand it stays in progress through a turn that changes nothing of it, until one does.
        w.now += 60_000
        await w.send("tasks.setState", ["task": w.id("Export button"), "state": "doing"])
        w.turn("a", "what is for lunch?", "No idea.")
        await w.read()
        #expect(shows() == "doing")
        w.turn("a", "and now?", "Half of it.")
        await w.read()
        #expect(shows() == "you, stopped")
        // A worker owes its report; a day later nobody expects it to come by itself, and that is a change.
        w.turn("a", "hand the tests over", steps: [(#"orca orchestration send --to orca_session_id:b --type question --subject "Tests" --body "Write them""#, #"{"ok":true,"result":{"message":{"id":"msg_7"}}}"#)], "Asked the other chat.")
        await w.read()
        let asked = try #require(w.task("Export button")?["chats"]?.array?.last?["waiting"]?.int)
        #expect(shows() == "doing")
        w.now += Tasks.owedMs
        await again()
        #expect(shows() == "you, stopped" && changed() == asked + Int(Tasks.owedMs))
        // Its pull request's checks start and end: each is a change.
        w.turn("a", "open it", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/12\n")], "Opened #12.")
        await w.read()
        for (ci, shown) in [(CiRollup.pending, "doing"), (.passing, "you, stopped")] {
            w.now += 60_000
            w.engine.inputs.prs.store(owner: "acme", name: "shop", asked: [12], answer: [12: PrStatus(number: 12, state: .open, ci: ci)], at: w.now)
            await again()
            #expect(shows() == shown && changed() == Int(w.now))
        }
        #expect(w.tasks.tasks.values.first?.state == .doing, "the ledger keeps what the messages said")
    }

    /// Going through the old ones: each answer does what it says, and the last one can be taken back.
    @Test func anOldTaskGetsOneAnswer() async throws {
        let w = await TaskWorld()
        await w.read()
        await Self.asked(w)
        let id = w.id("Export button"), was = w.list[id]
        for (answer, state) in [("keep", "you"), ("park", "parked"), ("done", "done"), ("discard", nil)] as [(String, String?)] {
            w.now += 60_000
            #expect(await w.send("tasks.sort", ["task": id, "answer": answer])?["ok"] == .bool(true))
            #expect(w.list[id]?["state"]?.string == state)
            if state != nil { #expect(w.list[id]?["changedAt"]?.int == Int(w.now)) }
            #expect(await w.send("tasks.unsort", ["task": id])?["ok"] == .bool(true))
            #expect(w.list[id] == was)
        }
        // Something happened since: it is not taken back.
        await w.send("tasks.sort", ["task": id, "answer": "park"])
        w.now += 60_000
        await w.send("tasks.rename", ["task": id, "title": "Orders export"])
        #expect(await w.send("tasks.unsort", ["task": id])?["ok"] == .bool(false))
        #expect(w.state("Orders export") == "parked")
    }

    /// The projects' order follows him: his message counts from when he wrote it, an agent's turn that mail opened does not.
    @Test func whenHeLastActedIsHisOwn() async throws {
        let w = await TaskWorld()
        await w.read()
        await Self.asked(w)
        func acted() -> Int? { w.task("Export button")?["actedAt"]?.int }
        let asked = acted()
        #expect(asked == w.task("Export button")?["askedAt"]?.int)
        w.model.rules = [("half", { l, _ in [TaskChange(task: "=Export button", evidence: l, status: "Half in.")] })]
        w.turn("a", mail: TaskWorld.mail(from: "b", type: "status", "News"), "It is half in.")
        await w.read()
        #expect(acted() == asked)
        w.turn("a", "And now?", "Still half in.")
        let wrote = w.now - 60_000
        await w.read()
        #expect(acted() == Int(wrote))
    }

    @Test func aDiscardedTaskStaysAway() async throws {
        let w = await TaskWorld()
        await w.read()
        await Self.asked(w)
        #expect(await w.send("tasks.discard", ["task": w.id("Export button")])?["ok"] == .bool(true))
        #expect(w.list.isEmpty)
        w.model.rules.append(("the button", { l, _ in [TaskChange(task: "new", evidence: l, title: "Export button on orders", state: .doing)] }))
        w.turn("a", "How is the button?", "Fine.")
        await w.read()
        #expect(w.list.isEmpty && w.model.inputs.last?.discarded == ["Export button"])
    }

    @Test func twoTasksJoinOnlyByHand() async throws {
        let w = await TaskWorld()
        await w.read()
        await Self.asked(w)
        w.turn("b", "Add the export button here as well", "Ok.")
        await w.read()
        #expect(w.list.count == 2 && w.list.values.contains { $0["suggest"]?.string != nil }, "suggested, not joined")
        let ids = w.list.values.sorted { $0["askedAt"]!.int! < $1["askedAt"]!.int! }.map { $0["id"]!.string! }
        await w.send("tasks.merge", ["task": ids[0], "other": ids[1]])
        #expect(w.list.count == 1 && Set(w.list[ids[0]]?["chats"]?.array?.compactMap { $0["id"]?.string } ?? []) == ["a", "b"])
        w.model.rules = [("format", { l, i in i.tasks.isEmpty ? [] : [TaskChange(task: i.tasks[0].id, evidence: l, state: .you, expects: "Pick a format.")] })]
        w.turn("b", "go on", "Which format, CSV or JSON?")
        await w.read()
        #expect(w.list[ids[0]]?["expects"]?.string == "Pick a format.", "either chat moves it")
    }

    @Test func offReadsNothingAndTheMonthlyLimitCoversBoth() async throws {
        let w = await TaskWorld(on: false)
        w.turn("a", "Add the export button", "Ok.")
        await w.read()
        w.turn("a", "And the import one", "Ok.")
        await w.read()
        #expect(w.model.inputs.isEmpty && w.tasks.chats.isEmpty && w.settings["on"] == .bool(false))
        #expect(await w.send("tasks.startHistory", ["chats": ["a"]])?["ok"] == .bool(false))
        await w.send("tasks.setOn", ["on": true])
        await w.read()
        await Self.asked(w)
        #expect(w.model.inputs.count == 1 && w.list.count == 1)
        let costs = w.inbox.costs.summary(period: "month", now: w.now)
        #expect(costs.period.byFeature.map(\.name) == ["tasks"] && costs.period.byFeature[0].calls == 1)
        // The Inbox's limit, reached: no call until he turns it back on past it.
        w.inbox.setLimit(0.001)
        w.turn("a", "And the format?", "CSV.")
        await w.read()
        #expect(w.model.inputs.count == 1 && w.settings["on"] == .bool(false) && w.settings["offByLimit"] == .bool(true) && !w.inbox.aiSetting)
        await w.send("tasks.setOn", ["on": true])
        await w.read()
        #expect(w.model.inputs.count == 2 && w.settings["on"] == .bool(true))
        // Off again: the list leaves the apps and stays on disk.
        await w.send("tasks.setOn", ["on": false])
        #expect(w.list.isEmpty && w.tasks.tasks.count == 1)
    }

    @Test func theDryRunPrintsTheListAndSavesNothing() async throws {
        let w = await TaskWorld(on: false)
        w.model.rules = Self.plan
        Self.planned(w)
        await w.read()
        let md = try #require(await Tasks.dryRun(w.engine, chat: "orca_session_id:a", reader: w.model, model: nil))
        #expect(md.contains("## Parked (2)") && md.contains("- [x] 1. Header") && md.contains("- [ ] 3. Menu") && md.contains("US$0.0015"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: w.dir).isEmpty && w.tasks.tasks.isEmpty)
    }

    /// The first ledger from a file: his corrections stay, the same file again changes nothing, and each chat is followed from
    /// the moment it was read to, through its title or once it appears on the board.
    @Test func anImportedListIsTakenOnceAndFollowedFromWhereItWasRead() async throws {
        let w = await TaskWorld(on: false)
        w.board["old"] = ("Untouched chat", w.now)
        w.turn("a", "do the header, then the footer, then the menu", "The header is done. Next the footer.")
        w.board["a"]?.title = "Página inicial"
        let read = w.now
        w.turn("a", "First look at the login bug", "Looking: the token expires too early. Shall I fix it?")
        await w.read()
        let iso = { (ms: Int64) in ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(ms) / 1000)) }
        func file(_ status: String, _ extra: [String: Any] = [:]) -> Data {
            let plan: [String: Any] = ["key": "home", "title": "Header, footer and menu", "state": "doing", "status": status, "asked": iso(NOW), "touched": iso(read),
                "steps": [["title": "Header", "done": true, "proof": "PR #3"], ["title": "Footer"], ["title": "Menu"]], "chats": [["chat": "c1", "role": "asked"]],
                "links": [["kind": "pr", "repo": "acme/shop", "ref": "#3", "state": "merged", "step": 1]],
                "history": [["at": iso(NOW), "by": "person", "text": "primeiro o cabeçalho", "chat": "c1", "state": "doing"]]]
            let lost: [String: Any] = ["key": "text", "title": "Textos do rodapé", "state": "you", "expects": "Escolher um.", "asked": iso(NOW), "touched": iso(NOW), "chats": [["chat": "c2", "role": "asked"]]]
            let c1: [String: Any] = ["id": "c1", "computer": "local", "project": "shop", "title": "página inicial", "transcript": "t1", "readThrough": iso(read)]
            let c2: [String: Any] = ["id": "c2", "computer": "Laptop", "project": "shop", "title": "Rodapé", "transcript": "t2", "readThrough": iso(read)]
            return try! JSONSerialization.data(withJSONObject: ["version": 1, "chats": [c1, c2], "tasks": [plan.merging(extra) { $1 }, lost]])
        }
        var n = 0
        func bring(_ d: Data) async -> String {
            n += 1
            InboxStore(dir: "\(w.dir)/import").write(d, to: "\(w.dir)/import/\(n).json")
            await w.read()
            return (try? String(contentsOfFile: "\(w.dir)/import/\(n).txt", encoding: .utf8)) ?? ""
        }
        #expect(throws: IntentError.bad("tasks[0].state: unknown value")) { try TaskImport(file("x", ["state": "soon"])) }
        let first = await bring(file("O rodapé é o próximo."))
        #expect(first.contains("2 tasks added") && first.contains("1 of 2 chats") && first.contains("not found: c2") && w.model.inputs.isEmpty)
        #expect(await bring(file("O rodapé é o próximo.")).contains("0 tasks added, 0 updated, 2 kept"))
        #expect(await bring(file("Falta o rodapé.")).contains("0 tasks added, 1 updated, 1 kept"))

        // Turned on: the turn after the moment it was read to is read once, nothing before it, and no chat without a moment.
        w.model.rules = Self.plan
        await w.send("tasks.setOn", ["on": true])
        await w.read()
        #expect(w.model.inputs.count == 1 && w.model.inputs[0].lines.first?.text == "First look at the login bug" && w.model.inputs[0].tasks.map(\.title) == ["Header, footer and menu"])
        #expect(w.summary == ["Header, footer and menu: parked x--", "Login bug: doing ", "Textos do rodapé: you "])
        let plan = try #require(w.task("Header, footer and menu"))
        #expect(plan["history"]?.array?.contains { $0["by"]?.string == "import" } == true && plan["chats"]?.array?.first?["cardId"]?.string == TaskWorld.card + "a")
        #expect(w.task("Textos do rodapé")?["chats"]?.array?.first?["title"]?.string == "Rodapé")
        #expect(await w.send("tasks.planHistory", ["days": 7])?["result"]?["pieces"]?.int == 0)

        // Corrected, discarded or moved on since: a new version of the file leaves them.
        await w.send("tasks.discard", ["task": w.id("Textos do rodapé")])
        #expect(await bring(file("Outra versão.")).contains("0 tasks added, 0 updated, 2 kept"))
        #expect(w.list.count == 2 && w.task("Header, footer and menu")?["status"]?.string == "Falta o rodapé.")

        // The missing chat appears: it is followed from the same moment.
        w.turn("late", "back again, look at the login bug", "On it.")
        w.board["late"]?.title = "Rodapé"
        await w.read()
        #expect(w.tasks.imports.isEmpty && w.tasks.chats["late"]?.imported == read && w.model.inputs.count == 2)
    }
}
