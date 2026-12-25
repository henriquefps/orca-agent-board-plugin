import Foundation
import OrcaLink
import Testing
@testable import EngineKit

/// Jev, scripted: the probability of each task by its title (0.1 when not named), or a failure.
final class FakePromptJudge: PromptJudge, @unchecked Sendable {
    private let lock = NSLock()
    private var _inputs: [PromptInput] = []
    var about: [String: Double] = [:]
    var failure: String?
    var inputs: [PromptInput] { lock.withLock { _inputs } }

    func judge(_ i: PromptInput) async throws -> PromptAnswer {
        lock.withLock { _inputs.append(i) }
        if let failure { throw InboxAIError(description: failure) }
        return PromptAnswer(about: i.tasks.map { about[$0.title] ?? 0.1 },
                            usage: InboxUsage(provider: "typesafe", model: JevPromptJudge.model, input: 1000, output: 10)) // $0.000042
    }
}

/// Which task a prompt is about, through what the phone receives (docs/tasks.md, "When a prompt is sent").
@MainActor
@Suite struct TasksPromptTests {
    let jev = FakePromptJudge()

    /// A chat with two open tasks: the export button, stopped, and the footer link, which waits on an answer.
    func world() async -> TaskWorld {
        let w = await TaskWorld()
        w.model.rules = [
            ("Add the export button", { l, _ in [TaskChange(task: "new", evidence: l, title: "Export button", state: .doing, status: "The button is in.")] }),
            ("and the footer link", { l, _ in [TaskChange(task: "new", evidence: l, title: "Footer link", state: .doing)] }),
            ("Which page should it open?", { l, _ in [TaskChange(task: "=Footer link", evidence: l, state: .you, expects: "Say which page it opens.")] }),
            ("The CSV half is in", { l, _ in [TaskChange(task: "=Export button", evidence: l, status: "Half of it.")] }),
        ]
        await w.read()
        w.turn("a", "Add the export button", "On it.")
        w.turn("a", "and the footer link", "Which page should it open?")
        await w.read()
        w.tasks.judge = jev
        return w
    }

    func send(_ w: TaskWorld, _ text: String, _ body: [String: Any]? = nil) async {
        w.step("a", nil, body ?? DemoChat.text("user", text))
        w.prompts["a"] = text
        w.working = ["a"]
        await w.read()
    }

    func end(_ w: TaskWorld, _ agent: String) async {
        w.step("a", "t-end", DemoChat.text("assistant", agent))
        w.working = []
        w.board["a"]?.at = w.now
        await w.read()
    }

    func shows(_ w: TaskWorld, _ title: String) -> String { "\(w.task(title)?["state"]?.string ?? "none")\(w.task(title)?["stopped"] == .bool(true) ? ", stopped" : "")" }
    /// What the list says of each task, but whether its chats work.
    func rows(_ w: TaskWorld) -> [String: [WireValue?]] {
        Dictionary(uniqueKeysWithValues: w.list.values.map { t in
            (t["title"]?.string ?? "", ["state", "stopped", "expects", "status", "changedAt", "actedAt", "history"].map { t[$0] })
        })
    }
    func at(_ w: TaskWorld, _ title: String, _ field: String) -> Int { w.task(title)?[field]?.int ?? 0 }

    /// Caught: the task an agent works on says "your move" until the turn ends; the chat's other tasks light up or move with
    /// it; one stays In progress after the agent stopped.
    @Test func theTaskOfThePromptIsInProgressUntilTheTurnEnds() async throws {
        let w = await world()
        #expect(shows(w, "Footer link") == "you" && shows(w, "Export button") == "you, stopped")
        let export = rows(w)["Export button"]
        jev.about = ["Footer link": 0.7, "Export button": 0.69]
        await send(w, "the help page")
        #expect(shows(w, "Footer link") == "doing" && w.task("Footer link")?["expects"]?.string == "")
        #expect(at(w, "Footer link", "changedAt") == Int(w.now) && at(w, "Footer link", "actedAt") == Int(w.now))
        #expect(rows(w)["Export button"] == export, "just under the line, nothing changes")
        #expect(w.tasks.tasks[w.id("Footer link")]?.state == .you, "the ledger waits for the turn's reading")
        // What was sent: the words, what they answer, and of each open task its title with what it expects or its status.
        #expect(jev.inputs == [PromptInput(prompt: "the help page", before: "Which page should it open?", tasks: [
            .init(title: "Export button", expects: "", status: "The button is in."), .init(title: "Footer link", expects: "Say which page it opens.", status: "")])])
        #expect(w.inbox.costs.records.filter { $0.provider == "typesafe" }.map(\.feature) == ["tasks"] && w.inbox.costs.records.allSatisfy { $0.usd != nil })
        // The board says again that it works: one call for one prompt.
        await w.read()
        #expect(jev.inputs.count == 1)
        await end(w, "Done looking.")
        #expect(shows(w, "Footer link") == "you" && w.model.inputs.last?.lines.first?.text == "the help page")
    }

    /// Caught: a command the agent left running holds its finished turns unread and their tasks In progress until it ends.
    @Test func aTurnThatEndedIsReadWhileItsBackgroundCommandRuns() async throws {
        let w = await world()
        jev.about = ["Export button": 0.9]
        await send(w, "go on with the button")
        w.background = ["a"]
        await end(w, "The CSV half is in.")
        #expect(shows(w, "Export button") == "you, stopped" && w.task("Export button")?["status"]?.string == "Half of it.")
        // The command ends later: the same lines are not read again.
        let read = w.model.inputs.count
        w.background = []
        w.now += 60_000
        w.board["a"]?.at = w.now
        await w.read()
        #expect(w.model.inputs.count == read)
    }

    /// Caught: with a command left running, the next turn is taken for a finished one: read halfway, its task out of In progress.
    @Test func aRunningTurnIsNotReadEarlyBesideABackgroundCommand() async throws {
        let w = await world()
        w.background = ["a"]
        await w.read()
        let read = w.model.inputs.count
        jev.about = ["Export button": 0.9]
        await send(w, "go on with the button")
        w.step("a", "t-end", DemoChat.text("assistant", "The CSV half is in."))
        w.board["a"]?.at = w.now
        await w.read()
        #expect(shows(w, "Export button") == "doing" && w.model.inputs.count == read)
        await end(w, "Done.")
        #expect(shows(w, "Export button") == "you, stopped" && w.model.inputs.count == read + 1)
    }

    /// What the phone's Resume puts in the chat (lib.js `taskRecord`), cut short.
    func record(_ w: TaskWorld, _ title: String) -> String {
        "[Tasks · tr-\(w.id(title))]\n\nLet's go back to this task.\n\nTask: \(title)\n\nWhat I asked:\n- Me: “Add the export button”\n\nLast events:\n- Agent: “Which page should it open?”\n\n[tr-\(w.id(title))]"
    }

    /// Caught: a task he resumes stays "your move" while the agent works on it, or its answer moves another task or opens one;
    /// a model is paid to guess a task that the message names; without that model's key nothing shows.
    @Test func aResumedTaskIsTheOnlyOneItsTurnIsAbout() async throws {
        let w = await world(), footer = rows(w)["Footer link"]
        w.tasks.judge = nil
        jev.about = ["Footer link": 1]
        await send(w, record(w, "Export button"))
        #expect(shows(w, "Export button") == "doing" && at(w, "Export button", "actedAt") == Int(w.now) && rows(w)["Footer link"] == footer)
        w.model.rules.append(("Only the CSV", { l, i in [TaskChange(task: "=Export button", evidence: l, state: .you, expects: "Pick the columns."),
                                                          TaskChange(task: "=Footer link", evidence: l, state: .done), TaskChange(task: "new", evidence: i.lines[0].id, title: "CSV columns", state: .doing)] }))
        w.tasks.judge = jev
        await end(w, "The list is right. Only the CSV is left: which columns?")
        #expect(jev.inputs.isEmpty && w.task("Export button")?["expects"]?.string == "Pick the columns." && rows(w)["Footer link"] == footer && w.list.count == 2)
        // The model gets the task, not its old quotes as if he had just said them.
        #expect(w.model.inputs.last?.tasks.map(\.title) == ["Export button"] && w.model.inputs.last?.lines.first?.text == "Let's go back to the task “Export button”.")
        // With a request of its own around it, that one is still read.
        w.model.rules.append(("the help page", { l, _ in [TaskChange(task: "=Footer link", evidence: l, state: .doing, status: "Opens the help page.")] }))
        await send(w, "the link opens the help page\n\n" + record(w, "Export button"))
        #expect(jev.inputs.map(\.prompt) == ["the link opens the help page"] && jev.inputs[0].tasks.map(\.title) == ["Footer link"])
        #expect(shows(w, "Export button") == "doing" && shows(w, "Footer link") == "doing")
        await end(w, "Both done.")
        #expect(w.task("Footer link")?["status"]?.string == "Opens the help page.")
    }

    /// Caught: a new chat that goes on with a task makes a second one, and the first never hears of it.
    @Test func aNewChatWithTheRecordWorksOnThatTask() async throws {
        let w = await world()
        w.model.rules.append(("The CSV is in", { l, _ in [TaskChange(task: "=Export button", evidence: l, state: .done, status: "The CSV is in.")] }))
        w.now += 60_000
        w.board["n"] = ("New chat", w.now)
        w.prompts["n"] = record(w, "Export button")
        w.step("n", nil, DemoChat.text("user", record(w, "Export button")))
        w.working = ["n"]
        await w.read()
        #expect(shows(w, "Export button") == "doing" && w.task("Export button")?["chats"]?.array?.last?["id"]?.string == "n" && jev.inputs.isEmpty)
        w.step("n", "n-end", DemoChat.text("assistant", "The CSV is in."))
        w.working = []
        w.board["n"]?.at = w.now
        await w.read()
        #expect(shows(w, "Export button") == "done" && w.list.count == 2)
    }

    /// What Orca's board keeps of a message: one line, 200 characters.
    func board(_ s: String) -> String { String(s.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(200)) }

    /// Caught: of two tasks he asks about at once only the first shows In progress, or their turn moves a third or opens one; the chat
    /// stays out of a task it was asked about.
    @Test func twoRecordsInOneMessageTieTheTurnToBothTasksAndNoOther() async throws {
        let w = await world()
        w.model.rules.append(("Add the search box", { l, _ in [TaskChange(task: "new", evidence: l, title: "Search box", state: .doing)] }))
        w.turn("b", "Add the search box", "It is in.")
        await w.read()
        let footer = rows(w)["Footer link"]
        w.tasks.judge = nil
        let text = record(w, "Export button") + "\n\n" + record(w, "Search box")
        w.step("a", nil, DemoChat.text("user", text))
        w.prompts["a"] = board(text); w.working = ["a"]
        await w.read()
        #expect(shows(w, "Export button") == "doing" && shows(w, "Search box") == "doing" && rows(w)["Footer link"] == footer)
        #expect(w.task("Search box")?["chats"]?.array?.map { $0["id"]?.string } == ["b", "a"])
        w.model.rules.append(("Both are finished", { l, i in [TaskChange(task: "=Export button", evidence: l, state: .done), TaskChange(task: "=Search box", evidence: l, state: .done),
                                                             TaskChange(task: "=Footer link", evidence: l, state: .done), TaskChange(task: "new", evidence: i.lines[0].id, title: "Another", state: .doing)] }))
        await end(w, "Both are finished.")
        #expect(shows(w, "Export button") == "done" && shows(w, "Search box") == "done" && rows(w)["Footer link"] == footer && w.list.count == 3)
        #expect(w.model.inputs.last?.tasks.map(\.title) == ["Export button", "Search box"])
        #expect(w.model.inputs.last?.lines.prefix(2).map(\.text) == ["Let's go back to the task “Export button”.", "Let's go back to the task “Search box”."])
    }

    /// Caught: his words before a record hide it from the board, so nothing shows In progress; or a card and a notification show the
    /// record's raw text.
    @Test func theBoardSaysHisWordsAndTheTask() async throws {
        let w = await world()
        w.tasks.judge = nil
        func prompt() -> String? { w.engine.inputs.snapshot.workspaces[0].agents.first { $0.orcaSessionId == "a" }?.prompt }
        for (words, shown) in [("is it finished?", "is it finished? · Export button"), ("", "Export button"), (String(repeating: "word ", count: 36) + "x", String(repeating: "word ", count: 36) + "x"),
                               (String(repeating: "long words ", count: 30), nil)] {
            let text = (words.isEmpty ? "" : words + "\n\n") + record(w, "Export button")
            w.step("a", nil, DemoChat.text("user", text))
            w.prompts["a"] = board(text); w.working = ["a"]
            await w.read()
            #expect(prompt() == shown ?? board(text) && shows(w, "Export button") == "doing", "\(words.prefix(20))")
            await end(w, "Yes.")
        }
    }

    /// Caught: another agent's mail counts as something the person did.
    @Test func mailMovesItsTaskButIsNotThePersonsAct() async throws {
        let w = await world()
        let acted = at(w, "Export button", "actedAt")
        jev.about = ["Export button": 0.95]
        await send(w, "News", TaskWorld.mail(from: "b", type: "status", "The format is CSV"))
        #expect(shows(w, "Export button") == "doing" && at(w, "Export button", "changedAt") == Int(w.now) && at(w, "Export button", "actedAt") == acted)
    }

    /// Caught: Jev being down marks tasks, is called again and again, or stops the list from being kept.
    @Test func aFailedCallChangesNothingAndTheTurnIsStillRead() async throws {
        let w = await world()
        let before = rows(w)
        jev.failure = "HTTP 503"
        await send(w, "go on")
        await w.read()
        #expect(jev.inputs.count == 1 && rows(w) == before)
        await end(w, "The CSV half is in.")
        #expect(w.task("Export button")?["status"]?.string == "Half of it.")
    }

    /// Caught: prompts leave the computer, and are paid for, with nothing to ask about, with Tasks off or past the limit.
    @Test func nothingIsAskedWithoutAnOpenTaskOrWhileOff() async throws {
        let w = await world()
        for t in ["Export button", "Footer link"] { await w.send("tasks.setState", ["task": w.id(t), "state": "done"]) }
        await send(w, "something new")
        #expect(jev.inputs.isEmpty)
        await end(w, "Ok.")
        await w.send("tasks.setState", ["task": w.id("Export button"), "state": "todo"])
        w.inbox.setLimit(0.0001)
        await send(w, "past the limit")
        await end(w, "Ok.")
        w.inbox.setLimit(nil)
        await w.send("tasks.setOn", ["on": false])
        await send(w, "while off")
        #expect(jev.inputs.isEmpty)
    }

    /// Caught: the task drops out of In progress while the agent still works on it, after an approval or when the person adds
    /// something; or the person's own correction is painted over.
    @Test func theMarkLastsTheWholeTurnUnlessThePersonCorrectsIt() async throws {
        let w = await world()
        jev.about = ["Export button": 0.9]
        await send(w, "go on with the button")
        // It asks to run something: a pause of the same turn.
        w.working = []; w.waiting = ["a"]
        await w.read()
        #expect(shows(w, "Export button") == "you, stopped")
        w.waiting = []; w.working = ["a"]
        await w.read()
        #expect(shows(w, "Export button") == "doing" && jev.inputs.count == 1)
        // Something about the other one, sent into the running turn.
        w.step("a", "t9", DemoChat.text("assistant", "Working on the button."))
        jev.about = ["Footer link": 0.9]
        await send(w, "and the link opens the help page")
        #expect(shows(w, "Export button") == "doing" && shows(w, "Footer link") == "doing" && jev.inputs.count == 2)
        w.now += 60_000
        await w.send("tasks.setState", ["task": w.id("Export button"), "state": "parked"])
        #expect(shows(w, "Export button") == "parked" && shows(w, "Footer link") == "doing")
    }

    /// Caught: the comparison of Jev with the readings is wrong, or the file it comes from keeps what the person wrote.
    @Test func theAnswersAreKeptWithoutTextAndComparedWithTheReadings() async throws {
        let w = await world()
        jev.about = ["Export button": 0.8, "Footer link": 0.75]
        await send(w, "go on with the button")
        await end(w, "The CSV half is in.")
        let d = try #require(FileManager.default.contents(atPath: "\(w.dir)/prompts.jsonl")), text = String(decoding: d, as: UTF8.self)
        for words in ["button", "CSV", "Footer", "page"] { #expect(!text.contains(words)) }
        let r = Tasks.promptRecords(d)
        #expect(r.count == 2 && r[0].p == [0.8, 0.75] && r[0].input == 1000 && r[1].read == [w.id("Export button")])
        #expect(Tasks.agreement(r, line: 0.7).contains("tied and changed 1 · tied, not changed 1 · changed, not tied 0 · neither 0"))
        #expect(Tasks.agreement(r, line: 0.78).contains("agreement 100%"))
    }
}
