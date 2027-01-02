import AgentBoardCore
import AgentBoardLink
import Foundation
import OrcaLink

// `--serve`: the phone's own chat view (docs/phone.md, "The chat"). A browser opens a card's structured chat with
// `chat.open {key}` (the card id); the engine subscribes on the chat's host over OrcaLink and forwards every frame as
// `chat.frame` until `chat.close` or the browser leaving. A stream the host ends meanwhile is opened again (a few tries,
// with the items it missed read from history); the browser hears `reconnecting`, and `ended` only when every try failed.
// Writes (`chat.send`, `chat.cancel`, …) go out with the mutation envelope OrcaLink builds. Files, visuals and images
// travel over HTTP (`Server`).

/// One frame of a chat stream: the transcript's part, what it says about the suggested reply (`SuggestionFrame`), and
/// whether the agent is compacting its context (`ChatActivity`; nil: unchanged) and the provider retry it waits on
/// (read only when `compacting` isn't nil), the newest turn's record and how far the journal goes (nil: not said).
public struct ChatEvent: Sendable {
    public var frame: ChatFrame
    public var suggestion: SuggestionFrame
    public var compacting: Bool?
    public var retry: ChatRetry?
    public var turn: ChatItem?
    public var cursor: ChatCursor?
    public init(_ frame: ChatFrame, suggestion: SuggestionFrame = SuggestionFrame(), compacting: Bool? = nil, retry: ChatRetry? = nil,
                turn: ChatItem? = nil, cursor: ChatCursor? = nil) {
        self.frame = frame; self.suggestion = suggestion; self.compacting = compacting; self.retry = retry; self.turn = turn; self.cursor = cursor
    }
}

/// One chat's news on the host's status stream: what it says of the chat's usage limit now (nil: nothing).
public struct ChatLimitChange: Sendable, Equatable {
    public var sessionId: String
    public var limit: ChatLimit?
    public init(_ sessionId: String, _ limit: ChatLimit?) { self.sessionId = sessionId; self.limit = limit }
}

/// One chat stream: parsed frames, and how to end it on the host. `suggestions`: the stream carries the chat's
/// suggested reply (the host offers them and the subscription asked).
public struct ChatStream: Sendable {
    public var events: AsyncThrowingStream<ChatEvent, Error>
    public var suggestions: Bool
    public var stop: @Sendable () async -> Void
    public init(events: AsyncThrowingStream<ChatEvent, Error>, suggestions: Bool, stop: @escaping @Sendable () async -> Void) {
        self.events = events; self.suggestions = suggestions; self.stop = stop
    }
    /// A stream without suggestions.
    public init(frames: AsyncThrowingStream<ChatFrame, Error>, stop: @escaping @Sendable () async -> Void) {
        let events = AsyncThrowingStream<ChatEvent, Error> { cont in
            let t = Task {
                do { for try await f in frames { cont.yield(ChatEvent(f)) }; cont.finish() } catch { cont.finish(throwing: error) }
            }
            cont.onTermination = { _ in t.cancel() }
        }
        self.init(events: events, suggestions: false, stop: stop)
    }
}

/// What the chat needs from a chat's host: OrcaLink's calls on a live connection, or the demo's invented chat.
public protocol ChatPort: AnyObject, Sendable {
    func supports(_ capability: String) -> Bool
    func chatStream(_ sessionId: String) -> ChatStream
    func chatHistory(_ sessionId: String, before cursor: ChatCursor, limit: Int) async throws -> ChatPage
    /// The newest `limit` items and the fence, without a stream (`agentSession.history` from the tail).
    func chatTail(_ sessionId: String, limit: Int) async throws -> ChatPage
    /// `continuing`: the usage-limited turn the message continues (the limit card's Continue). `operationId`: the host takes
    /// a message sent again under the same id only once (nil: a new one).
    func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String], queue: Bool, continuing: String?, operationId: String?) async throws -> ChatWrite
    /// `behindTurn`: a queued message written while a turn ran, which keeps its place in the queue if that turn fails first.
    func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String], queue: Bool, continuing: String?, operationId: String?,
                  behindTurn: Bool) async throws -> ChatWrite
    func chatCancel(_ sessionId: String, fence: Int64?) async throws -> ChatWrite
    func chatDeleteQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite
    func chatSendQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite
    /// Send all: the queue as one message (`liveTurnId`: the running turn it joins).
    func chatSendAllQueued(_ sessionId: String, fence: Int64?, revision: String, messageIds: [String], liveTurnId: String?) async throws -> ChatWrite
    /// `feedback`: the person's words sent with a decline (an approval that takes them).
    func chatApprove(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, optionId: String, feedback: String?) async throws -> ChatWrite
    func chatAnswer(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, answers: [ChatAnswer]) async throws -> ChatWrite
    func chatSetOption(_ sessionId: String, fence: Int64?, key: String, value: String) async throws -> ChatWrite
    /// Takes the chat back to before one of the person's messages; and whether the files can go too (nil), or why not.
    func chatRewind(_ sessionId: String, fence: Int64?, itemId: String, epoch: String, restoreFiles: Bool?) async throws -> ChatRewind
    func chatRewindCheckpoint(_ sessionId: String, itemId: String) async throws -> String?
    /// The person read the chat up to `cursor`: its host withdraws the alerts it sent for it.
    func chatRead(_ sessionId: String, upTo cursor: ChatCursor) async throws
    /// A `model` or `effort` pick the chat took, told to the host so a bot keeps it and new Codex chats start with it.
    func chatRememberPick(_ sessionId: String, agent: String, modelId: String, key: String, value: String) async throws
    /// The person's own Claude Code or Codex on the host: what it is too old for; and its update (nil: done, else what went wrong).
    func chatCli(worktree: String, agent: String) async throws -> ChatCli
    func chatCliUpdate(agent: String) async throws -> String?
    func chatItem(_ sessionId: String, itemId: String) async throws -> ChatItem
    func chatCommands(_ sessionId: String) async throws -> [ChatCommand]
    func chatOptions(_ sessionId: String) async throws -> ChatOptions
    /// Whether the host's Orca shows each turn's changed files (its own setting).
    func chatTurnDiffs() async -> Bool
    /// `/usage`: the chat's account and usage windows; `failed` when the host can't say.
    func chatAccountUsage(_ sessionId: String) async -> ChatUsage
    func chatUpload(_ sessionId: String, name: String, bytes: Data) async throws -> String
    func chatVisual(_ sessionId: String, file: String) async throws -> String?
    func chatVisualImage(_ sessionId: String, src: String, maxBytes: Int) async throws -> (data: Data, mime: String)?
    func chatAttachment(path: String) async throws -> (data: Data, mime: String)?
    /// An image the chat names on its host outside the attachment store (`files.readChatImage`).
    func chatHostImage(worktree: String, path: String) async throws -> (data: Data, mime: String)?
    func chatCreate(worktree: String, agent: String) async throws -> String
    func chatAgents() async throws -> [String]
    /// A path the chat cites, resolved on its host (`files.resolveTerminalPath`), and the reads of what it resolved to.
    func resolveChatPath(worktree: String, sessionId: String, pathText: String) async throws -> PathResolution
    func fileStat(_ source: FileSource) async throws -> FileStat
    func fileChunk(_ source: FileSource, offset: Int64, length: Int) async throws -> FileChunk
    /// Orca's `files.<method>` in a workspace, for a bot's app (BotHome.swift): its answer as it is.
    func hostFiles(_ method: String, _ params: LinkJSON) async throws -> LinkJSON
    /// `started`: the workers the chat's own `worker-start` calls printed, oldest first.
    func chatWorkers(_ sessionId: String, started: [ChatStart]) async throws -> [ChatWorker]
    /// Where a Dispatch runs, when this machine runs it (a worker another machine's chat sent here).
    func chatWorkerHome(_ dispatchId: String) async throws -> ChatWorkerHome?
    /// The host's status stream, as usage-limit news per chat (`agentSession.subscribeStatus`).
    func chatLimitFeed() -> AsyncThrowingStream<[ChatLimitChange], Error>
    /// Turns the host's automatic continue of a usage-limited turn off or back on.
    func chatLimitContinue(_ sessionId: String, turnItemId: String, resetsAt: Double, on: Bool) async throws
    /// `@`: the host's bots, one bot's chats, the workspace's paths, and how it and other hosts are paired (ChatMentions.swift).
    func chatMentionBots(timeout: TimeInterval) async throws -> [ChatMentionBot]
    var chatPeer: ChatPeer { get }
    func chatPairedServers(timeout: TimeInterval) async throws -> [ChatPairedServer]
    func chatMentionBotChats(botId: String, callerSessionId: String) async throws -> [ChatMentionChat]
    func chatMentionFiles(worktree: String, query: String, limit: Int) async throws -> [String]
}

extension ChatPort {
    public func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String], queue: Bool, continuing: String?, operationId: String?,
                         behindTurn: Bool) async throws -> ChatWrite {
        try await chatSend(sessionId, fence: fence, text: text, imagePaths: imagePaths, queue: queue, continuing: continuing, operationId: operationId)
    }
    /// A port without files is a computer that is away.
    public func hostFiles(_ method: String, _ params: LinkJSON) async throws -> LinkJSON { throw RPCError(code: "remote_runtime_unavailable", message: "No files here.") }
    /// A port without dispatches: the chat lists its workspace's child workspaces instead.
    public func chatWorkers(_ sessionId: String, started: [ChatStart]) async throws -> [ChatWorker] { throw RPCError(code: "method_not_found", message: "No workers here.") }
    public func chatWorkerHome(_ dispatchId: String) async throws -> ChatWorkerHome? { nil }
    public func chatTurnDiffs() async -> Bool { true }
    public func chatTail(_ sessionId: String, limit: Int) async throws -> ChatPage { throw RPCError(code: "method_not_found", message: "No history here.") }
    public func chatAccountUsage(_ sessionId: String) async -> ChatUsage { ChatUsage(LinkJSON(nil)) }
    public func chatLimitFeed() -> AsyncThrowingStream<[ChatLimitChange], Error> { AsyncThrowingStream { $0.finish() } }
    public func chatLimitContinue(_ sessionId: String, turnItemId: String, resetsAt: Double, on: Bool) async throws {
        throw RPCError(code: "method_not_found", message: "No automatic continue here.")
    }
    public func chatRememberPick(_ sessionId: String, agent: String, modelId: String, key: String, value: String) async throws {}
    public func chatCli(worktree: String, agent: String) async throws -> ChatCli { ChatCli() }
    public func chatCliUpdate(agent: String) async throws -> String? { throw RPCError(code: "method_not_found", message: "No updates here.") }
    public func chatRewind(_ sessionId: String, fence: Int64?, itemId: String, epoch: String, restoreFiles: Bool?) async throws -> ChatRewind {
        throw RPCError(code: "method_not_found", message: "No rewind here.")
    }
    public func chatRewindCheckpoint(_ sessionId: String, itemId: String) async throws -> String? { "unsupported" }
    public func chatRead(_ sessionId: String, upTo cursor: ChatCursor) async throws {}
    public func chatSendAllQueued(_ sessionId: String, fence: Int64?, revision: String, messageIds: [String], liveTurnId: String?) async throws -> ChatWrite {
        throw RPCError(code: "method_not_found", message: "No Send all here.")
    }
}

extension OrcaLinkConnection: ChatPort {
    public func hostFiles(_ method: String, _ params: LinkJSON) async throws -> LinkJSON { try await call("files.\(method)", params: params.raw, timeout: 20) }

    public func chatTail(_ sessionId: String, limit: Int) async throws -> ChatPage {
        ChatPage(try await call(ChatMethod.history, params: ["sessionId": sessionId, "direction": "tail", "limit": limit])["page"])
    }

    public func chatStream(_ sessionId: String) -> ChatStream {
        let sub = subscribeChat(sessionId, promptSuggestions: true, appends: true)
        let events = AsyncThrowingStream<ChatEvent, Error> { cont in
            let t = Task {
                do {
                    var appends = ChatAppends()
                    for try await frame in sub.events {
                        // Text that can't be put together ends the stream: the engine opens it again, whole.
                        guard let f = appends.whole(frame) else { throw RPCError(code: "text_append_gap", message: "The chat's live text skipped a part.") }
                        // A page without `activity` is a turn doing nothing special; a batch without it changes nothing.
                        let page = ["snapshot", "reset"].contains(f["type"].string)
                        cont.yield(ChatEvent(ChatFrame(f), suggestion: SuggestionFrame.parse(f), compacting: ChatActivity.compacting(f) ?? (page ? false : nil),
                                             retry: ChatActivity.retry(f), turn: ChatHead.turn(f), cursor: ChatHead.cursor(f)))
                    }
                    cont.finish()
                } catch { cont.finish(throwing: error) }
            }
            cont.onTermination = { _ in t.cancel() }
        }
        return ChatStream(events: events, suggestions: supports(HostCapability.promptSuggestions), stop: { [weak self] in
            sub.cancel()
            if let self, self.isOpen { await self.unsubscribeChat(sessionId, subscriptionId: sub.id) }
        })
    }

    /// The host can't end one status stream on its own (only the connection's end does), so the chat keeps this one
    /// for the connection's life.
    public func chatLimitFeed() -> AsyncThrowingStream<[ChatLimitChange], Error> {
        let sub = subscribeStatus()
        return AsyncThrowingStream { cont in
            let t = Task {
                do {
                    for try await f in sub.events {
                        let news = ChatLimit.changes(f).map { ChatLimitChange($0.sessionId, $0.limit) }
                        if !news.isEmpty { cont.yield(news) }
                    }
                    cont.finish()
                } catch { cont.finish(throwing: error) }
            }
            cont.onTermination = { _ in t.cancel(); sub.cancel() }
        }
    }
}

/// The structured session a card's chat runs: its pane key is `structured-agent-session-<id>:<tab>`. nil for a
/// terminal or a chat Orca did not start as structured.
public func structuredSessionId(_ a: BoardAgent) -> String? {
    guard a.kind == .chat, let pane = a.paneKey, pane.hasPrefix("structured-agent-session-") else { return nil }
    let rest = pane.dropFirst("structured-agent-session-".count)
    let id = String(rest.prefix { $0 != ":" })
    return id.isEmpty ? nil : id
}

/// The chat's header and its workspace's other chats.
public struct ChatHeader: Encodable, Equatable {
    var key: String
    var title: String
    var workspace: String
    var workspaceId: String
    var branch: String
    var machine: String
    var agent: String?
    var sessionRef: String?
    var mobile: MobileVM?
    var canMarkRead: Bool
    /// Nil for a chat the board has not read yet.
    var rename: RenameVM?
    var others: [ChatSibling]
    /// What the host offers: queued messages, attachments, full items, commands, options.
    var caps: [String]
    /// Its project and picture, for the Android app's share sheet (`AndroidCenter.about`).
    var about: [String: WireValue]?
}

public struct ChatSibling: Encodable, Equatable { var key: String; var title: String; var status: String; var structured: Bool }

/// A chat to open: where it runs and how the board names it.
public struct ChatTarget {
    public var port: ChatPort
    public var sessionId: String
    public var header: ChatHeader
    public var worktree: String
}

extension Engine {
    /// The chat behind `key`: a card id (`<workspace id>|<session>`) on the board, or a workspace id and a new chat's
    /// session id joined the same way (a chat created a moment ago, before the board read it).
    func chatTarget(_ key: String) async throws -> ChatTarget {
        let snap = inputs.snapshot
        var agent: BoardAgent?, ws: BoardWorkspace?, sid: String?
        if let (a, w) = findAgent(id: key, in: snap) {
            agent = a; ws = w
            sid = structuredSessionId(a)
            guard sid != nil else { throw IntentError("not_structured", L("This chat runs in a terminal: open it in Orca mobile.")) }
        } else if let bar = key.lastIndex(of: "|"), let w = snap.workspaces.first(where: { $0.id == key[..<bar] }) {
            ws = w; sid = String(key[key.index(after: bar)...])
        }
        guard let w = ws, let sessionId = sid, !sessionId.isEmpty else { throw IntentError.notFound(L("This chat is no longer on the board.")) }
        guard let port = await chatPort(host: w.host) else {
            throw IntentError("unavailable", L("%@ is not connected over OrcaLink: open the chat in Orca mobile.", w.host))
        }
        guard port.supports(ChatCapability.structured) else { throw IntentError("unsupported", L("This computer's Orca has no chats for paired devices.")) }
        let caps = [ChatCapability.queued, ChatCapability.queueBatch, ChatCapability.queueBatchLive, ChatCapability.attachments, ChatCapability.item, ChatCapability.commands,
                    ChatCapability.modelCatalog, ChatCapability.permissionModes, ChatCapability.accountUsage,
                    ChatCapability.limitCancel, ChatCapability.limitResume, ChatCapability.rewind, ChatCapability.rewindFiles, ChatCapability.attentionAck, ChatCapability.cliUpdate, ChatCapability.cliUpdateChat].filter(port.supports)
        let others = w.agents.filter { $0.kind == .chat }.sorted { $0.updatedAt > $1.updatedAt }.map {
            ChatSibling(key: $0.id, title: $0.title ?? L("Chat"), status: cardModel($0, w, snap, inputs.family, hidden: [], grouped: false,
                                                                                      title: $0.title, now: inputs.now).status.rawValue,
                        structured: structuredSessionId($0) != nil)
        }
        let header = ChatHeader(
            key: key, title: agent.flatMap { inputs.pendingTitles[$0.id]?.title ?? $0.title } ?? L("New chat"), workspace: w.isMain ? w.repo : "\(w.repo)/\(w.name)", workspaceId: w.id,
            branch: w.branch, machine: w.host, agent: agent?.agent, sessionRef: agent.flatMap(orcaSessionRef) ?? "\(ORCA_SESSION_PREFIX)\(sessionId)",
            mobile: ViewModels.mobile(w, agent, inputs), canMarkRead: agent.map { canMarkRead($0, w) } ?? false,
            rename: agent.map { ViewModels.rename($0, w, inputs) }, others: others, caps: caps,
            about: agent.map { _ in AndroidCenter.shown(key, inputs) })
        return ChatTarget(port: port, sessionId: sessionId, header: header, worktree: "id:\(w.worktreeId)")
    }

    /// Sends a message to a chat, queued while it is busy where its host can. `steer`: into the running turn instead.
    /// `behindTurn`: the person wrote it while a turn ran.
    func deliver(_ target: ChatTarget, _ key: String, _ text: String, images: [String] = [], fence: Int64?, continuing: String? = nil, steer: Bool = false,
                 behindTurn: Bool = false) async throws {
        switch try await target.port.chatSend(target.sessionId, fence: fence, text: text, imagePaths: images, queue: !steer && target.port.supports(ChatCapability.queued),
                                              continuing: continuing, operationId: nil, behindTurn: behindTurn) {
        case .accepted: break
        case .refused(let code, let message): throw IntentError(code, message)
        }
        if let ref = target.header.sessionRef { chatSent(ref) }
        onSent?(key)
    }

    /// The live chat port of the machine labelled `host`, or nil when its OrcaLink is not up.
    func chatPort(host: String) async -> ChatPort? {
        if let p = chatPortOverride { return p }
        if opts.demo { return DemoChat.shared }
        guard let links = opts.links, let st = links.status(label: host), st.phase == .connected, let l = links.link(st.key),
              let h = await l.handle, h.connection.isOpen else { return nil }
        return h.connection
    }

    /// Every machine whose OrcaLink is up, in the board's order.
    func chatPorts() async -> [(host: String, port: ChatPort)] {
        if chatPortOverride != nil { return chatPeersOverride }
        if opts.demo { return [("Build server", DemoChat.build)] }
        var out: [(host: String, port: ChatPort)] = []
        for st in opts.links?.all ?? [] { if let p = await chatPort(host: st.label) { out.append((st.label, p)) } }
        return out
    }
}

/// The browsers' open chats. A browser holds at most a few (the one on screen); each is one host subscription.
@MainActor
public final class ChatHub {
    struct Open {
        var target: ChatTarget
        var stream: ChatStream
        /// The stream's reader, or the wait before opening an ended stream again.
        var task: Task<Void, Never>
        var fence: Int64?
        /// Which stream this is: frames and ends of an older one are ignored.
        var gen: Int
        /// The item ids the browser has, so a stream opened again sends what it missed and nothing twice.
        var known: Set<String> = []
        /// The journal epoch those ids belong to (nil: an older saved copy, or a host that doesn't say).
        var epoch: String?
        /// Tries to open it again since the last stream that lived.
        var tries = 0
        /// The chat's suggested reply, as its stream last said (one entry, by session id).
        var suggestion = SuggestionBook()
        /// The workers last sent (`chat.frame {workers}`), and how they are read: the host's dispatches, else (an
        /// older host) the board's child workspaces.
        var workers: [SubagentVM]?
        var dispatches = true
        var readingWorkers = false
        /// Something changed while they were being read: read them again after.
        var rereadWorkers = false
        /// The worker dock's revision the stream last gave: a change reads the workers again.
        var dockRevision: String?
        /// The workers the chat's `worker-start` calls in its stream printed, oldest first: a new one reads the
        /// workers again (a worker sent to a paired server moves no dock revision).
        var starts: [ChatStart] = []
        /// Older history was read once for a `worker-start` step the first page lacked.
        var backfilled = false
        /// The agent is compacting its context, and the provider retry it waits on, as the stream last said.
        var compacting = false
        var retry: ChatRetry?
        /// The host's status stream's word on this chat's usage limit, as last sent; `limitSent` once sent at all.
        var limit: ChatLimit?
        var limitSent = false
        /// The newest turn's record as the stream last said, and as the browser last heard it.
        var turn: ChatItem?
        var turnSent: ChatItem?
        /// How far the journal went with the last frame.
        var cursor: ChatCursor?
    }

    /// One status stream per host connection (by its port), opened the first time an open chat shows a usage limit and
    /// kept while the connection lives: the host can't end one alone. `limits`: what it says, by session.
    struct LimitFeed {
        var task: Task<Void, Never>?
        var limits: [String: ChatLimit] = [:]
        /// The stream ended (a closed connection): opened again only for a later limit, a minute on at the soonest.
        var endedAt: Date?
    }
    var feeds: [ObjectIdentifier: LimitFeed] = [:]

    let engine: Engine
    /// Sends one line to browser `id`.
    let deliver: (Int, String) -> Void
    var open: [Int: [String: Open]] = [:]
    /// Where workers sent to a paired server run (`placed`), by Dispatch; and when a lookup last found nothing.
    var homes: [String: ChatWorkerHome] = [:]
    var homeMisses: [String: Date] = [:]
    /// The agent of each chat made here, by session id, for chats opened before the board lists them.
    var createdAgents: [String: String] = [:]
    static let maxOpen = 4
    /// The wait before each try to open an ended stream again; after the last, the browser hears `ended`.
    var retryDelays: [Double] = [1, 2, 4, 8]
    /// A stream that lived this long starts the tries over when it ends.
    var livedSeconds: Double = 30
    /// History pages read to join a stream opened again to what the browser has; past that it gets a fresh page.
    static let gapPages = 5
    /// At most this many ids of `chat.open {known}` are read.
    static let maxKnown = 1000
    /// History pages (of 100) read back for the chat's newest `worker-start` step when its first page has none.
    static let startPages = 3
    var gens = 0
    /// Files the chats cite: their tokens (`chat.files`, `/chat/file`).
    public let fileLinks = ChatFileLinks()

    public init(engine: Engine, deliver: @escaping (Int, String) -> Void) { self.engine = engine; self.deliver = deliver }

    public var subscriptions: Int { open.values.reduce(0) { $0 + $1.count } }

    /// One `chat.*` message from browser `client`; the reply goes back with the message's id.
    public func handle(_ client: Int, _ msg: WireValue) {
        guard let type = msg["type"]?.string else { return }
        let rid = msg["id"].flatMap { $0.string ?? $0.int.map(String.init) }
        Task { @MainActor in
            do { reply(client, rid, .success(try await run(client, type, msg))) } catch let e as IntentError { reply(client, rid, .failure(e)) } catch let e as RPCError {
                reply(client, rid, .failure(IntentError(e.code, e.message)))
            } catch {
                reply(client, rid, .failure(IntentError("failed", String(describing: error))))
            }
        }
    }

    func reply(_ client: Int, _ id: String?, _ r: Result<WireValue, IntentError>) {
        guard let id else { return }
        switch r {
        case .success(let v): deliver(client, Wire.line(["type": WireValue.string("reply"), "id": .string(id), "ok": .bool(true), "result": v]))
        case .failure(let e):
            log("chat: \(e.code)")
            deliver(client, Wire.line(["type": WireValue.string("reply"), "id": .string(id), "ok": .bool(false),
                                       "error": .object(["code": .string(e.code), "message": .string(e.message)])]))
        }
    }

    func run(_ client: Int, _ type: String, _ m: WireValue) async throws -> WireValue {
        if type == "chat.create" { return try await create(m) }
        if type == "chat.targets" { return targets() }
        let key = try Engine.str(m, "key")
        if type == "chat.open" { return try await openChat(client, key, known: Set((m["known"]?.strings ?? []).prefix(Self.maxKnown)), epoch: m["epoch"]?.string) }
        if type == "chat.close" { await close(client, key); return .object([:]) }
        if type == "chat.files" { return try await files(client, key, m) }
        // A message to a chat the browser has not open (the Inbox's reply): the fence from the chat's newest page.
        if type == "chat.send", open[client]?[key] == nil {
            let target = try await engine.chatTarget(key)
            let fence = try await target.port.chatTail(target.sessionId, limit: 1).fence
            return try await send(target, key, m, fence: fence)
        }
        // Every other message needs the chat open: its port and the fence it last saw.
        guard let o = open[client]?[key] else { throw IntentError.notFound(L("This chat is not open.")) }
        let port = o.target.port, sid = o.target.sessionId, fence = o.fence
        func write(_ w: ChatWrite) throws -> WireValue {
            switch w {
            case .accepted: return .object([:])
            case .refused(let code, let message): throw IntentError(code, message)
            }
        }
        // The other ways a message goes out: a queued one sent now, and the usage limit's "continue".
        if type == "chat.queue.send" || type == "chat.queue.sendAll" || (type == "chat.autoContinue" && m["on"]?.bool == true) {
            try Self.takesMessages(o.target)
        }
        switch type {
        case "chat.rewind", "chat.rewindCheck":
            try Self.takesMessages(o.target)
            let files = port.supports(ChatCapability.rewindFiles)
            guard port.supports(ChatCapability.rewind), files || type == "chat.rewind" else {
                throw IntentError("unsupported", L("This computer's Orca doesn't take this from paired devices."))
            }
            let item = try Engine.str(m, "itemId")
            if type == "chat.rewindCheck" { return .object(["reason": (try await port.chatRewindCheckpoint(sid, itemId: item)).map(WireValue.string) ?? .null]) }
            // The browser words the reason (lib.js `rewindWords`); a refusal is an answer here, not an error.
            return wire(try await port.chatRewind(sid, fence: fence, itemId: item, epoch: try Engine.str(m, "epoch"), restoreFiles: files ? m["restoreFiles"]?.bool : nil))
        case "chat.read":
            guard port.supports(ChatCapability.attentionAck), let cursor = o.cursor else { return .object([:]) }
            try await port.chatRead(sid, upTo: cursor)
            return .object([:])
        case "chat.older":
            guard let c = m["cursor"], let epoch = c["epoch"]?.string, let seq = c["sequence"]?.int else { throw IntentError.bad("cursor is missing.") }
            return wire(withMascots(try await port.chatHistory(sid, before: ChatCursor(epoch: epoch, sequence: Int64(seq)), limit: 40)))
        case "chat.send":
            let r = try await send(o.target, key, m, fence: fence)
            // The suggestion answered the turn before; the host's next frame says the same.
            open[client]?[key]?.suggestion.removeAll()
            return r
        case "chat.cancel": return try write(try await port.chatCancel(sid, fence: fence))
        case "chat.queue.send": return try write(try await port.chatSendQueued(sid, fence: fence, messageId: try Engine.str(m, "messageId")))
        case "chat.queue.sendAll":
            guard port.supports(ChatCapability.queueBatch) else { throw IntentError("unsupported", L("This computer's Orca doesn't take this from paired devices.")) }
            let ids = m["messageIds"]?.strings ?? []
            guard ids.count >= 2 else { throw IntentError.bad("messageIds needs two messages at least.") }
            let live = port.supports(ChatCapability.queueBatchLive) ? m["liveTurnId"]?.string : nil
            return try write(try await port.chatSendAllQueued(sid, fence: fence, revision: try Engine.str(m, "revision"), messageIds: ids, liveTurnId: live))
        case "chat.queue.delete": return try write(try await port.chatDeleteQueued(sid, fence: fence, messageId: try Engine.str(m, "messageId")))
        case "chat.approve":
            let words = m["feedback"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            return try write(try await port.chatApprove(sid, fence: fence, itemId: try Engine.str(m, "itemId"), revision: Int64(m["rev"]?.int ?? 1),
                                                         optionId: try Engine.str(m, "optionId"), feedback: words?.isEmpty == false ? words : nil))
        case "chat.autoContinue":
            let on = m["on"]?.bool ?? false
            guard port.supports(on ? ChatCapability.limitResume : ChatCapability.limitCancel) else {
                throw IntentError("unsupported", L("This computer's Orca doesn't take this from paired devices."))
            }
            guard let resetsAt = m["resetsAt"]?.double else { throw IntentError.bad("resetsAt is missing.") }
            try await port.chatLimitContinue(sid, turnItemId: try Engine.str(m, "turnItemId"), resetsAt: resetsAt, on: on)
            return .object([:])
        case "chat.answer":
            let answers = (m["answers"]?.array ?? []).compactMap { a -> ChatAnswer? in
                guard let q = a["questionId"]?.string else { return nil }
                return ChatAnswer(questionId: q, optionIds: a["optionIds"]?.strings ?? [], other: a["other"]?.string)
            }
            guard !answers.isEmpty else { throw IntentError.bad(L("Pick an answer first.")) }
            return try write(try await port.chatAnswer(sid, fence: fence, itemId: try Engine.str(m, "itemId"), revision: Int64(m["rev"]?.int ?? 1), answers: answers))
        case "chat.setOption":
            let optionKey = try Engine.str(m, "optionKey"), value = try Engine.str(m, "value")
            let w = try await port.chatSetOption(sid, fence: fence, key: optionKey, value: value)
            if case .accepted = w, let agent = o.target.header.agent ?? createdAgents[sid] {
                Task { @MainActor [weak self] in
                    guard let lost = await Self.rememberPick(port, sid, agent: agent, key: optionKey, value: value) else { return }
                    var out = FrameOut(key: key)
                    out.pickLost = true
                    out.pickUnsure = lost == .unsure ? true : nil
                    if self?.open[client]?[key] != nil { self?.deliver(client, Wire.line(out)) }
                }
            }
            return try write(w)
        case "chat.item": return wire(withMascots([try await port.chatItem(sid, itemId: try Engine.str(m, "itemId"))])[0])
        case "chat.commands": return wire(try await port.chatCommands(sid))
        case "chat.options":
            async let diffs = port.chatTurnDiffs()
            var options = try await port.chatOptions(sid)
            options.turnDiffs = await diffs ? nil : false
            return wire(options)
        case "chat.mentions": return await mentions(o.target)
        case "chat.mentionPeers": return await mentionPeers(o.target)
        case "chat.mentionChats": return try await mentionChats(o.target, botId: try Engine.str(m, "botId"))
        case "chat.mentionFiles": return try await mentionFiles(o.target, query: m["query"]?.string ?? "")
        case "chat.cli", "chat.cliUpdate":
            guard port.supports(ChatCapability.cliUpdate), let agent = o.target.header.agent ?? createdAgents[sid], ["claude", "codex"].contains(agent) else {
                throw IntentError("unsupported", L("This computer's Orca doesn't take this from paired devices."))
            }
            if type == "chat.cli" { return wire(try await port.chatCli(worktree: o.target.worktree, agent: agent)) }
            return .object(try await port.chatCliUpdate(agent: agent).map { ["output": .string($0)] } ?? [:])
        case "chat.usage":
            // Older hosts report `accountUsage` in options but refuse the call from a paired device.
            guard port.supports(ChatCapability.accountUsage) else { throw IntentError("unsupported", L("This computer's Orca doesn't show this chat's usage to paired devices.")) }
            return wire(await port.chatAccountUsage(sid))
        default: throw IntentError("unknown_intent", "Unknown chat message \(type).")
        }
    }

    /// Refuses a message to a group member's chat (`isGroupMember`), in the chat view's words.
    static func takesMessages(_ target: ChatTarget) throws {
        guard !isGroupMember(target.header.sessionRef) else { throw IntentError("group_member", L("Send messages in the group chat.")) }
    }

    /// `chat.send {text, images, files}` to the chat behind `key`. `steer`: the words of a decline, for the turn it answers.
    func send(_ target: ChatTarget, _ key: String, _ m: WireValue, fence: Int64?) async throws -> WireValue {
        try Self.takesMessages(target)
        var text = m["text"]?.string ?? ""
        let files = m["files"]?.strings ?? []
        if !files.isEmpty { text = (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : text + "\n") + files.map(fileReference).joined(separator: " ") }
        let images = m["images"]?.strings ?? []
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty else { throw IntentError.bad(L("Nothing to send.")) }
        let continuing = m["continuing"]?.string
        try await engine.deliver(target, key, text, images: images, fence: fence, continuing: continuing?.isEmpty == false ? continuing : nil,
                                 steer: m["steer"]?.bool == true, behindTurn: m["behind"]?.bool == true)
        return .object([:])
    }

    /// `known`: the item ids the browser already shows (its saved copy of the chat, or what it had before the
    /// connection dropped), of the journal's `epoch`. The first page then joins them as a reconnect does, with the history
    /// in between.
    func openChat(_ client: Int, _ key: String, known: Set<String> = [], epoch: String? = nil) async throws -> WireValue {
        let target = try await engine.chatTarget(key)
        await close(client, key)
        if let extra = open[client], extra.count >= Self.maxOpen, let oldest = extra.keys.sorted().first { await close(client, oldest) }
        var o = attach(client, key, target, resumed: !known.isEmpty)
        o.known = known
        o.epoch = epoch
        open[client, default: [:]][key] = o
        log("chat: browser \(client) opened a chat (\(subscriptions) open)")
        refreshWorkers(client, key)
        return wire(target.header)
    }

    /// Subscribes and reads the stream into the browser. `resumed`: its first page joins what the browser has.
    func attach(_ client: Int, _ key: String, _ target: ChatTarget, resumed: Bool) -> Open {
        gens += 1
        let gen = gens
        let stream = target.port.chatStream(target.sessionId)
        let lived = livedSeconds
        let task = Task { @MainActor [weak self] in
            let start = Date()
            var cause = "the host closed it"
            var first = resumed
            do {
                for try await e in stream.events {
                    let f = e.frame
                    self?.suggest(client, key, gen, e.suggestion)
                    self?.noteHead(client, key, gen, e)
                    if case .end = f { cause = "the host's end frame"; continue }
                    if first, case .page(let p) = f { first = false; await self?.resume(client, key, gen, p) } else { self?.forward(client, key, gen, f) }
                    // After the frame's items, so a chat's page comes first.
                    if let c = e.compacting { self?.noteActivity(client, key, gen, c, e.retry) }
                }
            } catch {
                cause = Self.describe(error)
            }
            if Task.isCancelled { return }
            self?.ended(client, key, gen, cause, lived: Date().timeIntervalSince(start) >= lived)
        }
        return Open(target: target, stream: stream, task: task, fence: nil, gen: gen)
    }

    /// What a frame says about the chat's suggestion: kept for the browser (every frame carries the current one) and
    /// told to the board, whose own reader may no longer follow this chat.
    func suggest(_ client: Int, _ key: String, _ gen: Int, _ p: SuggestionFrame) {
        guard let o = open[client]?[key], o.gen == gen, o.stream.suggestions, p.change != .unchanged || p.working != nil else { return }
        open[client]?[key]?.suggestion.apply(o.target.sessionId, p.change, working: p.working, now: Int64(Date().timeIntervalSince1970 * 1000))
        if let ref = o.target.header.sessionRef { engine.chatSuggestion(ref, p.change, working: p.working) }
    }

    /// The newest turn and the journal's position, kept before the frame that says them goes out (`forward` sends the turn with it).
    func noteHead(_ client: Int, _ key: String, _ gen: Int, _ e: ChatEvent) {
        guard open[client]?[key]?.gen == gen else { return }
        if let t = e.turn { open[client]?[key]?.turn = t }
        if let c = e.cursor { open[client]?[key]?.cursor = c }
    }

    func forward(_ client: Int, _ key: String, _ gen: Int, _ f: ChatFrame, whole: Bool = false) {
        guard let o = open[client]?[key], o.gen == gen else { return }
        let sugg: SuggestionOut? = o.stream.suggestions ? SuggestionOut(o.suggestion.suggestion(o.target.sessionId)) : nil
        switch f {
        case .page(let p):
            if let fence = p.fence { open[client]?[key]?.fence = fence }
            open[client]?[key]?.known = Set(p.items.map(\.id))
            open[client]?[key]?.epoch = p.epoch
            var page = withMascots(p)
            page.tasks = nil // they go beside the page
            var out = FrameOut(key: key, page: page, tasks: backgroundTasks(client, key, p.tasks), finished: p.tasks.flatMap { $0.finished.isEmpty ? nil : $0.finished }, suggestion: sugg)
            out.compacting = o.compacting
            out.retry = RetryOut(o.retry)
            if o.limitSent { out.limit = LimitOut(o.limit) }
            out.turn = o.turn
            open[client]?[key]?.turnSent = o.turn
            deliver(client, Wire.line(out))
            noteStarts(client, key, p.items)
            backfillStarts(client, key, p)
            watchLimits(client, key, p.items)
        case .batch(let items, let removed, let fence, let queued, let working, let tasks):
            if let fence { open[client]?[key]?.fence = fence }
            open[client]?[key]?.known.formUnion(items.map(\.id))
            open[client]?[key]?.known.subtract(removed)
            var out = FrameOut(key: key, items: withMascots(items), removed: removed.isEmpty ? nil : removed, whole: whole ? true : nil, epoch: whole ? open[client]?[key]?.epoch : nil, queued: queued,
                               working: working, tasks: backgroundTasks(client, key, tasks), finished: tasks.flatMap { $0.finished.isEmpty ? nil : $0.finished }, suggestion: sugg)
            if whole || o.turn != o.turnSent { out.turn = o.turn; open[client]?[key]?.turnSent = o.turn }
            deliver(client, Wire.line(out))
            noteStarts(client, key, items)
            watchLimits(client, key, items)
        case .end: break
        case .other: break
        }
    }

    /// A stream opened again: its first page, plus the history between it and the newest item the browser has, goes
    /// out as one batch (the browser merges items by id, so none shows twice). When history doesn't reach what the
    /// browser has within `gapPages`, or the chat was rewound into a new epoch meanwhile, the page goes out whole and the
    /// browser starts over from it. The batch is `whole`: rows the browser has past its first item that aren't in it are
    /// gone (a rewind after a `/clear` keeps the epoch).
    func resume(_ client: Int, _ key: String, _ gen: Int, _ page: ChatPage) async {
        guard let o = open[client]?[key], o.gen == gen else { return }
        var items = page.items, cursor = page.oldest, more = page.hasOlder, pages = 0
        let rewound = o.epoch != nil && page.epoch != nil && o.epoch != page.epoch
        var joined = !rewound && (o.known.isEmpty || items.contains { o.known.contains($0.id) })
        while !joined, !rewound, more, let c = cursor, pages < Self.gapPages {
            guard let older = try? await o.target.port.chatHistory(o.target.sessionId, before: c, limit: 40) else { break }
            pages += 1
            items = older.items + items
            cursor = older.oldest
            more = older.hasOlder
            joined = older.items.contains { o.known.contains($0.id) }
        }
        guard open[client]?[key]?.gen == gen else { return }
        let sid = o.target.sessionId.prefix(8)
        if joined {
            let missed = items.filter { !o.known.contains($0.id) }.count
            open[client]?[key]?.epoch = page.epoch
            forward(client, key, gen, .batch(items: items, removed: [], fence: page.fence, queued: page.queued, working: page.working, tasks: page.tasks), whole: true)
            log("chat: \(sid)'s stream is open again; \(missed) missed item(s)\(pages > 0 ? " from \(pages) history page(s)" : "")")
        } else {
            forward(client, key, gen, .page(page))
            log("chat: \(sid)'s stream is open again; \(rewound ? "rewound meanwhile" : "too far behind"), the browser starts from the latest page")
        }
    }

    /// The stream ended without the browser closing it: open it again after `retryDelays`, or tell the browser.
    func ended(_ client: Int, _ key: String, _ gen: Int, _ cause: String, lived: Bool) {
        guard var o = open[client]?[key], o.gen == gen else { return }
        let sid = o.target.sessionId.prefix(8)
        if lived { o.tries = 0 }
        guard o.tries < retryDelays.count else {
            open[client]?[key] = nil
            deliver(client, Wire.line(FrameOut(key: key, ended: true)))
            log("chat: a chat's stream ended (\(cause), \(sid)); gave up after \(o.tries) tries")
            return
        }
        let delay = retryDelays[o.tries]
        o.tries += 1
        log("chat: a chat's stream ended (\(cause), \(sid)); opening it again in \(delay) s (try \(o.tries) of \(retryDelays.count))")
        deliver(client, Wire.line(FrameOut(key: key, reconnecting: true)))
        let old = o.stream
        o.task = Task { @MainActor [weak self] in
            await old.stop() // only this stream: another reader of the chat keeps its own
            try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
            guard let self, !Task.isCancelled, self.open[client]?[key]?.gen == gen else { return }
            do {
                let target = try await self.engine.chatTarget(key)
                guard let cur = self.open[client]?[key], cur.gen == gen else { return }
                var n = self.attach(client, key, target, resumed: true)
                n.fence = cur.fence
                n.known = cur.known
                n.epoch = cur.epoch
                n.tries = cur.tries
                n.suggestion = cur.suggestion
                n.workers = cur.workers
                n.dispatches = cur.dispatches
                n.dockRevision = cur.dockRevision
                n.starts = cur.starts
                n.compacting = cur.compacting
                n.retry = cur.retry
                n.limit = cur.limit
                n.limitSent = cur.limitSent
                self.open[client]?[key] = n
            } catch {
                self.ended(client, key, gen, "can't open it again: \(Self.describe(error))", lived: false)
            }
        }
        open[client]?[key] = o
    }

    // MARK: Compaction and usage limits

    /// The stream says what the agent is doing (compacting its context, waiting on a provider retry): the browser hears
    /// it when it changed.
    func noteActivity(_ client: Int, _ key: String, _ gen: Int, _ on: Bool, _ retry: ChatRetry?) {
        guard let o = open[client]?[key], o.gen == gen, o.compacting != on || o.retry != retry else { return }
        open[client]?[key]?.compacting = on
        open[client]?[key]?.retry = retry
        var out = FrameOut(key: key)
        out.compacting = on
        out.retry = RetryOut(retry)
        deliver(client, Wire.line(out))
    }

    /// A usage limit in these items, on a host that continues such chats by itself: its status stream says how, so it
    /// is opened (once per connection) and what it says of this chat goes to the browser.
    func watchLimits(_ client: Int, _ key: String, _ items: [ChatItem]) {
        guard let o = open[client]?[key], items.contains(where: { $0.limit != nil }), o.target.port.supports(ChatCapability.limitContinue) else { return }
        let port = o.target.port, id = ObjectIdentifier(port)
        if let f = feeds[id] {
            if f.task != nil { return sendLimit(client, key, f.limits[o.target.sessionId]) }
            if let ended = f.endedAt, ended.timeIntervalSinceNow > -60 { return }
        }
        log("chat: reading the host's status stream for usage limits")
        let stream = port.chatLimitFeed()
        feeds[id] = LimitFeed(task: Task { @MainActor [weak self] in
            do { for try await news in stream { self?.limitNews(id, news) } } catch {}
            self?.feeds[id]?.task = nil
            self?.feeds[id]?.endedAt = Date()
        })
    }

    /// The status stream's news: kept, and sent to each open chat it names on that host.
    func limitNews(_ id: ObjectIdentifier, _ news: [ChatLimitChange]) {
        for n in news { feeds[id]?.limits[n.sessionId] = n.limit }
        for (client, chats) in open {
            for (key, o) in chats where ObjectIdentifier(o.target.port) == id {
                if let n = news.last(where: { $0.sessionId == o.target.sessionId }) { sendLimit(client, key, n.limit) }
            }
        }
    }

    func sendLimit(_ client: Int, _ key: String, _ limit: ChatLimit?) {
        guard let o = open[client]?[key], !o.limitSent || o.limit != limit else { return }
        open[client]?[key]?.limit = limit
        open[client]?[key]?.limitSent = true
        var out = FrameOut(key: key)
        out.limit = LimitOut(limit)
        deliver(client, Wire.line(out))
    }

    // MARK: Subagents

    /// The roster's live tasks for the browser, every kind (nil: unchanged). A new worker-dock revision reads the workers
    /// again.
    func backgroundTasks(_ client: Int, _ key: String, _ t: ChatTasks?) -> [ChatTask]? {
        guard let t else { return nil }
        if let r = t.dockRevision, r != open[client]?[key]?.dockRevision {
            let first = open[client]?[key]?.dockRevision == nil
            open[client]?[key]?.dockRevision = r
            if !first { refreshWorkers(client, key) }
        }
        return t.tasks
    }

    /// Workers the chat started in these items that it hadn't: kept, and the workers read again. `older`: the items
    /// come from before every start it has.
    func noteStarts(_ client: Int, _ key: String, _ items: [ChatItem], older: Bool = false) {
        guard let o = open[client]?[key] else { return }
        let new = items.compactMap(\.workerStart).filter { s in !o.starts.contains { $0.dispatchId == s.dispatchId } }
        guard !new.isEmpty else { return }
        open[client]?[key]?.starts = Array((older ? new + o.starts : o.starts + new).suffix(20))
        if o.readingWorkers { open[client]?[key]?.rereadWorkers = true } else { refreshWorkers(client, key) }
    }

    /// The stream's first page has no `worker-start` step: up to `startPages` older pages are read, once, for the newest.
    func backfillStarts(_ client: Int, _ key: String, _ page: ChatPage) {
        guard let o = open[client]?[key], o.starts.isEmpty, !o.backfilled, page.hasOlder, var cursor = page.oldest else { return }
        open[client]?[key]?.backfilled = true
        Task { @MainActor [weak self] in
            for _ in 0..<Self.startPages {
                guard let older = try? await o.target.port.chatHistory(o.target.sessionId, before: cursor, limit: 100) else { return }
                if older.items.contains(where: { $0.workerStart != nil }) { self?.noteStarts(client, key, older.items, older: true); return }
                guard older.hasOlder, let c = older.oldest else { return }
                cursor = c
            }
        }
    }

    /// A new board: every open chat's workers again (their states, and the cards they open), at the board's pace.
    public func boardChanged() {
        for (client, chats) in open { for key in chats.keys { refreshWorkers(client, key) } }
    }

    /// Reads the chat's workers (its dispatches on the host, else the board's child workspaces) and sends them when
    /// they changed. One read at a time per chat.
    func refreshWorkers(_ client: Int, _ key: String) {
        guard let o = open[client]?[key], !o.readingWorkers else { return }
        let inputs = engine.inputs, snap = inputs.snapshot, h = o.target.header
        let opens = { (w: BoardWorkspace) in ViewModels.linked(w, inputs) }
        guard o.dispatches else {
            sendWorkers(client, key, subagentChildren(chatKey: key, workspaceId: h.workspaceId, inputs.family, opens: opens))
            return
        }
        open[client]?[key]?.readingWorkers = true
        Task { @MainActor [weak self] in
            var list: [SubagentVM]?
            do {
                let workers = try await o.target.port.chatWorkers(o.target.sessionId, started: o.starts)
                list = subagentWorkers(await self?.placed(workers, chatHost: h.machine, snap) ?? workers, host: h.machine, snap, opens: opens)
            } catch where workersUnsupported(error) {
                self?.open[client]?[key]?.dispatches = false
                log("chat: no orchestration.sessionWorkers on this host (\(Self.describe(error))); listing child workspaces")
                list = subagentChildren(chatKey: key, workspaceId: h.workspaceId, inputs.family, opens: opens)
            } catch {
                log("chat: workers not read (\(Self.describe(error)))")
            }
            guard let self, self.open[client]?[key] != nil else { return }
            self.open[client]?[key]?.readingWorkers = false
            if let list { self.sendWorkers(client, key, list) }
            if self.open[client]?[key]?.rereadWorkers == true {
                self.open[client]?[key]?.rereadWorkers = false
                self.refreshWorkers(client, key)
            }
        }
    }

    /// Workers the chat's host sent to a paired server come without a worktree or a chat: each is asked once of the
    /// board's other machines (`chatWorkerHome`), and a machine that doesn't run it is asked again after a minute.
    func placed(_ workers: [ChatWorker], chatHost: String, _ snap: BoardSnapshot) async -> [ChatWorker] {
        var out = workers
        for (i, w) in workers.enumerated() where w.host == "remote" && w.running && w.worktreeId == nil && w.chatSessionId == nil {
            if homes[w.dispatchId] == nil, (homeMisses[w.dispatchId] ?? .distantPast).timeIntervalSinceNow < -60 {
                for host in Set(snap.workspaces.map(\.host)).subtracting([chatHost]).sorted() {
                    guard let port = await engine.chatPort(host: host), let home = try? await port.chatWorkerHome(w.dispatchId) else { continue }
                    homes[w.dispatchId] = home
                    break
                }
                if homes[w.dispatchId] == nil { homeMisses[w.dispatchId] = Date() }
            }
            guard let home = homes[w.dispatchId] else { continue }
            out[i].worktreeId = home.worktreeId
            out[i].chatSessionId = home.chatSessionId
            out[i].agent = out[i].agent ?? home.agent
        }
        return out
    }

    func sendWorkers(_ client: Int, _ key: String, _ list: [SubagentVM]) {
        guard let o = open[client]?[key], o.workers != list else { return }
        open[client]?[key]?.workers = list
        if o.workers == nil && list.isEmpty { return } // nothing to clear
        deliver(client, Wire.line(FrameOut(key: key, workers: list)))
    }

    /// Why a stream ended, for the log: an error's code, never its text's details.
    static func describe(_ e: Error) -> String {
        if let r = e as? RPCError { return "error \(r.code)" }
        if let i = e as? IntentError { return "error \(i.code)" }
        return String(String(describing: e).prefix(80))
    }

    public func close(_ client: Int, _ key: String) async {
        guard let o = open[client]?.removeValue(forKey: key) else { return }
        o.task.cancel()
        await o.stream.stop()
    }

    /// The browser left: every chat it held ends on its host.
    public func closeAll(_ client: Int) {
        guard let chats = open.removeValue(forKey: client), !chats.isEmpty else { return }
        for o in chats.values { o.task.cancel(); Task { await o.stream.stop() } }
        log("chat: browser \(client) left; \(chats.count) chat(s) closed")
    }

    /// Tells the host a `model`, `effort` or `ultracode` pick, as Orca's phone does after the chat took it; the last two go under the
    /// chat's current model. Never in the way: a host that can't keep it, or a chat that can't say its model, changes nothing.
    /// What to say when it isn't known to be saved: the host could not (`failed`), or its answer never came (`unsure`).
    enum PickLost { case failed, unsure }
    static func rememberPick(_ port: ChatPort, _ sid: String, agent: String, key: String, value: String) async -> PickLost? {
        guard ["model", "effort", "ultracode"].contains(key) else { return nil }
        let model: String?
        if key == "model" { model = value } else { model = try? await port.chatOptions(sid).model }
        guard let model, !model.isEmpty else { return nil }
        do { try await port.chatRememberPick(sid, agent: agent, modelId: model, key: key, value: value) } catch let e as RPCError {
            if ["invalid_argument", "method_not_found", "forbidden"].contains(e.code) { return nil }
            return ["runtime_timeout", "remote_runtime_unavailable", "invalid_runtime_response"].contains(e.code) ? .unsure : .failed
        } catch { return .failed }
        return nil
    }

    /// A new chat in a workspace (`agent` defaults to the host's first, usually Claude). Returns its key.
    func create(_ m: WireValue) async throws -> WireValue {
        let wid = try Engine.str(m, "workspaceId")
        guard let w = engine.inputs.snapshot.workspaces.first(where: { $0.id == wid }) else { throw IntentError.notFound(L("No workspace with this id on the board.")) }
        guard let port = await engine.chatPort(host: w.host), port.supports(ChatCapability.structured) else {
            throw IntentError("unavailable", L("%@ is not connected over OrcaLink: open the chat in Orca mobile.", w.host))
        }
        var agent = m["agent"]?.string ?? ""
        if agent.isEmpty { agent = (try? await port.chatAgents())?.first { $0 == "claude" } ?? "claude" }
        let sid = try await port.chatCreate(worktree: "id:\(w.worktreeId)", agent: agent)
        if createdAgents.count >= 64 { createdAgents.removeAll() }
        createdAgents[sid] = agent
        Task { await engine.refresh() }
        return .object(["key": .string("\(w.id)|\(sid)")])
    }
}

/// A file the agent reads by path, as Orca's composer writes it (`@path`, quoted when it has spaces).
func fileReference(_ path: String) -> String {
    if path.rangeOfCharacter(from: .whitespaces) == nil, !path.contains("@"), !path.hasPrefix("\""), !path.hasPrefix("'") { return "@\(path)" }
    return path.contains("\"") ? "@'\(path)'" : "@\"\(path)\""
}

/// One `chat.frame` line: a whole page (`page`), or a batch (items, removals, the queue, working), `reconnecting`, or
/// the end. `suggestion`: on a page or batch of a stream that carries them, the chat's current suggested reply (`null`
/// for none); absent when the host doesn't send them in the chat's stream.
struct FrameOut: Encodable {
    var type = "chat.frame"
    var key: String
    var page: ChatPage?
    var items: [ChatItem]?
    var removed: [String]?
    /// `items` is everything from its first one on: later rows the browser has that aren't in it are gone.
    var whole: Bool?
    /// The journal's epoch, on a `whole` batch (a page has its own).
    var epoch: String?
    var queued: [ChatQueued]?
    var working: Bool?
    /// The stream ended and is being opened again.
    var reconnecting: Bool?
    var ended: Bool?
    /// The in-session subagents now (the stream's roster); nil when unchanged.
    var tasks: [ChatTask]?
    /// With `tasks`: the subagents and workflows that finished; absent when there are none.
    var finished: [ChatTask]?
    /// The chat's workers now (`SubagentVM`); nil when unchanged.
    var workers: [SubagentVM]?
    var suggestion: SuggestionOut?
    /// The agent is compacting its context; nil when unchanged.
    var compacting: Bool?
    /// The provider retry the agent waits on (`null` for none); absent when unchanged.
    var retry: RetryOut?
    /// The host's word on the chat's usage limit (`null` for none); absent when unchanged.
    var limit: LimitOut?
    /// The newest turn's record, which the browser may have no item for (it is on an older page); absent when unchanged.
    var turn: ChatItem?
    /// A model or effort the chat took could not be saved for new chats.
    var pickLost: Bool?
    /// With `pickLost`: the host never answered, so it may have saved it.
    var pickUnsure: Bool?

    enum CodingKeys: String, CodingKey { case pickLost, pickUnsure, type, key, page, items, removed, whole, epoch, queued, working, reconnecting, ended, tasks, finished, workers, suggestion, compacting, retry, limit, turn }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(key, forKey: .key)
        try c.encodeIfPresent(page, forKey: .page)
        try c.encodeIfPresent(items, forKey: .items)
        try c.encodeIfPresent(removed, forKey: .removed)
        try c.encodeIfPresent(whole, forKey: .whole)
        try c.encodeIfPresent(epoch, forKey: .epoch)
        try c.encodeIfPresent(queued, forKey: .queued)
        try c.encodeIfPresent(working, forKey: .working)
        try c.encodeIfPresent(reconnecting, forKey: .reconnecting)
        try c.encodeIfPresent(ended, forKey: .ended)
        try c.encodeIfPresent(tasks, forKey: .tasks)
        try c.encodeIfPresent(finished, forKey: .finished)
        try c.encodeIfPresent(workers, forKey: .workers)
        if let s = suggestion { if let v = s.value { try c.encode(v, forKey: .suggestion) } else { try c.encodeNil(forKey: .suggestion) } }
        try c.encodeIfPresent(compacting, forKey: .compacting)
        if let r = retry { if let v = r.value { try c.encode(v, forKey: .retry) } else { try c.encodeNil(forKey: .retry) } }
        try c.encodeIfPresent(turn, forKey: .turn)
        try c.encodeIfPresent(pickLost, forKey: .pickLost)
        try c.encodeIfPresent(pickUnsure, forKey: .pickUnsure)
        if let l = limit { if let v = l.value { try c.encode(v, forKey: .limit) } else { try c.encodeNil(forKey: .limit) } }
    }
}

/// The provider retry on a frame: `ChatRetry`, or none (`null` on the wire).
struct RetryOut: Equatable {
    var value: ChatRetry?
    init(_ r: ChatRetry?) { value = r }
}

/// The chat's usage-limit news on a frame: `ChatLimit`, or none (`null` on the wire).
struct LimitOut: Equatable {
    var value: ChatLimit?
    init(_ l: ChatLimit?) { value = l }
}

/// The chat's suggestion on a frame: `{id, text}`, or none (`null` on the wire).
struct SuggestionOut: Equatable {
    struct Value: Encodable, Equatable { var id: String; var text: String }
    var value: Value?
    init(_ s: PromptSuggestion?) { value = s.map { Value(id: $0.id, text: $0.text) } }
}

func wire<T: Encodable>(_ v: T) -> WireValue { (try? Wire.encoder.encode(v)).flatMap(WireValue.parse) ?? .null }
