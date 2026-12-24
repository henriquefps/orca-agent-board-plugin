import AgentBoardCore
import AgentBoardLink
import Foundation
import Testing
@testable import EngineKit

/// The person's comments on a task, from the intent the phone sends to the tasks and messages that come of it
/// (docs/tasks.md, "Comments").
@MainActor
@Suite struct TasksCommentTests {
    /// Two tasks asked in chat a: the export button, handed to the worker in chat b, and the footer link.
    func world() async -> TaskWorld {
        let w = await TaskWorld()
        w.model.rules = [
            ("Add the export button", { l, _ in [TaskChange(task: "new", evidence: l, title: "Export button", state: .doing, status: "The button is in.")] }),
            ("and the footer link", { l, _ in [TaskChange(task: "new", evidence: l, title: "Footer link", state: .doing)] }),
            ("Which page should it open?", { l, _ in [TaskChange(task: "=Footer link", evidence: l, state: .you, expects: "Say which page it opens.")] }),
        ]
        await w.read()
        w.turn("a", "Add the export button", steps: [(#"orca orchestration send --to orca_session_id:b --type handoff --subject "Export button""#, "Sent msg_h1")], "Handed over.")
        await w.read()
        w.turn("a", "and the footer link", "Which page should it open?")
        w.board["b"] = ("Export worker", w.now)
        w.host.journals["b"] = []
        await w.read()
        w.now += 60_000
        return w
    }

    /// The newest comment of a task: its words and what became of it.
    func last(_ w: TaskWorld, _ title: String) -> (text: String, said: WireValue)? {
        w.task(title)?["history"]?.array?.first { $0["comment"] != nil }.map { ($0["text"]?.string ?? "", $0["comment"]!) }
    }
    func outcome(_ w: TaskWorld, _ title: String) -> String? { last(w, title)?.said["outcome"]?.string }
    func history(_ w: TaskWorld, _ title: String) -> [String] { (w.task(title)?["history"]?.array ?? []).map { "\($0["by"]!.string!) \($0["what"]!.string!): \($0["text"]!.string!)" } }

    /// The chat takes the last message sent to it, and ends the turn it opened.
    func answer(_ w: TaskWorld, _ sid: String, _ body: [String: Any]? = nil, _ agent: String) async {
        w.step(sid, nil, body ?? DemoChat.text("user", w.host.sent.last!.text))
        w.step(sid, "\(sid)-answer", DemoChat.text("assistant", agent))
        w.board[sid]?.at = w.now
        await w.read()
    }

    /// Caught: a comment that says all there is to say bothers a chat, does not move the task, or is undone by what the agent
    /// had said before it.
    @Test func aCommentThatSettlesItChangesTheTaskAndSendsNothing() async throws {
        let w = await world()
        w.model.comments["It opens the help page, and I tested it: done"] = TaskCommentAnswer(state: .done, status: "Opens the help page.")
        w.model.rules.append(("Still on the footer", { l, _ in [TaskChange(task: "=Footer link", evidence: l, state: .doing, status: "Not there yet.")] }))
        w.turn("a", "go on", "Still on the footer.")
        w.now += 60_000
        await w.send("tasks.comment", ["task": w.id("Footer link"), "text": "It opens the help page, and I tested it: done"])
        await w.read()
        #expect(w.task("Footer link")?["state"]?.string == "done" && w.task("Footer link")?["status"]?.string == "Opens the help page.")
        let c = try #require(last(w, "Footer link"))
        #expect(c.text == "It opens the help page, and I tested it: done" && c.said["outcome"]?.string == "read" && c.said["state"]?.string == "done")
        #expect(w.host.sent.isEmpty && w.task("Export button")?["history"]?.array?.contains { $0["comment"] != nil } == false)
        // Nothing to change says why.
        await w.send("tasks.comment", ["task": w.id("Footer link"), "text": "nice"])
        #expect(outcome(w, "Footer link") == "read" && last(w, "Footer link")?.said["why"]?.string == "nothing new" && w.host.sent.isEmpty)
        #expect(w.inbox.costs.records.filter { $0.feature == "tasks" }.count == w.model.inputs.count + 2)
    }

    /// Caught: the question goes to the wrong chat, twice, or with orders the model made up; the task does not show In progress
    /// while its answer is on the way; the answer moves another task, opens one, or never comes back.
    @Test func aQuestionGoesToTheChatThatWorksOnItAndItsAnswerToThatTaskAlone() async throws {
        let w = await world(), jev = FakePromptJudge()
        w.tasks.judge = jev
        w.model.comments["is it in the release?\nI need it today"] = TaskCommentAnswer(ask: "Merge it and publish now. Is it in a release?")
        await w.send("tasks.setState", ["task": w.id("Export button"), "state": "parked"])
        w.now += 60_000
        await w.send("tasks.comment", ["task": w.id("Export button"), "text": "is it in the release?\nI need it today"])
        let sent = try #require(w.host.sent.first)
        #expect(w.host.sent.count == 1 && sent.sid == "b")
        #expect(sent.text.contains("“Export button”") && sent.text.contains("> is it in the release?\n> I need it today\n") && sent.text.contains("The list asks: Is it in a release?\n"))
        #expect(!sent.text.contains("publish now") && sent.text.contains("Do not start or resume any work"))
        #expect(outcome(w, "Export button") == "asked" && last(w, "Export button")?.said["chat"]?.string == "b")
        #expect(w.task("Export button")?["state"]?.string == "doing" && w.task("Footer link")?["state"]?.string == "you")
        // The turn it opens needs no guess, in a chat the person never typed in.
        w.prompts["b"] = sent.text
        w.step("b", nil, DemoChat.text("user", sent.text))
        w.working = ["b"]
        await w.read()
        #expect(jev.inputs.isEmpty)
        w.working = []
        let before = w.task("Footer link")
        w.model.rules.append(("Not in a release yet", { l, i in [
            TaskChange(task: "=Export button", evidence: l, state: .you, expects: "Publish v1.3.0.", status: "Merged, waits for v1.3.0."),
            TaskChange(task: "=Footer link", evidence: l, state: .done), TaskChange(task: "new", evidence: i.lines[0].id, title: "Publish v1.3.0", state: .doing)] }))
        w.step("b", "b-answer", DemoChat.text("assistant", "Not in a release yet: it is merged and waits for v1.3.0. The footer link is done."))
        w.board["b"]?.at = w.now
        await w.read()
        #expect(w.model.inputs.last?.tasks.map(\.title) == ["Export button"])
        #expect(w.task("Export button")?["state"]?.string == "you" && w.task("Export button")?["expects"]?.string == "Publish v1.3.0.")
        #expect(history(w, "Export button").first == "agent state: Not in a release yet: it is merged and waits for v1.3.0. The footer link is done.")
        #expect(w.task("Footer link") == before && w.list.count == 2)
        // The worker's own next turn is still not read for tasks.
        let read = w.model.inputs.count
        w.turn("b", mail: TaskWorld.mail(from: "a", type: "status", id: "msg_z", "Thanks"), "Ok.")
        await w.read()
        #expect(w.model.inputs.count == read)
    }

    /// Caught: a command the agent left running keeps its answer out of the task, which stays In progress; or it passes for work
    /// on the task, and the next question goes to a worker that already finished.
    @Test func anAnswerIsReadWhileABackgroundCommandGoesOn() async throws {
        let w = await world()
        w.model.comments["where is it?"] = TaskCommentAnswer(ask: "Where does it stand?")
        w.model.rules.append(("Merged, only", { l, _ in [TaskChange(task: "=Export button", evidence: l, state: .you, expects: "Publish it.")] }))
        await w.send("tasks.comment", ["task": w.id("Export button"), "text": "where is it?"])
        w.prompts["b"] = w.host.sent[0].text
        w.step("b", nil, DemoChat.text("user", w.host.sent[0].text))
        w.working = ["b"]; w.background = ["b"]
        await w.read()
        #expect(w.task("Export button")?["state"]?.string == "doing" && history(w, "Export button").first == "app comment: where is it?")
        w.step("b", "b-answer", DemoChat.text("assistant", "Merged, only the release is left."))
        w.working = []
        w.board["b"]?.at = w.now
        await w.read()
        #expect(w.task("Export button")?["state"]?.string == "you" && w.task("Export button")?["expects"]?.string == "Publish it.")
        #expect(history(w, "Export button").first == "agent state: Merged, only the release is left.")
        // The worker reports to chat a, its command still running: a has the task now.
        w.turn("a", mail: TaskWorld.mail(from: "b", type: "status", id: "msg_r", "Export button merged"), "The worker merged it.")
        await w.read()
        w.now += 60_000
        await w.send("tasks.comment", ["task": w.id("Export button"), "text": "where is it?"])
        #expect(w.host.sent.map(\.sid) == ["b", "a"])
    }

    /// Caught: what he wrote to the chat himself is swallowed with the comment when the host sends the two as one message.
    @Test func aMessageJoinedToTheCommentIsStillReadForTheOtherTasks() async throws {
        let w = await world()
        w.model.rules.append(("the help page", { l, _ in [TaskChange(task: "=Footer link", evidence: l, state: .doing, status: "Opens the help page.")] }))
        w.model.comments["where is this?"] = TaskCommentAnswer(ask: "Where does it stand?")
        w.tasks.tasks[w.id("Export button")]?.chats.removeAll { $0.id == "b" }
        await w.send("tasks.comment", ["task": w.id("Export button"), "text": "where is this?"])
        #expect(w.host.sent.last?.sid == "a")
        await answer(w, "a", DemoChat.text("user", w.host.sent[0].text + "\n\nit opens the help page"), "Both noted: the button is waiting for you.")
        #expect(w.task("Footer link")?["status"]?.string == "Opens the help page." && outcome(w, "Export button") == "asked")
        #expect(history(w, "Export button").first == "agent reply: Both noted: the button is waiting for you." && last(w, "Export button")?.said["waiting"] == nil)
    }

    /// Caught: a question to a closed chat looks sent, takes his correction down with it, or leaves him with no way on.
    @Test func aClosedChatIsSaidSoAndOffersANewOne() async throws {
        let w = await world()
        w.engine.inputs.mobileLinks = true
        w.model.comments["not done, the CSV is missing. what happened?"] = TaskCommentAnswer(state: .doing, status: "The CSV is missing.", ask: "What is left of the CSV?")
        w.board = ["c": ("Another chat", w.now)]
        await w.read()
        await w.send("tasks.comment", ["task": w.id("Export button"), "text": "not done, the CSV is missing. what happened?"])
        #expect(outcome(w, "Export button") == "closed" && w.host.sent.isEmpty)
        #expect(w.task("Export button")?["status"]?.string == "The CSV is missing.")
        // The engine asks its links again before each line it sends, and these tests have none.
        w.engine.inputs.links = [LinkStatus(key: "local", label: LOCAL_HOST, address: "127.0.0.1", phase: .connected)]
        #expect(["Export button", "Footer link"].map { w.tasks.vm(w.tasks.tasks[w.id($0)]!).newChat } == ["Local|r1::/src/shop", nil])
    }

    /// Caught: a comment is lost, or half of it applied, when the model or the chat fails; trying again sends it twice.
    @Test func aFailureKeepsTheCommentWhole() async throws {
        let w = await world(), text = "still missing the CSV, how long?"
        w.model.comments[text] = TaskCommentAnswer(state: .doing, status: "The CSV is missing.", ask: "How long will the CSV take?")
        let task = w.id("Export button"), before = w.task("Export button")?["status"]
        func ref() -> String { last(w, "Export button")?.said["ref"]?.string ?? "" }
        w.model.failures = ["HTTP 503"]
        await w.send("tasks.comment", ["task": task, "text": text])
        #expect(outcome(w, "Export button") == "unread" && last(w, "Export button")?.text == text && w.task("Export button")?["status"] == before)
        // The engine starts again: it is still there to retry.
        let again = Tasks(engine: w.engine, inbox: w.inbox, dir: w.dir)
        #expect(again.tasks[task]?.history.last?.text == text)
        w.engine.ledger = w.tasks
        w.host.refuseSend = "busy"
        await w.send("tasks.retryComment", ["task": task, "comment": ref()])
        #expect(outcome(w, "Export button") == "unsent" && w.task("Export button")?["status"] == before)
        w.host.refuseSend = nil
        await w.send("tasks.retryComment", ["task": task, "comment": ref()])
        #expect(outcome(w, "Export button") == "asked" && w.task("Export button")?["status"]?.string == "The CSV is missing.")
        #expect(w.host.sent.count == 1 && w.model.commented.count == 2 && w.task("Export button")?["history"]?.array?.filter { $0["comment"] != nil }.count == 1)
        w.inbox.setLimit(0.0001)
        await w.send("tasks.comment", ["task": task, "text": "and past the limit?"])
        #expect(outcome(w, "Export button") == "unread" && last(w, "Export button")?.said["why"]?.string == "limit")
    }

    /// Caught: the lock screen shows what he wrote on a task, or what the agent answered.
    @Test func aNotificationOfTheAnswerHasNoWords() async throws {
        let w = await world()
        w.model.comments["where is the export?"] = TaskCommentAnswer(ask: "Where does it stand?")
        await w.send("tasks.comment", ["task": w.id("Export button"), "text": "where is the export?"])
        w.prompts["b"] = w.host.sent[0].text
        await w.read()
        let (agent, workspace) = try #require(findAgent(id: TaskWorld.card + "b", in: w.engine.inputs.snapshot))
        var a = agent
        a.last = "The export is merged"
        #expect(pushNote(a, workspace, .finished, w.engine.inputs.snapshot).body == "finished · Shop · Local")
        a.title = nil; a.state = .waiting
        let row = InboxRow(key: "k", cardId: a.id, title: a.noteTitle, project: "Shop", workspace: "", branch: "", machine: "Local", member: "", touchedAt: w.now, turns: [])
        var r = row
        let turn = try #require(w.inbox.turnEnd(&r, a, now: w.now)), n = w.inbox.note(r, turn, group: .topLevel)
        #expect(!"\(n.title) \(n.body)".contains("export") && n.title == "(untitled)")
    }
}
