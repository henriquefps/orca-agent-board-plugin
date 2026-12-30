import AgentBoardCore
import AgentBoardLink
import Foundation
import OrcaLink
import Testing
@testable import EngineKit

/// The Tasks tab from a task service (docs/tasks.md, "From a task service"): a service that speaks the contract in memory, as the
/// agents touch it, and what the phone gets of it.
@MainActor
@Suite struct TaskServiceTests {
    static let day: Int64 = 86_400_000

    /// Chats a and b on the board, and a service with one task of theirs.
    func world() async -> (TaskWorld, DemoTaskService) {
        let demo = DemoTaskService()
        demo.create(7, "Export button", project: "shop", .doing, "Reading the page", at: NOW - 3_600_000, session: "b")
        let w = await TaskWorld(service: demo)
        w.board = ["a": ("Exports", w.now), "b": ("Export worker", w.now)]
        w.host.journals = ["a": [], "b": []]
        await w.read()
        return (w, demo)
    }
    func trouble(_ w: TaskWorld) -> String? { w.settings["source"]?["trouble"]?.string }
    func history(_ w: TaskWorld, _ title: String) -> [String] { (w.task(title)?["history"]?.array ?? []).map { "\($0["what"]!.string!): \($0["text"]!.string!)" } }
    func outcome(_ w: TaskWorld, _ title: String) -> String? { w.task(title)?["history"]?.array?.first { $0["comment"] != nil }?["comment"]?["outcome"]?.string }

    /// Caught: what an agent does at the service does not reach the phone, or reaches it with the wrong state, history or chat.
    @Test func whatTheAgentsDoReachesThePhone() async throws {
        let (w, demo) = await world()
        demo.page = 2 // several answers for one read
        demo.create(8, "Footer link", project: "shop", .todo, session: "gone")
        demo.act(7, "linked", "https://github.com/acme/shop/pull/4", session: "b")
        demo.act(7, "noted", "The button is in", session: "a")
        demo.act(7, "waits", "Say which columns it exports", session: "b")
        await w.poll()
        var t = try #require(w.task("Export button"))
        #expect(t["number"]?.int == 7 && t["state"]?.string == "you" && t["stopped"] == .bool(false) && t["expects"]?.string == "Say which columns it exports")
        #expect(history(w, "Export button") == ["waits: Say which columns it exports", "noted: The button is in", "linked: https://github.com/acme/shop/pull/4", "created: Reading the page"])
        #expect(t["history"]?.array?.first?["agent"]?.string == "claude" && t["history"]?.array?.first?["computer"]?.string == "studio")
        #expect(t["chats"]?.array?.compactMap { $0["cardId"]?.string } == [TaskWorld.card + "b", TaskWorld.card + "a"] && t["links"]?.array?.first?["ref"]?.string == "#4")
        // A session the board does not know offers nothing.
        #expect(w.task("Footer link")?["chats"]?.array?.isEmpty == true && w.task("Footer link")?["history"]?.array?.first?["chat"] == nil)
        demo.act(7, "finished", "Out in v1.2", session: "b")
        demo.act(8, "took", "", session: "a")
        w.now += Self.day
        await w.poll()
        t = try #require(w.task("Export button"))
        #expect(t["state"]?.string == "done" && t["status"]?.string == "Out in v1.2" && w.task("Footer link")?["state"]?.string == "doing")
        // Nobody touched it for the days the service says: stopped, with no change there.
        w.now += 2 * Self.day
        await w.settle()
        #expect(w.task("Footer link")?["stopped"] == .bool(true) && w.task("Export button")?["state"]?.string == "done")
    }

    /// Caught: chats go on being sent to a model with a service configured, the ledger's files change, or it does not come back
    /// when the service is taken away.
    @Test func theLedgerRestsWhileAServiceIsConfigured() async throws {
        let (w, _) = await world()
        w.tasks.setOn(true)
        w.model.rules = [("Add a page", { l, _ in [TaskChange(task: "new", evidence: l, title: "A page", state: .doing)] })]
        func files() -> [String: Data] { Dictionary(uniqueKeysWithValues: ((try? FileManager.default.contentsOfDirectory(atPath: w.dir)) ?? []).map { ($0, FileManager.default.contents(atPath: "\(w.dir)/\($0)") ?? Data()) }) }
        let before = files()
        w.turn("a", "Add a page", "Done.")
        await w.read()
        #expect(w.model.inputs.isEmpty && files() == before && !before.isEmpty && w.list.count == 1)
        for (type, f) in [("tasks.setState", ["task": "7", "state": "done"]), ("tasks.rename", ["task": "7", "title": "x"]), ("tasks.discard", ["task": "7"]), ("tasks.setOn", ["on": false])] as [(String, [String: Any])] {
            #expect(await w.send(type, f)?["ok"] == .bool(false), "\(type)")
        }
        w.server.connectTasks(nil) { w.tasks }
        await w.read()
        #expect(w.model.inputs.count == 1 && w.task("A page") != nil && w.task("Export button") == nil)
    }

    /// Caught: a service that is away or refuses the token empties the list, is not told apart from the other, or the copy is lost
    /// with a restart.
    @Test func theLastCopyStaysWhenTheServiceDoesNot() async throws {
        let (w, demo) = await world(), dir = tempDir(), at = URL(string: "https://tasks.example.com")!
        for (mode, says) in [(DemoTaskService.Mode.down, "unreachable"), (.refused, "refused")] {
            demo.mode = mode
            await w.poll()
            #expect(trouble(w) == says && w.task("Export button") != nil && w.settings["source"]?["updatedAt"]?.int == Int(NOW / 60_000 * 60_000))
        }
        demo.mode = .up
        await w.poll()
        #expect(w.settings["source"]?["trouble"] == .null)
        let first = TaskService(engine: w.engine, address: at, dir: dir, call: demo.call)
        await first.sync()
        demo.mode = .down
        let again = TaskService(engine: w.engine, address: at, dir: dir, call: demo.call), other = TaskService(engine: w.engine, address: URL(string: "https://other.example.com")!, dir: dir, call: demo.call)
        await again.sync()
        #expect(again.vms(nil).map(\.title) == ["Export button"] && again.updatedAt != nil && again.trouble == .unreachable)
        #expect(other.vms(nil).isEmpty)
    }

    /// Caught: the phone keeps tasks the service lost when its data was restored, or never gets those made after.
    @Test func aServiceThatWentBackInTimeIsReadAgain() async throws {
        let (w, demo) = await world()
        demo.act(7, "noted", "Half done", session: "b")
        await w.poll()
        demo.entries = []; demo.items = [:]
        demo.create(3, "Restored", project: "shop")
        await w.poll()
        #expect(w.list.count == 1 && w.task("Restored") != nil && trouble(w) == nil)
    }

    /// Caught: a comment is kept at the service and never reaches the agent, reaches the wrong chat or not in his words, or is
    /// sent to a chat when the service did not keep it.
    @Test func aCommentGoesToTheServiceAndToTheChatThatLastWorkedOnIt() async throws {
        let (w, demo) = await world(), text = "blue, not grey\nand test it"
        demo.act(7, "noted", "Grey it is", session: "a")
        demo.act(7, "noted", "By a chat that closed", session: "gone")
        await w.poll()
        #expect(await w.send("tasks.comment", ["task": "7", "text": text])?["ok"] == .bool(true))
        let e = try #require(demo.entries.last), sent = try #require(w.host.sent.first)
        #expect(e.what == "noted" && e.text == text && e.agent == "owner" && e.session == nil)
        #expect(w.host.sent.count == 1 && sent.sid == "a" && sent.text.contains("#7") && sent.text.contains("> blue, not grey\n> and test it\n"))
        #expect(outcome(w, "Export button") == "asked" && history(w, "Export button").first == "noted: \(text)" && w.model.commented.isEmpty)
        // The service made it the status; the task stands where the agents left it.
        #expect(w.task("Export button")?["status"]?.string == "By a chat that closed")
        // The chat does not take it: kept, and sent once when tried again.
        w.now += 60_000
        w.host.refuseSend = "busy"
        await w.send("tasks.comment", ["task": "7", "text": "and the header"])
        #expect(outcome(w, "Export button") == "unsent")
        w.host.refuseSend = nil
        let ref = w.task("Export button")?["history"]?.array?.first?["comment"]?["ref"]?.string ?? ""
        await w.send("tasks.retryComment", ["task": "7", "comment": ref])
        #expect(outcome(w, "Export button") == "asked" && w.host.sent.count == 2 && demo.entries.filter { $0.agent == "owner" }.count == 2)
        // The service does not keep it, or it is too long to: no chat hears of it.
        #expect(await w.send("tasks.comment", ["task": "7", "text": String(repeating: "a", count: 1001)])?["ok"] == .bool(false))
        demo.mode = .down
        #expect(await w.send("tasks.comment", ["task": "7", "text": "lost?"])?["ok"] == .bool(false))
        #expect(w.host.sent.count == 2)
    }

    /// Caught: with every chat of the task closed the comment looks sent, or he gets no way on.
    @Test func aCommentWithNoChatLeftOffersANewOne() async throws {
        let (w, _) = await world()
        w.board = ["a": ("Exports", w.now)]
        await w.read()
        w.engine.inputs.mobileLinks = true
        await w.send("tasks.comment", ["task": "7", "text": "still there?"])
        #expect(outcome(w, "Export button") == "closed" && w.host.sent.isEmpty)
        // The engine asks its links again before each line it sends, and these tests have none.
        w.engine.inputs.links = [LinkStatus(key: "local", label: LOCAL_HOST, address: "127.0.0.1", phase: .connected)]
        #expect(w.server.taskService?.vms(nil).first?.newChat == "Local|r1::/src/shop")
    }
}
