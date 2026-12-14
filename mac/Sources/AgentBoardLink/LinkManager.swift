import AgentBoardCore
import Foundation
import OrcaLink

/// What the board and Settings know about one host's OrcaLink, read synchronously.
public struct LinkStatus: Equatable, Sendable {
    public var key: String
    public var label: String
    /// Where a pairing link should point (127.0.0.1, or the paired server's endpoint host).
    public var address: String?
    public var phase: LinkPhase = .unpaired
    /// `subscribeStatus` works on this connection (push updates).
    public var push = true
    /// The host lacks a read the board needs: the CLI reads it.
    public var unsupported = false
    /// The live connection's host advertises `agent-session.prompt-suggestions.v1` (0.9.0 suggested replies).
    public var suggestions = false
    /// The live connection's host lets paired devices rename chats (`agent-session.rename.phone.v1`, 0.10.0).
    public var rename = false
    /// The live connection's host draws its paired desktops from its own layout (`layout.remoteClient.v1`): their
    /// windows pick their own tab and ignore `session.tabs.activate` with `navigation: clients`.
    public var serverLayout = false
    public init(key: String, label: String, address: String? = nil, phase: LinkPhase = .unpaired, push: Bool = true, unsupported: Bool = false) {
        self.key = key; self.label = label; self.address = address; self.phase = phase; self.push = push; self.unsupported = unsupported
    }
    public var isLocal: Bool { key == LinkTarget.localKey }
    public var paired: Bool { phase != .unpaired && phase != .stopped }
    public var source: ReadSource { readSource(phase, unsupported: unsupported) }
    /// Suggested replies can be read from this host now: connected over OrcaLink and the capability advertised.
    public var suggestionsReady: Bool { phase == .connected && suggestions }
    /// Why the link is not up, when it should be.
    public var downReason: String? {
        switch phase {
        case .waiting(_, _, let r), .refused(let r, _): return r
        default: return nil
        }
    }

    /// Settings › Connection's line for this host.
    public var stateText: String {
        switch phase {
        case .unpaired: return L("CLI only: not paired")
        case .stopped: return L("CLI only")
        case .connecting(let a): return a > 1 ? L("Paired · reconnecting · CLI meanwhile") : L("Paired · connecting…")
        case .connected:
            if unsupported { return L("Paired · this host lacks a read the board needs · CLI") }
            return push ? L("Paired · connected · live updates") : L("Paired · connected · polling")
        case .waiting(_, let ms, let why): return L("Paired · reconnecting in %@ (%@) · CLI meanwhile", ageText(Int64(ms)), why)
        case .refused(let why, _): return L("Paired · refused (%@) · CLI meanwhile. Pair again.", why)
        }
    }
}

/// What the board's read cycle needs from the connection layer (a protocol so tests can stand in for OrcaLink).
public protocol LinkReading: AnyObject, Sendable {
    /// At least one host is connected over OrcaLink.
    var anyConnected: Bool { get }
    /// Makes the links match `orca environment list`.
    func sync(_ targets: [LinkTarget])
    /// The host's data over OrcaLink when that is its source; else no data and the reason the CLI reads it.
    func read(label: String) async -> (data: CliHostData?, source: ReadSource, error: String?)
    /// Why the host's link is down, when it should be up.
    func downReason(label: String) -> String?
    /// The floating workspace over this Mac's link; `ok` false when the link cannot say (the CLI reads it).
    func floating() async -> (ok: Bool, ws: BoardWorkspace?)
}

/// Owns one `HostLink` per host the board knows (this Mac plus every paired environment), keeps them in step
/// with `orca environment list`, and reports their events through one callback. Stays the same when 0.9.0 adds
/// per-chat readers: they take a host's `handle` and re-subscribe on `.connected`.
public final class LinkManager: LinkReading, @unchecked Sendable {
    public typealias EventSink = @Sendable (_ key: String, _ event: HostLinkEvent) -> Void

    public let store: CredentialStore
    private let options: OrcaLinkConnection.Options
    private let lock = NSLock()
    private var links: [String: HostLink] = [:]
    private var statuses: [String: LinkStatus] = [:]
    private var order: [String] = []
    private var installationId: String?
    private var observers: [UUID: EventSink] = [:]
    private let backoff: Backoff

    public init(store: CredentialStore = CredentialStore(), options: OrcaLinkConnection.Options = .init(), backoff: Backoff = Backoff()) {
        self.store = store
        self.options = options
        self.backoff = backoff
    }

    /// Adds an observer of every host's events; keep the token to remove it.
    @discardableResult
    public func observe(_ sink: @escaping EventSink) -> UUID {
        let id = UUID()
        lock.withLock { observers[id] = sink }
        return id
    }

    public func removeObserver(_ id: UUID) { _ = lock.withLock { observers.removeValue(forKey: id) } }

    private func deliver(_ key: String, _ e: HostLinkEvent) {
        let sinks: [EventSink] = lock.withLock {
            if case .phase(let p) = e { statuses[key]?.phase = p }
            return Array(observers.values)
        }
        if e == .connected || { if case .phase = e { return true } else { return false } }() {
            Task { await self.refreshFlags(key) }
        }
        if e == .connected, key == LinkTarget.localKey {
            Task { if let id = await self.link(key)?.installationId() { self.lock.withLock { self.installationId = id } } }
        }
        for s in sinks { s(key, e) }
    }

    private func refreshFlags(_ key: String) async {
        guard let l = link(key) else { return }
        let push = await l.pushAvailable
        let unsupported = await l.source == .cli(.unsupported)
        let suggestions = await l.hostStatus?.supports(HostCapability.promptSuggestions) ?? false
        let rename = await l.hostStatus?.supports(ChatRename.capability) ?? false
        let serverLayout = await l.hostStatus?.supports(ChatTabRequest.serverLayoutCapability) ?? false
        lock.withLock {
            statuses[key]?.push = push; statuses[key]?.unsupported = unsupported; statuses[key]?.suggestions = suggestions
            statuses[key]?.rename = rename; statuses[key]?.serverLayout = serverLayout
        }
    }

    // MARK: Hosts

    /// Makes the links match the host list: new hosts start (dialling when paired), gone hosts stop.
    public func sync(_ targets: [LinkTarget]) {
        var start: [HostLink] = [], stop: [HostLink] = [], update: [(HostLink, LinkTarget)] = []
        lock.withLock {
            let keys = Set(targets.map(\.key))
            for (k, l) in links where !keys.contains(k) { stop.append(l); links[k] = nil; statuses[k] = nil }
            for t in targets {
                if let l = links[t.key] {
                    update.append((l, t))
                    statuses[t.key]?.label = t.host.label
                    statuses[t.key]?.address = t.address
                } else {
                    let l = HostLink(target: t, store: store, options: options, backoff: backoff) { [weak self] k, e in self?.deliver(k, e) }
                    links[t.key] = l
                    statuses[t.key] = LinkStatus(key: t.key, label: t.host.label, address: t.address)
                    start.append(l)
                }
            }
            order = targets.map(\.key)
        }
        for l in stop { Task { await l.stop() } }
        for (l, t) in update { Task { await l.update(t) } }
        for l in start { Task { await l.start() } }
    }

    public func link(_ key: String) -> HostLink? { lock.withLock { links[key] } }

    /// Every host's status, in host order.
    public var all: [LinkStatus] { lock.withLock { order.compactMap { statuses[$0] } } }
    public func status(_ key: String) -> LinkStatus? { lock.withLock { statuses[key] } }
    public func status(label: String) -> LinkStatus? { lock.withLock { statuses.values.first { $0.label == label } } }
    public var localInstallationId: String? { lock.withLock { installationId } }
    public var anyConnected: Bool { all.contains { $0.phase == .connected } }
    public func downReason(label: String) -> String? { status(label: label)?.downReason }

    public func floating() async -> (ok: Bool, ws: BoardWorkspace?) {
        guard let l = link(LinkTarget.localKey), await l.source == .link, let ids = await l.floatingIds() else { return (false, nil) }
        return (true, await l.floating(ids: ids))
    }

    public func stopAll() {
        let ls = lock.withLock { Array(links.values) }
        for l in ls { Task { await l.stop() } }
    }

    // MARK: Reads

    /// Reads the host over OrcaLink when that is its source, else nil (the caller uses the CLI).
    public func read(label: String) async -> (data: CliHostData?, source: ReadSource, error: String?) {
        guard let st = status(label: label), let l = link(st.key) else { return (nil, .cli(.notPaired), nil) }
        let src = await l.source
        guard src == .link else { return (nil, src, nil) }
        do {
            return (try await l.read(localInstallationId: localInstallationId), .link, nil)
        } catch LinkReadError.needsLocalInstallation {
            // Not a fault of this host's link: the CLI annotates those rows until this Mac's link is up.
            return (nil, .cli(.unsupported), nil)
        } catch {
            return (nil, .cli(.readFailed), HostLink.short(error))
        }
    }

    // MARK: Rename

    /// Renames a chat on the host labelled `label`. Throws when the host is not connected, refuses, or did not apply it.
    public func rename(label: String, _ r: RenameRequest) async throws {
        guard let st = status(label: label), st.phase == .connected, let l = link(st.key) else { throw RenameError.notConnected }
        let j = try await l.call(r.method, params: r.params)
        if j["applied"].raw as? Bool == false { throw RenameError.notApplied }
    }

    public enum RenameError: Error, Equatable { case notConnected, notApplied }

    /// One request to the host labelled `label` over its live link (0.10.4: selecting a chat's tab). Throws
    /// `RenameError.notConnected` when the link is not up.
    public func call(label: String, _ method: String, params: [String: Any], timeout: TimeInterval = 15) async throws -> LinkJSON {
        guard let st = status(label: label), st.phase == .connected, let l = link(st.key) else { throw RenameError.notConnected }
        return try await l.call(method, params: params, timeout: timeout)
    }

    // MARK: Pairing

    public struct PairOutcome: Sendable {
        public var label: String
        public var deviceId: String?
        public var route: PairingRunner.Route
        public var exchanged: Bool
    }

    /// Pairs a host and starts its link.
    public func pair(_ key: String, runner: PairingRunner, sshLogin: String?) async throws -> PairOutcome {
        guard let l = link(key) else { throw PairingRunner.Failure.refused("Unknown host.") }
        let t = await l.target
        let (r, route) = try await runner.pair(t, sshLogin: sshLogin, store: store)
        await l.forget()
        await l.start()
        return PairOutcome(label: t.host.label, deviceId: r.credential.pairedDeviceId, route: route, exchanged: r.exchanged)
    }

    public struct UnpairOutcome: Sendable {
        public var label: String
        public var deviceId: String?
        /// The device could not be revoked on the host (it still lists it); the local credential is gone anyway.
        public var revokeError: String?
    }

    /// Revokes this device on the host, then deletes the Keychain item and stops the link (the CLI reads the host).
    public func unpair(_ key: String, runner: PairingRunner, sshLogin: String?) async -> UnpairOutcome {
        guard let l = link(key) else { return UnpairOutcome(label: key, deviceId: nil, revokeError: "Unknown host.") }
        let t = await l.target
        let device = (try? store.load(t.account))?.pairedDeviceId
        var revokeError: String?
        if let device {
            do { try await runner.revoke(device, on: t, sshLogin: sshLogin) } catch { revokeError = String(describing: error) }
        } else {
            revokeError = "No device id was saved with this pairing."
        }
        try? store.delete(t.account)
        await l.forget()
        return UnpairOutcome(label: t.host.label, deviceId: device, revokeError: revokeError)
    }
}
