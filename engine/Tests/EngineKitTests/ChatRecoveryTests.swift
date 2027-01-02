import Foundation
import NIOEmbedded
import AgentBoardLink
import OrcaLink
import Testing
@testable import EngineKit

/// A chat's host the test drives: each subscription's first page, history pages by cursor, and streams it ends.
final class FakeChatHost: ChatPort, @unchecked Sendable {
    private let lock = NSLock()
    private var conts: [AsyncThrowingStream<ChatEvent, Error>.Continuation] = []
    private var _stops = 0, _cancels = 0, _history = 0
    /// The first page of the next subscriptions (the last one repeats).
    var snapshots: [ChatPage] = []
    /// Older pages, by the cursor they end before (`sequence`).
    var older: [Int64: ChatPage] = [:]
    /// New subscriptions fail at once.
    var refuse = false
    /// The streams carry the chat's suggested reply; the first page says this about it.
    var suggests = false
    var firstSuggestion = SuggestionFrame()

    var subscribed: Int { lock.withLock { conts.count } }
    var stops: Int { lock.withLock { _stops } }
    var cancels: Int { lock.withLock { _cancels } }
    var historyReads: Int { lock.withLock { _history } }

    static func page(_ ids: [String], hasOlder: Bool = false, oldest: Int64? = nil, working: Bool = false, epoch: String? = nil) -> ChatPage {
        var p: [String: Any] = ["items": ids.enumerated().map { DemoChat.item($1, $0, Int64($0) * 1000, turn: nil, DemoChat.text("assistant", "x")) },
                                "hasOlder": hasOlder, "working": working, "fence": 1]
        if let oldest { p["window"] = ["oldest": ["epoch": "e", "sequence": oldest]] }
        if let epoch { p["epoch"] = epoch }
        return ChatPage(LinkJSON(p))
    }

    /// Ends subscription `i` as a host does: its `end` frame, then the stream's end.
    func end(_ i: Int) { let c = lock.withLock { conts[i] }; c.yield(ChatEvent(.end)); c.finish() }
    func emit(_ i: Int, _ f: ChatFrame, suggestion: SuggestionFrame = SuggestionFrame()) { _ = lock.withLock { conts[i] }.yield(ChatEvent(f, suggestion: suggestion)) }

    /// Capabilities this host doesn't advertise (every other one it does).
    var refused: Set<String> = []
    func supports(_ capability: String) -> Bool { !refused.contains(capability) }
    /// The session of the last subscription.
    private var _session = ""
    var session: String { lock.withLock { _session } }
    func emit(_ i: Int, _ f: ChatFrame, turn: ChatItem?, cursor: ChatCursor?) { _ = lock.withLock { conts[i] }.yield(ChatEvent(f, turn: turn, cursor: cursor)) }
    /// How far the chats were said to be read.
    private var _reads: [Int64] = []
    var reads: [Int64] { lock.withLock { _reads } }
    func chatRead(_ sessionId: String, upTo cursor: ChatCursor) async throws { lock.withLock { _reads.append(cursor.sequence) } }
    func emit(_ i: Int, compacting: Bool, retry: ChatRetry? = nil) { _ = lock.withLock { conts[i] }.yield(ChatEvent(.other, compacting: compacting, retry: retry)) }
    func chatStream(_ sessionId: String) -> ChatStream {
        var cont: AsyncThrowingStream<ChatEvent, Error>.Continuation!
        let events = AsyncThrowingStream<ChatEvent, Error> { cont = $0 }
        let first: ChatPage? = lock.withLock {
            _session = sessionId
            conts.append(cont)
            return refuse ? nil : (conts.count <= snapshots.count ? snapshots[conts.count - 1] : snapshots.last)
        }
        if let first { cont.yield(ChatEvent(.page(first), suggestion: firstSuggestion)) } else { cont.finish(throwing: RPCError(code: "unavailable", message: "refused")) }
        return ChatStream(events: events, suggestions: suggests, stop: { [weak self] in self?.lock.withLock { self?._stops += 1 } })
    }
    func chatHistory(_ sessionId: String, before cursor: ChatCursor, limit: Int) async throws -> ChatPage {
        if let page = journalPage(sessionId, before: cursor.sequence, limit: limit) { return page }
        return lock.withLock { _history += 1; return older[cursor.sequence] ?? Self.page([]) }
    }
    /// Whole chats, by session: journal items, oldest first, read in pages.
    var journals: [String: [[String: Any]]] = [:]
    /// The sessions whose journal is on a turn.
    var working: Set<String> = []
    func chatTail(_ sessionId: String, limit: Int) async throws -> ChatPage {
        guard let page = journalPage(sessionId, before: .max, limit: limit) else { throw RPCError(code: "not_found", message: "") }
        return page
    }
    private func journalPage(_ sessionId: String, before: Int64, limit: Int) -> ChatPage? {
        guard let all = lock.withLock({ journals[sessionId] }) else { return nil }
        let past = all.filter { Int64($0["sequence"] as? Int ?? 0) < before }, items = Array(past.suffix(limit))
        return ChatPage(LinkJSON(["items": items, "hasOlder": past.count > items.count, "working": lock.withLock { working.contains(sessionId) }, "fence": 1, "epoch": "e1",
                                  "window": ["oldest": ["epoch": "e1", "sequence": items.first?["sequence"] ?? 0]]]))
    }
    /// What the writes carried: each send's `continuing`, each approval's words; the automatic-continue changes asked.
    private var _continuing: [String?] = [], _feedback: [String?] = [], _autoContinue: [Bool] = [], _queue: [Bool] = [], _behind: [Bool] = []
    /// The messages the chats took, and the code a send is refused with (nil: it is taken).
    private var _sent: [(sid: String, text: String)] = []
    var sent: [(sid: String, text: String)] { lock.withLock { _sent } }
    var refuseSend: String?
    var continuing: [String?] { lock.withLock { _continuing } }
    var queue: [Bool] { lock.withLock { _queue } }
    var behind: [Bool] { lock.withLock { _behind } }
    var feedback: [String?] { lock.withLock { _feedback } }
    var autoContinue: [Bool] { lock.withLock { _autoContinue } }
    /// The status streams the chat opened, and news to send on them.
    private var feeds: [AsyncThrowingStream<[ChatLimitChange], Error>.Continuation] = []
    var feedsOpened: Int { lock.withLock { feeds.count } }
    func pushLimits(_ news: [ChatLimitChange]) { for c in lock.withLock({ feeds }) { c.yield(news) } }
    func chatLimitFeed() -> AsyncThrowingStream<[ChatLimitChange], Error> {
        AsyncThrowingStream { c in lock.withLock { feeds.append(c) } }
    }
    func chatLimitContinue(_ sessionId: String, turnItemId: String, resetsAt: Double, on: Bool) async throws { lock.withLock { _autoContinue.append(on) } }
    func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String], queue: Bool, continuing: String?, operationId: String?) async throws -> ChatWrite {
        if let refuseSend { return .refused(code: refuseSend, message: "refused") }
        lock.withLock { _continuing.append(continuing); _queue.append(queue); _sent.append((sessionId, text)) }
        return .accepted(LinkJSON([:]))
    }
    func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String], queue: Bool, continuing: String?, operationId: String?,
                  behindTurn: Bool) async throws -> ChatWrite {
        lock.withLock { _behind.append(behindTurn) }
        return try await chatSend(sessionId, fence: fence, text: text, imagePaths: imagePaths, queue: queue, continuing: continuing, operationId: operationId)
    }
    func chatCancel(_ sessionId: String, fence: Int64?) async throws -> ChatWrite { lock.withLock { _cancels += 1 }; return .accepted(LinkJSON([:])) }
    func chatDeleteQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    func chatSendQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    func chatApprove(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, optionId: String, feedback: String?) async throws -> ChatWrite {
        lock.withLock { _feedback.append(feedback) }
        return .accepted(LinkJSON([:]))
    }
    func chatAnswer(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, answers: [ChatAnswer]) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    /// `setOption` refuses with this code (nil: it takes every pick).
    var refuseOption: String?
    func chatSetOption(_ sessionId: String, fence: Int64?, key: String, value: String) async throws -> ChatWrite {
        refuseOption.map { .refused(code: $0, message: "refused") } ?? .accepted(LinkJSON([:]))
    }
    /// The host can't save a pick, with this code.
    var refusePick: String?
    /// The picks told to the host, as "agent model key=value".
    private var _picks: [String] = []
    var picks: [String] { lock.withLock { _picks } }
    func chatRememberPick(_ sessionId: String, agent: String, modelId: String, key: String, value: String) async throws {
        lock.withLock { _picks.append("\(agent) \(modelId) \(key)=\(value)") }
        if let refusePick { throw RPCError(code: refusePick, message: "refused") }
    }
    /// The rewinds asked, as "item epoch files", and what the host answers.
    private var _rewinds: [String] = []
    var rewinds: [String] { lock.withLock { _rewinds } }
    var rewindAnswer = ChatRewind()
    var checkpoint: String?
    func chatRewind(_ sessionId: String, fence: Int64?, itemId: String, epoch: String, restoreFiles: Bool?) async throws -> ChatRewind {
        lock.withLock { _rewinds.append("\(itemId) \(epoch) \(restoreFiles.map(String.init) ?? "-")") }
        return rewindAnswer
    }
    func chatRewindCheckpoint(_ sessionId: String, itemId: String) async throws -> String? { checkpoint }
    func chatItem(_ sessionId: String, itemId: String) async throws -> ChatItem { throw RPCError(code: "not_found", message: "") }
    func chatCommands(_ sessionId: String) async throws -> [ChatCommand] { [] }
    /// What `agentSession.options` answers (nil: it fails).
    var options: ChatOptions?
    func chatOptions(_ sessionId: String) async throws -> ChatOptions {
        guard let options else { throw RPCError(code: "not_found", message: "") }
        return options
    }
    /// The computer's setting for the changed-files card.
    var turnDiffs = true
    func chatTurnDiffs() async -> Bool { turnDiffs }
    func chatUpload(_ sessionId: String, name: String, bytes: Data) async throws -> String { "" }
    func chatVisual(_ sessionId: String, file: String) async throws -> String? { nil }
    func chatVisualImage(_ sessionId: String, src: String, maxBytes: Int) async throws -> (data: Data, mime: String)? { nil }
    func chatAttachment(path: String) async throws -> (data: Data, mime: String)? { nil }
    func chatHostImage(worktree: String, path: String) async throws -> (data: Data, mime: String)? { nil }
    func chatCreate(worktree: String, agent: String) async throws -> String { "" }
    func chatAgents() async throws -> [String] { [] }
    func resolveChatPath(worktree: String, sessionId: String, pathText: String) async throws -> PathResolution { throw RPCError(code: "method_not_found", message: "") }
    func fileStat(_ source: FileSource) async throws -> FileStat { throw RPCError(code: "method_not_found", message: "") }
    func fileChunk(_ source: FileSource, offset: Int64, length: Int) async throws -> FileChunk { throw RPCError(code: "method_not_found", message: "") }
    /// What `orchestration.sessionWorkers` answers, or the error it throws.
    var workers: [ChatWorker] = []
    var workersError: Error?
    private var _workerReads = 0
    var workerReads: Int { lock.withLock { _workerReads } }
    /// The starts the last read passed.
    private var _started: [ChatStart] = []
    var started: [ChatStart] { lock.withLock { _started } }
    func chatWorkers(_ sessionId: String, started: [ChatStart]) async throws -> [ChatWorker] {
        lock.withLock { _workerReads += 1; _started = started }
        if let workersError { throw workersError }
        return workers
    }
    /// What `orchestration.workerShow` answers by Dispatch (nil: this machine doesn't run it).
    var homes: [String: ChatWorkerHome] = [:]
    private var _homeReads = 0
    var homeReads: Int { lock.withLock { _homeReads } }
    func chatWorkerHome(_ dispatchId: String) async throws -> ChatWorkerHome? {
        lock.withLock { _homeReads += 1 }
        return homes[dispatchId]
    }
}

/// A chat's stream the host ends (another reader's unsubscribe, a reconnect, a refused frame) opens again by itself.
extension ChatTests {
    /// The demo board with every chat on `host`, a browser, and its first chat open (its first page read).
    func openOnFake(_ host: FakeChatHost) async throws -> (Server, EmbeddedChannel, Int, String) {
        let (e, s) = await served()
        e.chatPortOverride = host
        s.chats.retryDelays = [0.05, 0.05, 0.05]
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        let first = try await lines(ch) { ls in ls.contains { $0["board"] != nil } }
        let cards = first.first { $0["board"] != nil }?["board"]?["items"]?.array ?? []
        let key = try #require(cards.first { $0["chat"] == .bool(true) }?["id"]?.string)
        s.receive(id, #"{"id":"o","type":"chat.open","key":"\#(key)"}"#)
        let opened = try await lines(ch) { ls in self.reply(ls, "o") != nil && ls.contains { $0["page"] != nil } }
        #expect(reply(opened, "o")?["ok"] == .bool(true))
        return (s, ch, id, key)
    }

    func frames(_ ls: [WireValue]) -> [WireValue] { ls.filter { $0["type"]?.string == "chat.frame" } }

    @Test func aStreamTheHostEndsOpensAgainAndSendsOnlyTheMergedGap() async throws {
        let host = FakeChatHost()
        // The browser has m1, m2; meanwhile m3…m6 came, and the new stream's page holds only m5, m6.
        host.snapshots = [FakeChatHost.page(["m1", "m2"]), FakeChatHost.page(["m5", "m6"], hasOlder: true, oldest: 5)]
        host.older[5] = FakeChatHost.page(["m2", "m3", "m4"], hasOlder: true, oldest: 2)
        let (s, ch, id, key) = try await openOnFake(host)

        host.end(0)
        let after = try await lines(ch) { ls in self.frames(ls).contains { $0["items"] != nil } }
        let fs = frames(after)
        #expect(fs.first?["reconnecting"] == .bool(true), "the browser hears it is reconnecting first")
        #expect(!fs.contains { $0["ended"] != nil }, "no end while a try is left")
        let batch = try #require(fs.first { $0["items"] != nil })
        #expect(batch["items"]?.array?.compactMap { $0["id"]?.string } == ["m2", "m3", "m4", "m5", "m6"], "the gap, in order, merged by id")
        #expect(batch["page"] == nil, "a merge, not a page that would replace the browser's items")
        #expect(host.subscribed == 2 && host.historyReads == 1)
        #expect(host.stops >= 1, "the ended stream is unsubscribed by its own id")
        #expect(s.chats.subscriptions == 1)

        // The chat keeps working on the new stream.
        s.receive(id, #"{"id":"w","type":"chat.send","key":"\#(key)","text":"hi"}"#)
        let sent = try await lines(ch) { ls in self.reply(ls, "w") != nil }
        #expect(reply(sent, "w")?["ok"] == .bool(true))
        s.closed(id)
    }

    @Test func aChatOpenedWithSavedItemsGetsOnlyTheMergedGap() async throws {
        let host = FakeChatHost()
        // The phone saved m1, m2; the host's page now holds m4, m5, and history before it m2, m3.
        host.snapshots = [FakeChatHost.page(["m4", "m5"], hasOlder: true, oldest: 4)]
        host.older[4] = FakeChatHost.page(["m2", "m3"], hasOlder: true, oldest: 2)
        let (e, s) = await served()
        e.chatPortOverride = host
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        let first = try await lines(ch) { ls in ls.contains { $0["board"] != nil } }
        let cards = first.first { $0["board"] != nil }?["board"]?["items"]?.array ?? []
        let key = try #require(cards.first { $0["chat"] == .bool(true) }?["id"]?.string)
        s.receive(id, #"{"id":"o","type":"chat.open","key":"\#(key)","known":["m1","m2"]}"#)
        let opened = try await lines(ch) { ls in self.reply(ls, "o") != nil && self.frames(ls).contains { $0["items"] != nil } }
        #expect(reply(opened, "o")?["ok"] == .bool(true))
        let fs = frames(opened)
        #expect(!fs.contains { $0["page"] != nil }, "a merge, not a page that would replace the saved items")
        #expect(fs.first { $0["items"] != nil }?["items"]?.array?.compactMap { $0["id"]?.string } == ["m2", "m3", "m4", "m5"])
        #expect(host.historyReads == 1)
        s.closed(id)
    }

    @Test func aChatTooFarBehindStartsOverFromTheLatestPage() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"]), FakeChatHost.page(["m9"], hasOlder: false)]
        let (s, ch, id, _) = try await openOnFake(host)
        host.end(0)
        let after = try await lines(ch) { ls in self.frames(ls).contains { $0["page"] != nil } }
        let page = try #require(frames(after).first { $0["page"] != nil }?["page"])
        #expect(page["items"]?.array?.compactMap { $0["id"]?.string } == ["m9"])
        s.closed(id)
    }

    /// The chat was rewound (on another phone, or while this one slept): what this browser has from the old epoch is
    /// replaced, even though the new page still holds a message it knows.
    @Test func aChatRewoundMeanwhileStartsOverFromItsPage() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1", "m2", "m3"], epoch: "e1"), FakeChatHost.page(["m1"], epoch: "e2"), FakeChatHost.page(["m1", "m4"], epoch: "e2")]
        let (s, ch, id, key) = try await openOnFake(host)
        host.end(0)
        var ls = try await lines(ch) { ls in self.frames(ls).contains { $0["page"] != nil || $0["items"] != nil } }
        let page = try #require(frames(ls).first { $0["page"] != nil }?["page"])
        #expect(page["items"]?.array?.compactMap { $0["id"]?.string } == ["m1"] && page["epoch"]?.string == "e2")
        // Opened again with the epoch it saved: a merge, and everything from its first item on.
        s.receive(id, #"{"id":"c","type":"chat.close","key":"\#(key)"}"#)
        s.receive(id, #"{"id":"o2","type":"chat.open","key":"\#(key)","known":["m1"],"epoch":"e2"}"#)
        ls = try await lines(ch) { ls in self.frames(ls).contains { $0["page"] != nil || $0["items"] != nil } }
        let batch = try #require(frames(ls).first { $0["items"] != nil })
        #expect(batch["whole"] == .bool(true) && batch["epoch"]?.string == "e2" && batch["page"] == nil)
        // A copy saved in the old epoch starts over.
        s.receive(id, #"{"id":"o3","type":"chat.open","key":"\#(key)","known":["m1","m2"],"epoch":"e1"}"#)
        ls = try await lines(ch) { ls in self.frames(ls).contains { $0["page"] != nil || $0["items"] != nil } }
        #expect(frames(ls).contains { $0["page"] != nil } && !frames(ls).contains { $0["items"] != nil })
        s.closed(id)
    }

    @Test func aRewindGoesWithItsEpochAndAnswersItsReason() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"], epoch: "e1")]
        let (s, ch, id, key) = try await openOnFake(host)
        func ask(_ n: String, _ type: String, _ more: String = "") async throws -> WireValue? {
            s.receive(id, #"{"id":"\#(n)","type":"\#(type)","key":"\#(key)","itemId":"m1"\#(more)}"#)
            return reply(try await lines(ch) { ls in self.reply(ls, n) != nil }, n)
        }
        #expect(try await ask("1", "chat.rewindCheck")?["result"]?["reason"] == .null)
        host.checkpoint = "non-git"
        #expect(try await ask("2", "chat.rewindCheck")?["result"]?["reason"]?.string == "non-git")
        #expect(try await ask("3", "chat.rewind", #","epoch":"e1","restoreFiles":true"#)?["ok"] == .bool(true))
        #expect(try await ask("4", "chat.rewind")?["ok"] == .bool(false), "never without the epoch the person saw")
        host.rewindAnswer = ChatRewind(refused: "workspace-busy")
        #expect(try await ask("5", "chat.rewind", #","epoch":"e1""#)?["result"]?["refused"]?.string == "workspace-busy")
        // A host without file snapshots never hears of files; one without the phone's rewind hears nothing.
        host.refused = [ChatCapability.rewindFiles]
        #expect(try await ask("6", "chat.rewindCheck")?["error"]?["code"]?.string == "unsupported")
        _ = try await ask("7", "chat.rewind", #","epoch":"e1","restoreFiles":true"#)
        host.refused = [ChatCapability.rewind]
        #expect(try await ask("8", "chat.rewind", #","epoch":"e1""#)?["error"]?["code"]?.string == "unsupported")
        #expect(host.rewinds == ["m1 e1 true", "m1 e1 -", "m1 e1 -"])
        s.closed(id)
    }

    /// The newest turn's record goes to the browser when it changes (its own may be on an older page), and a chat read is
    /// told to its host up to the last frame, only where the host takes that from a phone.
    @Test func theNewestTurnAndAReadGoWithTheStream() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"], epoch: "e1")]
        let (s, ch, id, key) = try await openOnFake(host)
        func turn(_ state: String) -> ChatItem { ChatItem(LinkJSON(["itemId": "t", "revision": 0, "sequence": -1, "observedAt": 1, "body": ["kind": "turn", "state": state]])) }
        func batch(_ m: String) -> ChatFrame { .batch(items: FakeChatHost.page([m]).items, removed: [], fence: 1, queued: nil, working: nil) }
        host.emit(0, batch("m2"), turn: turn("running"), cursor: ChatCursor(epoch: "e1", sequence: 7))
        host.emit(0, batch("m3"), turn: turn("running"), cursor: ChatCursor(epoch: "e1", sequence: 8))
        host.emit(0, batch("m4"), turn: turn("completed"), cursor: ChatCursor(epoch: "e1", sequence: 9))
        let fs = frames(try await lines(ch) { ls in self.frames(ls).filter { $0["items"] != nil }.count == 3 })
        #expect(fs.map { $0["turn"]?["state"]?.string } == ["running", nil, "completed"])
        func read(_ n: String) async throws -> WireValue? {
            s.receive(id, #"{"id":"\#(n)","type":"chat.read","key":"\#(key)"}"#)
            return reply(try await lines(ch) { ls in self.reply(ls, n) != nil }, n)?["ok"]
        }
        #expect(try await read("r1") == .bool(true) && host.reads == [9])
        host.refused = [ChatCapability.attentionAck]
        #expect(try await read("r2") == .bool(true) && host.reads == [9])
        s.closed(id)
    }

    @Test func aStreamThatCannotOpenAgainEndsAfterItsTries() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        let (s, ch, id, key) = try await openOnFake(host)
        host.refuse = true
        host.end(0)
        let after = try await lines(ch) { ls in self.frames(ls).contains { $0["ended"] != nil } }
        let fs = frames(after)
        #expect(fs.filter { $0["reconnecting"] != nil }.count == 3, "one quiet line per try")
        #expect(fs.last?["ended"] == .bool(true))
        #expect(host.subscribed == 4 && s.chats.subscriptions == 0)
        // Try again: opening it again works once the host takes subscriptions.
        host.refuse = false
        s.receive(id, #"{"id":"t","type":"chat.open","key":"\#(key)"}"#)
        let again = try await lines(ch) { ls in self.reply(ls, "t") != nil && ls.contains { $0["page"] != nil } }
        #expect(reply(again, "t")?["ok"] == .bool(true))
        s.closed(id)
    }

    @Test func closingWhileWaitingStopsTheTries() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        let (s, ch, id, key) = try await openOnFake(host)
        s.chats.retryDelays = [0.3]
        host.end(0)
        _ = try await lines(ch) { ls in self.frames(ls).contains { $0["reconnecting"] != nil } }
        s.receive(id, #"{"id":"c","type":"chat.close","key":"\#(key)"}"#)
        _ = try await lines(ch, wait: 600_000_000)
        #expect(host.subscribed == 1 && s.chats.subscriptions == 0)
        s.closed(id)
    }

    @Test func stopKeepsTheChatOpenAndWorking() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"], working: true)]
        let (s, ch, id, key) = try await openOnFake(host)
        s.receive(id, #"{"id":"x","type":"chat.cancel","key":"\#(key)"}"#)
        _ = try await lines(ch) { ls in self.reply(ls, "x") != nil }
        host.emit(0, .batch(items: [], removed: [], fence: 2, queued: [], working: false))
        let after = try await lines(ch) { ls in self.frames(ls).contains { $0["working"] == .bool(false) } }
        #expect(!frames(after).contains { $0["ended"] != nil || $0["reconnecting"] != nil })
        s.receive(id, #"{"id":"y","type":"chat.send","key":"\#(key)","text":"again"}"#)
        let sent = try await lines(ch) { ls in self.reply(ls, "y") != nil }
        #expect(reply(sent, "y")?["ok"] == .bool(true) && host.cancels == 1 && s.chats.subscriptions == 1)
        s.closed(id)
    }
}

/// The open chat's suggested reply travels on its own stream: every frame carries the current one, until the host
/// clears or replaces it, a new turn starts, or the person sends.
extension ChatTests {
    @Test func theChatFrameCarriesTheSuggestion() async throws {
        let host = FakeChatHost()
        host.suggests = true
        host.firstSuggestion = SuggestionFrame(change: .set(id: "p1", text: "Ship it"), working: false)
        host.snapshots = [FakeChatHost.page(["m1"])]
        let (s, ch, id, key) = try await openOnFake(host)
        func next(_ f: ChatFrame, _ sf: SuggestionFrame = SuggestionFrame()) async throws -> WireValue {
            host.emit(0, f, suggestion: sf)
            let ls = try await lines(ch) { ls in self.frames(ls).contains { $0["items"] != nil } }
            return try #require(frames(ls).last { $0["items"] != nil })
        }
        let item = FakeChatHost.page(["m2"]).items
        var f = try await next(.batch(items: item, removed: [], fence: nil, queued: nil, working: nil))
        #expect(f["suggestion"]?["text"]?.string == "Ship it", "a frame that says nothing keeps it")
        f = try await next(.batch(items: item, removed: [], fence: nil, queued: nil, working: false),
                           SuggestionFrame(change: .set(id: "p2", text: "Merge it"), working: false))
        #expect(f["suggestion"]?["id"]?.string == "p2", "replaced")
        f = try await next(.batch(items: item, removed: [], fence: nil, queued: nil, working: true), SuggestionFrame(working: true))
        #expect(f["suggestion"] == .null, "a new turn: none, as null")
        f = try await next(.batch(items: item, removed: [], fence: nil, queued: nil, working: false),
                           SuggestionFrame(change: .set(id: "p3", text: "Open the PR"), working: false))
        #expect(f["suggestion"]?["id"]?.string == "p3")
        s.receive(id, #"{"id":"w","type":"chat.send","key":"\#(key)","text":"hi"}"#)
        _ = try await lines(ch) { ls in self.reply(ls, "w") != nil }
        f = try await next(.batch(items: item, removed: [], fence: nil, queued: nil, working: nil))
        #expect(f["suggestion"] == .null, "the person sent a message")
        f = try await next(.batch(items: item, removed: [], fence: nil, queued: nil, working: false),
                           SuggestionFrame(change: .set(id: "p4", text: "Yes"), working: false))
        #expect(f["suggestion"]?["id"]?.string == "p4")
        f = try await next(.batch(items: item, removed: [], fence: nil, queued: nil, working: nil), SuggestionFrame(change: .cleared))
        #expect(f["suggestion"] == .null, "the host cleared it")
        s.closed(id)
    }

    @Test func aStreamWithoutSuggestionsSaysNothingAboutThem() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        let (s, ch, id, _) = try await openOnFake(host)
        host.emit(0, .batch(items: FakeChatHost.page(["m2"]).items, removed: [], fence: nil, queued: nil, working: nil))
        let ls = try await lines(ch) { ls in self.frames(ls).contains { $0["items"] != nil } }
        let f = try #require(frames(ls).last { $0["items"] != nil })
        #expect(f["suggestion"] == nil, "absent: the browser falls back to the board card")
        s.closed(id)
    }
}

/// Declining with words, Continue after a usage limit, the host's automatic continue and the compaction under way.
extension ChatTests {
    static func limitPage() -> ChatPage {
        let items: [[String: Any]] = [
            DemoChat.item("u1", 1, 0, turn: nil, DemoChat.text("user", "Go")),
            DemoChat.item("t1", 2, 0, turn: nil, ["kind": "turn", "state": "completed", "outcome": "failure"]),
            DemoChat.item("l1", 3, 1000, turn: "t1", ["kind": "status", "text": "Limit.", "failure": ["kind": "usageLimitReached", "usageLimit": ["resetsAt": 5000]]]),
        ]
        return ChatPage(LinkJSON(["items": items, "fence": 1, "working": false]))
    }

    @Test func aDeclineCarriesItsWordsAndContinueItsTurn() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        let (s, ch, id, key) = try await openOnFake(host)
        // One at a time: each message runs in its own task, so sent together they may reach the host in any order.
        var r: [WireValue] = []
        for (rid, msg) in [("a", #""type":"chat.approve","itemId":"p1","rev":2,"optionId":"deny","feedback":"  Use the draft flag.\n""#),
                           ("b", #""type":"chat.approve","itemId":"p1","rev":2,"optionId":"allow","feedback":"   ""#),
                           ("c", #""type":"chat.send","text":"Continue","continuing":"t1""#), ("d", #""type":"chat.send","text":"Hi","behind":true"#),
                           ("e", #""type":"chat.send","text":"Not that branch","steer":true"#)] {
            s.receive(id, #"{"id":"\#(rid)","key":"\#(key)",\#(msg)}"#)
            r += try await lines(ch) { ls in self.reply(ls, rid) != nil }
        }
        #expect(["a", "b", "c", "d", "e"].allSatisfy { reply(r, $0)?["ok"] == .bool(true) })
        #expect(host.queue == [true, true, false], "a decline's words go into the running turn, not the queue")
        #expect(host.behind == [false, true, false], "only what was written while a turn ran says so")
        #expect(host.feedback == ["Use the draft flag.", nil], "the words trimmed; blank words are none")
        #expect(host.continuing == ["t1", nil, nil])
        s.closed(id)
    }

    @Test func theAutoContinueSwitchNeedsTheHostsCapability() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        host.refused = [ChatCapability.limitResume]
        let (s, ch, id, key) = try await openOnFake(host)
        s.receive(id, #"{"id":"off","type":"chat.autoContinue","key":"\#(key)","turnItemId":"t1","resetsAt":5000,"on":false}"#)
        s.receive(id, #"{"id":"on","type":"chat.autoContinue","key":"\#(key)","turnItemId":"t1","resetsAt":5000,"on":true}"#)
        let r = try await lines(ch) { ls in self.reply(ls, "off") != nil && self.reply(ls, "on") != nil }
        #expect(reply(r, "off")?["ok"] == .bool(true))
        #expect(reply(r, "on")?["error"]?["code"]?.string == "unsupported")
        #expect(host.autoContinue == [false])
        s.closed(id)
    }

    /// The computer's Orca turned the changed-files card off: the chat's options say so, and nothing otherwise.
    @Test func theOptionsSayTheChangedFilesCardIsOff() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["a"])]
        host.options = ChatOptions(LinkJSON([:]), permissionModes: false)
        let (s, ch, id, key) = try await openOnFake(host)
        s.receive(id, #"{"id":"o1","type":"chat.options","key":"\#(key)"}"#)
        let on = try await lines(ch) { self.reply($0, "o1") != nil }
        host.turnDiffs = false
        s.receive(id, #"{"id":"o2","type":"chat.options","key":"\#(key)"}"#)
        let off = try await lines(ch) { self.reply($0, "o2") != nil }
        #expect(reply(on, "o1")?["ok"] == .bool(true) && reply(on, "o1")?["result"]?["turnDiffs"] == nil)
        #expect(reply(off, "o2")?["result"]?["turnDiffs"] == .bool(false))
    }

    @Test func aModelOrEffortTheChatTookIsToldToTheHost() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        host.options = ChatOptions(LinkJSON(["current": ["model": "m-2"], "models": []]), permissionModes: false)
        let (s, ch, id, key) = try await openOnFake(host)
        var r: [WireValue] = []
        for (rid, k, v) in [("a", "model", "m-2"), ("b", "effort", "high"), ("c", "permissionMode", "plan")] {
            s.receive(id, #"{"id":"\#(rid)","type":"chat.setOption","key":"\#(key)","optionKey":"\#(k)","value":"\#(v)"}"#)
            r += try await lines(ch) { ls in self.reply(ls, rid) != nil }
        }
        #expect(["a", "b", "c"].allSatisfy { reply(r, $0)?["ok"] == .bool(true) })
        for _ in 0..<100 where host.picks.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        let agent = host.picks.first?.split(separator: " ").first.map(String.init) ?? ""
        #expect(!agent.isEmpty)
        #expect(host.picks == ["\(agent) m-2 model=m-2", "\(agent) m-2 effort=high"], "an effort goes under the chat's model; other options are not picks")

        // One the host could not save is said on the phone; one an older host can't keep is not.
        for (rid, code) in [("e", "method_not_found"), ("f", "internal_error")] {
            host.refusePick = code
            s.receive(id, #"{"id":"\#(rid)","type":"chat.setOption","key":"\#(key)","optionKey":"model","value":"m-2"}"#)
            for _ in 0..<100 where host.picks.count < (rid == "e" ? 3 : 4) { try await Task.sleep(for: .milliseconds(20)) }
        }
        let said = try await lines(ch) { ls in ls.contains { $0["pickLost"] == .bool(true) } }
        #expect(said.count { $0["pickLost"] == .bool(true) } == 1 && said.allSatisfy { $0["pickUnsure"] == nil })
        // No answer: it may have been saved, and the phone says just that.
        host.refusePick = "runtime_timeout"
        s.receive(id, #"{"id":"g","type":"chat.setOption","key":"\#(key)","optionKey":"model","value":"m-2"}"#)
        let unsure = try await lines(ch) { ls in ls.contains { $0["pickLost"] == .bool(true) } }
        #expect(unsure.contains { $0["pickUnsure"] == .bool(true) })
        host.refusePick = nil

        // A pick the chat refused is not told.
        host.refuseOption = "invalid"
        s.receive(id, #"{"id":"d","type":"chat.setOption","key":"\#(key)","optionKey":"model","value":"m-3"}"#)
        let refused = try await lines(ch) { ls in self.reply(ls, "d") != nil }
        #expect(reply(refused, "d")?["ok"] == .bool(false))
        try await Task.sleep(for: .milliseconds(100))
        #expect(host.picks.count == 5)
        s.closed(id)
    }

    @Test func aUsageLimitReadsTheHostsStatusStreamOnce() async throws {
        let host = FakeChatHost()
        host.snapshots = [Self.limitPage()]
        let (s, ch, id, key) = try await openOnFake(host)
        let sid = host.session
        #expect(host.feedsOpened == 1, "a limit in the first page opens the status stream")
        let summary: [String: Any] = ["sessionId": sid, "usageLimitContinue": ["turnItemId": "t1", "resetsAt": 5000, "state": "scheduled"]]
        host.pushLimits([ChatLimitChange("someone-else", nil), ChatLimitChange(sid, ChatLimit(summary: LinkJSON(summary)))])
        let got = try await lines(ch) { ls in self.frames(ls).contains { $0["limit"]?["state"] != nil } }
        let f = try #require(frames(got).first { $0["limit"]?["state"] != nil })
        #expect(f["key"]?.string == key && f["limit"]?["turnItemId"]?.string == "t1" && f["limit"]?["state"]?.string == "scheduled")
        // The same news again sends nothing; the chat opened again doesn't open a second stream.
        host.pushLimits([ChatLimitChange(sid, ChatLimit(summary: LinkJSON(summary)))])
        s.receive(id, #"{"id":"o2","type":"chat.open","key":"\#(key)"}"#)
        let again = try await lines(ch) { ls in self.reply(ls, "o2") != nil && self.frames(ls).contains { $0["page"] != nil } }
        #expect(host.feedsOpened == 1)
        #expect(frames(again).contains { $0["limit"]?["state"]?.string == "scheduled" }, "the reopened chat hears where its limit stands")
        s.closed(id)
    }

    @Test func noStatusStreamWithoutALimitOrTheCapability() async throws {
        let plain = FakeChatHost()
        plain.snapshots = [FakeChatHost.page(["m1"])]
        let (s1, _, id1, _) = try await openOnFake(plain)
        #expect(plain.feedsOpened == 0)
        s1.closed(id1)
        let old = FakeChatHost()
        old.snapshots = [Self.limitPage()]
        old.refused = [ChatCapability.limitContinue]
        let (s2, _, id2, _) = try await openOnFake(old)
        #expect(old.feedsOpened == 0)
        s2.closed(id2)
    }

    @Test func compactingGoesToTheBrowserWhenItChanges() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        let (s, ch, id, _) = try await openOnFake(host)
        host.emit(0, compacting: true)
        host.emit(0, compacting: true)
        host.emit(0, compacting: false)
        let got = try await lines(ch) { ls in self.frames(ls).contains { $0["compacting"] == .bool(false) } }
        #expect(frames(got).compactMap { $0["compacting"] } == [.bool(true), .bool(false)])
        s.closed(id)
    }

    @Test func aRetryGoesToTheBrowserWhenItChanges() async throws {
        let host = FakeChatHost()
        host.snapshots = [FakeChatHost.page(["m1"])]
        let (s, ch, id, _) = try await openOnFake(host)
        let busy = ChatRetry(kind: "server_error", attempt: 1, maxAttempts: 10)
        host.emit(0, compacting: false, retry: busy)
        host.emit(0, compacting: false, retry: busy)
        host.emit(0, compacting: false, retry: ChatRetry(kind: "server_error", attempt: 2, maxAttempts: 10))
        host.emit(0, compacting: false)
        let got = try await lines(ch) { ls in self.frames(ls).contains { $0["retry"] == .null } }
        let retries = frames(got).compactMap { $0["retry"] }
        // The first try, the second, then none; the repeated first try isn't sent.
        #expect(retries.count == 3 && retries[2] == .null)
        #expect(retries[0]["attempt"] == .int(1) && retries[1]["attempt"] == .int(2) && retries[1]["kind"] == .string("server_error"))
        s.closed(id)
    }
}
