import AgentBoardCore
import Foundation
import OrcaLink

/// What a host link tells its owner. Delivered on an arbitrary thread.
public enum HostLinkEvent: Sendable, Equatable {
    /// The connection state changed (for the health strip and Settings).
    case phase(LinkPhase)
    /// The host's chats changed (`agentSession.subscribeStatus`), or its workspaces, repos or terminal agents
    /// (`runtime.clientEvents.subscribe`): refetch it, debounced.
    case changed
    /// A connection is up (first time or after a reconnect). Readers that hold per-connection streams, such as
    /// 0.9.0's `agentSession.subscribe` per chat, subscribe again on this.
    case connected
}

/// The `connection` handle readers get: the live connection plus a generation that changes on every reconnect, so
/// a reader can tell its subscriptions belong to an old socket.
public struct LinkHandle: @unchecked Sendable {
    public let connection: OrcaLinkConnection
    public let generation: Int
}

/// One long-lived OrcaLink connection to one host: dials from the Keychain credential, reconnects with
/// exponential backoff, keeps one `agentSession.subscribeStatus` stream open and reports changes. Read-only.
public actor HostLink {
    public nonisolated let key: String
    public private(set) var target: LinkTarget
    private var machine: LinkMachine
    private var conn: OrcaLinkConnection?
    private var generation = 0
    private var statusTask: Task<Void, Never>?
    private var eventsTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var dialTask: Task<Void, Never>?
    /// Chats the status stream reported, with their workspace.
    private var sessions = SessionList()
    /// The host answered `method_not_found` for a read: the CLI reads it until the next connection.
    private var unsupported = false
    /// The host has no `subscribeStatus`: reads still work, only the polling catches changes.
    public private(set) var pushAvailable = true
    /// The host has no `runtime.clientEvents.subscribe`: workspace, repo and terminal changes wait for the safety poll.
    public private(set) var eventsAvailable = true
    public private(set) var hostStatus: HostStatus?
    private let store: CredentialStore
    private let options: OrcaLinkConnection.Options
    private let emit: @Sendable (String, HostLinkEvent) -> Void
    private let random: @Sendable () -> Double

    public init(target: LinkTarget, store: CredentialStore, options: OrcaLinkConnection.Options = .init(), backoff: Backoff = Backoff(),
                random: @escaping @Sendable () -> Double = { Double.random(in: 0...1) },
                emit: @escaping @Sendable (String, HostLinkEvent) -> Void) {
        self.key = target.key
        self.target = target
        self.store = store
        self.options = options
        self.machine = LinkMachine(backoff: backoff)
        self.emit = emit
        self.random = random
    }

    public var phase: LinkPhase { machine.phase }
    public var source: ReadSource { readSource(machine.phase, unsupported: unsupported) }
    /// The live connection, for readers that subscribe on their own (0.9.0: suggestions per chat).
    public var handle: LinkHandle? { conn.map { LinkHandle(connection: $0, generation: generation) } }

    // MARK: Lifecycle

    /// Looks for the credential and dials when there is one. Call again after pairing.
    public func start() {
        let account = target.account
        let found = (try? store.names())?.contains(account) ?? false
        handle(found ? .credentialFound : .credentialRemoved)
    }

    /// The target changed (renamed environment, new runtime id): keep the connection, use the new labels.
    public func update(_ t: LinkTarget) {
        let redial = t.runtimeId != target.runtimeId
        target = t
        if redial, machine.phase != .unpaired, machine.phase != .stopped {
            handle(.credentialRemoved)
            handle(.credentialFound)
        }
    }

    public func stop() { handle(.stop) }

    /// Unpaired (the credential is gone): close and stay on the CLI.
    public func forget() { handle(.credentialRemoved) }

    /// Closes the live socket as if the host dropped it (a test hook for the fallback; the link reconnects).
    public func dropConnection() { conn?.close() }

    /// Test hook: an endpoint nothing listens on replaces the saved one (never saved), and the live socket drops,
    /// for `seconds`; then the saved endpoint is used again and the next retry reconnects.
    private var endpointOverride: String?
    public func simulateOutage(seconds: Double) {
        endpointOverride = "ws://127.0.0.1:9"
        conn?.close()
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            self.endOutage()
        }
    }
    private func endOutage() { endpointOverride = nil }

    private func handle(_ e: LinkMachine.Event) {
        let before = machine.phase
        let fx = machine.handle(e, random: random())
        for f in fx { perform(f) }
        if machine.phase != before { emit(key, .phase(machine.phase)) }
    }

    private func perform(_ f: LinkMachine.Effect) {
        switch f {
        case .teardown:
            generation += 1
            statusTask?.cancel(); statusTask = nil
            eventsTask?.cancel(); eventsTask = nil
            retryTask?.cancel(); retryTask = nil
            dialTask?.cancel(); dialTask = nil
            conn?.onClose = nil
            conn?.close()
            conn = nil
            sessions = SessionList()
        case .dial:
            let gen = generation
            let account = target.account, store = self.store, options = self.options, override = endpointOverride
            dialTask = Task.detached { [weak self] in
                guard let self else { return }
                do {
                    let t0 = Date()
                    var cred = try store.load(account)
                    if KeychainRepin.afterRead(cred, store: store) { await self.noteRepin() }
                    let t1 = Date()
                    if let override { cred.endpoint = override }
                    let c = try await OrcaLinkConnection.connect(cred, options: options)
                    let aes = c.supports(HostCapability.aes256Gcm), runtimeId = c.hostStatus?.runtimeId
                    if override == nil, cred.aes256Gcm != aes || (runtimeId != nil && cred.runtimeId != runtimeId) {
                        // Keep the stored hints current, as Pairing.connect does.
                        cred.aes256Gcm = aes
                        if let runtimeId { cred.runtimeId = runtimeId }
                        try? store.save(cred)
                    }
                    await self.noteDial(keychainMs: Int(t1.timeIntervalSince(t0) * 1000), connectMs: Int(Date().timeIntervalSince(t1) * 1000))
                    await self.dialed(c, gen: gen)
                } catch {
                    await self.dialFailed(error, gen: gen)
                }
            }
        case .scheduleRetry(let ms):
            let gen = generation
            retryTask?.cancel()
            retryTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
                if Task.isCancelled { return }
                self.retryDue(gen: gen)
            }
        case .subscribe:
            startStatusStream()
            startEventsStream()
        }
    }

    /// How long the last successful dial took: the Keychain read and the connection (dial, E2EE, auth, status).
    public private(set) var lastDial: (keychainMs: Int, connectMs: Int)?
    /// The Keychain item was re-created for this app's team on this dial (logged by the board).
    public private(set) var repinned = false
    private func noteRepin() { repinned = true }

    private func noteDial(keychainMs: Int, connectMs: Int) { lastDial = (keychainMs, connectMs) }

    private func retryDue(gen: Int) {
        guard gen == generation else { return }
        handle(.retryDue)
    }

    private func dialed(_ c: OrcaLinkConnection, gen: Int) {
        guard gen == generation, case .connecting = machine.phase else { c.close(); return }
        if let expected = target.runtimeId, let got = c.hostStatus?.runtimeId, expected != got {
            c.close()
            handle(.dialFailed(.refused("another Orca runtime answers at this endpoint")))
            return
        }
        conn = c
        hostStatus = c.hostStatus
        unsupported = false
        pushAvailable = true
        eventsAvailable = true
        c.onClose = { [weak self] err in
            Task { await self?.closed(err, gen: gen) }
        }
        handle(.dialSucceeded)
        if !c.isOpen { closed(OrcaLinkError.closedByHost(code: nil, stage: "session"), gen: gen); return }
        emit(key, .connected)
    }

    private func dialFailed(_ error: Error, gen: Int) {
        guard gen == generation else { return }
        if case CredentialStoreError.notFound = error { handle(.credentialRemoved); return }
        handle(.dialFailed(Self.classify(error)))
    }

    private func closed(_ error: Error, gen: Int) {
        guard gen == generation else { return }
        handle(.closed(Self.classify(error)))
    }

    /// Refusals (revoked device, another host key, corrupt credential) against everything else (network).
    static func classify(_ error: Error) -> LinkFailure {
        switch error {
        case OrcaLinkError.e2ee(let e):
            switch e {
            case .authRejected(let code): return .refused("the host refused this device (\(code ?? "unauthorized"))")
            case .hostKeyMismatch: return .refused("the host's key is not the one pinned at pairing")
            default: return .network(String(describing: e))
            }
        case let e as PairingError: return .refused(e.description)
        case CredentialStoreError.corrupt: return .refused("the saved pairing is unreadable")
        default: return .network(Self.short(error))
        }
    }

    public static func short(_ error: Error) -> String {
        let s = String(describing: error)
        return s.count > 160 ? String(s.prefix(160)) + "…" : s
    }

    // MARK: Status stream

    private func startStatusStream() {
        guard let c = conn else { return }
        let gen = generation
        let sub = c.subscribeStatus()
        statusTask = Task {
            var ended: Error?
            do {
                for try await ev in sub.events { self.onStatus(ev, gen: gen) }
            } catch {
                ended = error
            }
            sub.cancel()
            self.statusEnded(ended, gen: gen)
        }
    }

    /// Optional sink for the shape of status frames (type and counts, no content), for `AGENTBOARD_LINK_DEBUG=1`.
    public nonisolated(unsafe) static var debugSink: (@Sendable (String) -> Void)?

    private func onStatus(_ ev: LinkJSON, gen: Int) {
        guard gen == generation else { return }
        if let sink = Self.debugSink {
            let type = ev["type"].string
            var shape = "\(target.host.label) status frame \(type.isEmpty ? "?" : type) fields \(ev.object.keys.sorted())"
            if type == "snapshot" { shape += " sessions \(ev["sessions"].array.count)" }
            if type == "removed" { shape += " ids \(ev["sessionIds"].array.count)" }
            if type == "status" { shape += " session fields \(ev["session"].object.keys.sorted())" }
            sink(shape + " (floating before: \(sessions.floatingIds?.count ?? -1))")
        }
        if sessions.apply(ev) { emit(key, .changed) }
    }

    private func statusEnded(_ error: Error?, gen: Int) {
        guard gen == generation, machine.phase == .connected else { return }
        if let e = error as? RPCError, e.code == "method_not_found" || e.code == "invalid_params" {
            // An older host without the stream: keep reading over OrcaLink, poll for changes.
            pushAvailable = false
            emit(key, .phase(machine.phase))
            return
        }
        // The stream died on a live socket: reconnect, which subscribes again.
        conn?.close()
    }

    // MARK: Client events

    private func startEventsStream() {
        guard let c = conn else { return }
        let gen = generation
        let sub = c.subscribeClientEvents()
        eventsTask = Task {
            var ended: Error?
            do {
                for try await ev in sub.events { self.onClientEvent(ev, gen: gen) }
            } catch {
                ended = error
            }
            sub.cancel()
            self.eventsEnded(ended, gen: gen)
        }
    }

    private func onClientEvent(_ ev: LinkJSON, gen: Int) {
        guard gen == generation else { return }
        let type = ev["type"].string
        let refetch = ClientEvent.refetches(ev)
        if let sink = Self.debugSink { sink("\(target.host.label) client event \(type.isEmpty ? "?" : type) fields \(ev.object.keys.sorted())\(refetch ? " → refetch" : "")") }
        if refetch { emit(key, .changed) }
    }

    private func eventsEnded(_ error: Error?, gen: Int) {
        guard gen == generation, machine.phase == .connected else { return }
        if let e = error as? RPCError, ClientEvent.absent(e.code) {
            // A host without the stream: chat status still pushes; the rest waits for the safety poll.
            eventsAvailable = false
            Self.debugSink?("\(target.host.label) client events unavailable (\(e.code)); workspace changes on the safety poll")
            return
        }
        // The stream died on a live socket: reconnect, which subscribes again.
        conn?.close()
    }

    // MARK: Reads

    /// The host's workspaces and repositories over OrcaLink. Throws when not connected or the host lacks a method
    /// (the caller reads it through the CLI then).
    public func read(localInstallationId: String?) async throws -> CliHostData {
        guard machine.phase == .connected, !unsupported, let c = conn else { throw LinkReadError.notConnected }
        let gen = generation
        do {
            async let data = LinkRead.hostData(c, target: target, localInstallationId: localInstallationId)
            async let listed = LinkRead.bots(c)
            var d = try await data
            d.forks = sessions.forks
            if let (listing, groups) = await listed {
                var bots = listing
                for i in bots.indices { bots[i].png = await avatar(bots[i], c) }
                d.bots = bots
                d.botGroups = groups
            }
            return d
        } catch let e as RPCError where e.code == "method_not_found" {
            if gen == generation { unsupported = true; emit(key, .phase(machine.phase)) }
            throw e
        }
    }

    /// Uploaded bot pictures by bot id, with the `avatar` value they were read for (a new upload changes it).
    private var avatars: [String: (version: String, png: Data?)] = [:]

    /// A bot's uploaded picture, read once per version (`bots.avatar.read`); nil for mascots, emoji and failures.
    private func avatar(_ b: BotInfo, _ c: OrcaLinkConnection) async -> Data? {
        guard let v = b.uploadVersion else { return nil }
        if let hit = avatars[b.id], hit.version == v { return hit.png }
        let png = await LinkRead.avatar(c, botId: b.id)
        avatars[b.id] = (v, png)
        return png
    }

    /// One request over the live connection (0.10.0: renaming a chat). Throws when the host is not connected.
    public func call(_ method: String, params: [String: Any], timeout: TimeInterval = 15) async throws -> LinkJSON {
        guard machine.phase == .connected, let c = conn else { throw LinkReadError.notConnected }
        return try await c.call(method, params: params, timeout: timeout)
    }

    /// Floating-workspace chat ids from the status stream (this Mac only), or nil when the stream has not given
    /// its session list.
    public func floatingIds() -> [String]? {
        guard machine.phase == .connected else { return nil }
        return sessions.floatingIds
    }

    public func installationId() async -> String? {
        guard let c = conn, machine.phase == .connected else { return nil }
        return await LinkRead.installationId(c)
    }

    public func floating(ids: [String]) async -> BoardWorkspace? {
        guard let c = conn, machine.phase == .connected else { return nil }
        return await LinkRead.floating(c, ids: ids)
    }
}

/// `runtime.clientEvents.subscribe` frames. The host sends many kinds (settings, bots, notes, accounts, …); the board
/// refetches on the ones that change what `worktree.ps` and `repo.list` return, the same list Orca's phone client
/// refetches its worktree list on.
public enum ClientEvent {
    public static let refetchTypes: Set<String> = [
        "worktreesChanged",           // created, removed, renamed, moved, sort order
        "reposChanged",               // projects added or removed
        "worktreeRowsChanged",        // a worktree's rows: terminal agents starting, stopping, changing state (coalesced 0.5–2 s by the host)
        "agentListChanged",           // the agent list
        "pullRequestChanged",         // linked PR
        "workspaceMetadataSet",       // unread, pinned, kanban, comment, …
        "worktreeTerminalSleepState", // terminals put to sleep or woken
    ]
    /// The frame changes what the board shows: refetch the host (debounced).
    public static func refetches(_ frame: LinkJSON) -> Bool { refetchTypes.contains(frame["type"].string) }
    /// Errors that mean the host does not serve the stream (as opposed to a dropped one).
    public static func absent(_ code: String) -> Bool { ["method_not_found", "invalid_params", "forbidden"].contains(code) }
}

/// The chats `agentSession.subscribeStatus` reported on one connection, with their workspace: enough to know the
/// floating workspace's chats. Frames: a naming snapshot (`conversationNames`, its `sessions` is not the chat list),
/// `removed {sessionIds}`, a session snapshot (`sessions`: the full list), then `status {session}` per change.
public struct SessionList: Equatable, Sendable {
    public private(set) var order: [String] = []
    public private(set) var workspace: [String: String] = [:]
    /// Forked chats: session id → the session it was forked from (`forkedFrom.sessionId`, in session and naming
    /// frames alike). A fork never changes source, so entries stay until the chat is removed.
    public private(set) var forks: [String: String] = [:]
    /// The session snapshot has arrived (before it the list says nothing).
    public private(set) var complete = false

    public init() {}

    /// Applies one frame; true when the host's chats changed (worth a refetch). The first session snapshot is
    /// not a change: the connection's own read covers it.
    public mutating func apply(_ ev: LinkJSON) -> Bool {
        switch ev["type"].string {
        case "snapshot":
            guard ev.object["sessions"] != nil else { return false }
            if ev.object["conversationNames"] != nil {
                for s in ev["sessions"].array { note(s) }
                for s in ev["conversationNames"].array { noteFork(s) }
                return complete
            }
            order = []; workspace = [:]
            for s in ev["sessions"].array { note(s) }
            defer { complete = true }
            return complete
        case "status":
            note(ev["session"])
            return true
        case "removed":
            for id in ev["sessionIds"].array.compactMap(\.optString) { workspace[id] = nil; forks[id] = nil; order.removeAll { $0 == id } }
            return true
        default:
            return true
        }
    }

    private mutating func noteFork(_ s: LinkJSON) {
        guard let id = s["sessionId"].optString, let src = s["forkedFrom"]["sessionId"].optString, src != id else { return }
        forks[id] = src
    }

    private mutating func note(_ s: LinkJSON) {
        noteFork(s)
        guard let id = s["sessionId"].optString else { return }
        if workspace[id] == nil { order.append(id) }
        // A status event may carry only what changed: keep the workspace already known.
        if let ws = s["workspaceId"].optString { workspace[id] = ws } else if workspace[id] == nil { workspace[id] = "" }
    }

    /// The floating workspace's chats in the order reported, or nil before the session snapshot.
    public var floatingIds: [String]? {
        complete ? order.filter { workspace[$0] == FLOATING_WORKSPACE_ID } : nil
    }
}
