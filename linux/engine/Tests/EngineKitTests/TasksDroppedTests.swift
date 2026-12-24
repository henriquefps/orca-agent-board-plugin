import AgentBoardCore
import AgentBoardLink
import Foundation
import Testing
@testable import EngineKit

/// A task he gave up (docs/tasks.md, `dropped`), as a phone receives it: `state` `done` with `dropped`.
@MainActor
@Suite struct TasksDroppedTests {
    static let title = "Lines, shipping and report"

    /// A plan of three steps asked in chat a: the first done, pull request #12 open for the rest.
    func world() async -> TaskWorld {
        let w = await TaskWorld()
        w.model.rules = [
            ("first the lines, then the shipping, then the report", { l, _ in [TaskChange(task: "new", evidence: l, title: Self.title, state: .doing,
                                                                                       steps: [.init(title: "Lines"), .init(title: "Shipping"), .init(title: "Report")])] }),
            ("The lines are done", { l, _ in [TaskChange(task: "=" + Self.title, evidence: l, state: .you, expects: "Review PR #12.", status: "The lines are in.",
                                                         steps: [.init(n: 1, done: true)], links: [.init(ref: "#12")])] }),
        ]
        await w.read()
        w.turn("a", "first the lines, then the shipping, then the report", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/12\n")], "The lines are done. PR #12 has the rest.")
        await w.read()
        w.now += 60_000
        return w
    }
    func task(_ w: TaskWorld) -> WireValue { w.task(Self.title) ?? .null }
    /// "dropped x-- | why"
    func shows(_ w: TaskWorld) -> String {
        let t = task(w), steps = (t["steps"]?.array ?? []).map { $0["done"] == .bool(true) ? "x" : "-" }.joined()
        return "\(t["dropped"] == .bool(true) ? "dropped" : TaskWorld.state(t) ?? "gone") \(steps) | \(t["status"]?.string ?? "")"
    }
    func says(_ state: TaskState?, _ status: String = "") -> (String, TaskInput) -> [TaskChange] { { l, _ in [TaskChange(task: "=" + Self.title, evidence: l, state: state, status: status)] } }

    /// Caught: what he gave up by hand still nags as open (quiet, asked about at every prompt), claims steps nobody did, is
    /// deleted early or never, or an older page, which knows five states, gets one that breaks it.
    @Test func givenUpByHandItIsOver() async throws {
        let w = await world(), jev = FakePromptJudge()
        w.tasks.judge = jev
        let was = task(w)
        #expect(await w.send("tasks.sort", ["task": w.id(Self.title), "answer": "drop"])?["ok"] == .bool(true))
        #expect(shows(w) == "dropped x-- | The lines are in.")
        await w.send("tasks.unsort", ["task": w.id(Self.title)])
        #expect(task(w) == was)
        await w.send("tasks.setState", ["task": w.id(Self.title), "state": "dropped"])
        #expect(shows(w) == "dropped x-- | The lines are in." && task(w)["state"]?.string == "done" && task(w)["expects"]?.string == "")
        let e = try #require(task(w)["history"]?.array?.first)
        #expect(e["state"]?.string == "done" && e["dropped"] == .bool(true) && e["by"]?.string == "app")
        w.prompts["a"] = "why is the page slow?"
        w.step("a", nil, DemoChat.text("user", "why is the page slow?"))
        w.working = ["a"]
        await w.read()
        #expect(jev.inputs.isEmpty && w.tasks.prRefs.isEmpty)
        // Kept on disk as what it is, and as long as a done one.
        #expect(Tasks(engine: w.engine, inbox: w.inbox, dir: w.dir).tasks.values.map(\.state) == [.dropped])
        w.engine.ledger = w.tasks
        w.now += Tasks.keepMs - 120_000
        await w.read()
        #expect(task(w)["quiet"] == .bool(false))
        w.now += 240_000
        await w.read()
        #expect(w.list.isEmpty)
    }

    /// Caught: he writes that it ended and why, and the task stays open, forgets the reason, or a chat is bothered with it.
    @Test func aCommentThatGivesItUpKeepsWhyAndAsksNobody() async throws {
        let w = await world()
        w.model.comments["I won't do this, the plan made no sense"] = TaskCommentAnswer(state: .dropped, status: "Given up: the plan made no sense.", ask: "What is left?")
        w.model.comments["no more of this"] = TaskCommentAnswer(state: .dropped)
        await w.send("tasks.comment", ["task": w.id(Self.title), "text": "I won't do this, the plan made no sense"])
        #expect(shows(w) == "dropped x-- | Given up: the plan made no sense." && w.host.sent.isEmpty)
        let e = try #require(task(w)["history"]?.array?.first)
        #expect(e["text"]?.string == "I won't do this, the plan made no sense" && e["comment"]?["outcome"]?.string == "read" && e["comment"]?["dropped"] == .bool(true))
        // The model gave no reason: his words are it.
        await w.send("tasks.setState", ["task": w.id(Self.title), "state": "todo"])
        w.now += 60_000
        await w.send("tasks.comment", ["task": w.id(Self.title), "text": "no more of this"])
        #expect(shows(w) == "dropped x-- | no more of this" && w.host.sent.isEmpty)
    }

    /// Caught: "later" throws the work away, or giving it up in the chat leaves it open; the agent's reply then replaces his reason.
    @Test func hisWordsInTheChatDropItAndLaterParksIt() async throws {
        let w = await world()
        w.model.rules += [("leave it for later", says(.parked)), ("I won't do this any more", says(.dropped, "Given up: too expensive.")), ("Understood, I closed", says(nil, "PR #12 is closed."))]
        w.turn("a", "leave it for later", "Fine.")
        await w.read()
        #expect(shows(w) == "parked x-- | The lines are in.")
        // A comment's answer still on its way does not keep it in progress.
        w.model.comments["where is it?"] = TaskCommentAnswer(ask: "Where does it stand?")
        await w.send("tasks.comment", ["task": w.id(Self.title), "text": "where is it?"])
        #expect(shows(w) == "doing x-- | The lines are in.")
        w.turn("a", "I won't do this any more, too expensive", "Understood, I closed the pull request.")
        await w.read()
        #expect(shows(w) == "dropped x-- | Given up: too expensive." && task(w)["history"]?.array?.first?["text"]?.string == "I won't do this any more, too expensive")
        #expect(task(w)["history"]?.array?.first?["item"]?.string != nil, "it opens the chat there")
    }

    /// Caught: work he still wants disappears because an agent failed at it, or because the model takes his request for a refusal.
    @Test func anAgentThatCouldNotDoItDropsNothing() async throws {
        let w = await world()
        w.model.rules += [("I could not do it", says(.dropped, "The provider refused.")),
                          ("Add a map", { l, _ in [TaskChange(task: "new", evidence: l, title: "Map", state: .doing), TaskChange(task: "=Map", evidence: l, state: .dropped)] }),
                          ("no, not the font", { l, _ in [TaskChange(task: "new", evidence: l, title: "New font", state: .dropped)] })]
        w.turn("a", "go on", "I could not do it: the provider refused.")
        await w.read()
        #expect(shows(w) == "you x-- | The provider refused.")
        w.turn("a", "Add a map", "There is no map service here. A new font?")
        w.turn("a", "no, not the font", "Fine.")
        await w.read()
        #expect(w.state("Map") == "doing" && w.task("New font") == nil)
    }

    /// Caught: what he gave up comes back as Done, all steps ticked, when its pull request is merged or released afterwards, or in
    /// the very turn he gave it up.
    @Test func aMergeAfterwardsLeavesItDropped() async throws {
        let w = await world()
        w.model.rules += [("I give it up", says(.dropped, "Given up.")), ("released with everything", says(.done, "All out."))]
        w.turn("a", "I give it up. merge what is there", steps: [("gh pr merge 12 --squash", "Merged")], "Merged.")
        await w.read()
        #expect(shows(w) == "dropped x-- | Given up.")
        #expect(task(w)["links"]?.array?.first?["state"]?.string == "merged")
        w.turn("a", "publish the shop", steps: [("gh release create v2.0.0", "https://github.com/acme/shop/releases/tag/v2.0.0\n")], "v2.0.0 is released with everything: all the steps, lines, shipping and report.")
        await w.read()
        #expect(shows(w) == "dropped x-- | Given up.")
        // A task without steps, finished by the merge before the turn that gave it up was read.
        w.model.rules.append(("Add the banner", { l, _ in [TaskChange(task: "new", evidence: l, title: "Banner", state: .doing)] }))
        w.model.rules.append(("PR #13 is open", { l, _ in [TaskChange(task: "=Banner", evidence: l, state: .you, expects: "Review it.", links: [.init(ref: "#13")])] }))
        w.model.rules.append(("no banner after all", { l, _ in [TaskChange(task: "=Banner", evidence: l, state: .dropped, status: "No banner after all.")] }))
        w.turn("a", "Add the banner", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/13\n")], "PR #13 is open.")
        await w.read()
        w.turn("a", "no banner after all, just merge its cleanup", steps: [("gh pr merge 13 --squash", "Merged")], "Merged.")
        await w.read()
        let t = try #require(w.task("Banner"))
        #expect(t["dropped"] == .bool(true) && t["status"]?.string == "No banner after all." && t["history"]?.array?.contains { $0["state"]?.string == "done" && $0["dropped"] == nil } == false)
    }

    /// Caught: he asks for the work again and it stays buried, or a second task opens beside it.
    @Test func askedAgainItIsBack() async throws {
        let w = await world()
        await w.send("tasks.setState", ["task": w.id(Self.title), "state": "dropped"])
        w.model.rules += [("I changed my mind", says(.doing, "Back on the shipping."))]
        w.turn("a", "I changed my mind, let's finish it", "On the shipping now.")
        await w.read()
        #expect(shows(w) == "doing x-- | Back on the shipping." && w.list.count == 1)
    }
}
