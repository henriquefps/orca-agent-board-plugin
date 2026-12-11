import Foundation
import Network

public enum OrcaLinkError: Error, CustomStringConvertible {
    case invalidEndpoint(String)
    case unreachable(String)
    /// The host closed the socket. `code` is the WebSocket close code (4001: the host refused this E2EE hello).
    case closedByHost(code: Int?, stage: String)
    case e2ee(E2EEError)
    case timedOut(String)

    public var description: String {
        switch self {
        case .invalidEndpoint(let e): return "Invalid endpoint \(e)."
        case .unreachable(let why): return "Could not reach the host: \(why)"
        case .closedByHost(let code, let stage): return "The host closed the connection during \(stage)\(code.map { " (code \($0))" } ?? "")."
        case .e2ee(let e): return e.description
        case .timedOut(let stage): return "Timed out during \(stage)."
        }
    }

    var helloRefused: Bool { if case .closedByHost(let code, let stage) = self { return code == 4001 && stage == "handshake" } else { return false } }
    var authShapeRefused: Bool { if case .e2ee(.authRejected(let code)) = self { return code == "bad_auth" } else { return false } }
}

/// What `status.get` says about the host. Features are used only when advertised here, never by version.
public struct HostStatus: @unchecked Sendable {
    public let runtimeId: String?
    public let capabilities: Set<String>
    public let raw: LinkJSON
    public init(_ result: LinkJSON) {
        raw = result
        runtimeId = result["runtimeId"].optString
        capabilities = Set(result["capabilities"].array.compactMap(\.optString))
    }
    public func supports(_ capability: String) -> Bool { capabilities.contains(capability) }
}

/// A live subscription (`agentSession.subscribeStatus`, `agentSession.subscribe`, …). Frames arrive in order;
/// the stream ends on the host's `end` frame, an error, `cancel()`, or the socket closing.
public final class LinkSubscription: @unchecked Sendable {
    public let id: String
    public let method: String
    public let events: AsyncThrowingStream<LinkJSON, Error>
    private let onCancel: () -> Void
    init(id: String, method: String, events: AsyncThrowingStream<LinkJSON, Error>, onCancel: @escaping () -> Void) {
        self.id = id; self.method = method; self.events = events; self.onCancel = onCancel
    }
    public func cancel() { onCancel() }
}

/// One authenticated E2EE WebSocket to a paired Orca host. Requests and subscriptions share the socket; replies
/// are matched by request id. Everything runs on one serial queue; the public API is async and thread-safe.
public final class OrcaLinkConnection: @unchecked Sendable {
    public struct Options: Sendable {
        /// Declared to the host at auth; it shapes what the host sends (see ClientCapabilities).
        public var clientCapabilities: [String] = ClientCapabilities.reader
        public var connectTimeout: TimeInterval = 10
        /// WebSocket pings keep NAT/Tailscale paths warm and detect a dead host; 0 turns them off.
        public var pingInterval: TimeInterval = 20
        public init() {}
    }

    public struct Stats: Sendable {
        public var framesIn = 0, bytesIn = 0, framesOut = 0, compressedFrames = 0, keepalives = 0, strays = 0
    }

    enum State { case connecting, awaitingReady, awaitingAuth, ready, closed }

    public let credential: HostCredential
    public private(set) var hostStatus: HostStatus?
    public var cipher: E2EECipher { queue.sync { session.cipher } }
    public var stats: Stats { queue.sync { var s = statsValue; s.keepalives = router.keepalives; s.strays = router.strays; return s } }
    /// Called once when the socket closes for any reason after it was ready.
    public var onClose: (@Sendable (Error) -> Void)?

    private let queue = DispatchQueue(label: "dev.hfps.orcalink.connection")
    private let options: Options
    private let session: E2EEv2ClientSession
    private let declareCapabilities: Bool
    private var nw: NWConnection?
    private var state: State = .connecting
    private let router = RPCRouter()
    private var connectContinuation: CheckedContinuation<Void, Error>?
    private var pingTimer: DispatchSourceTimer?
    private var lastHeard = Date()
    private var statsValue = Stats()
    private var closeError: Error?

    private init(credential: HostCredential, options: Options, ciphers: [E2EECipher]?, declareCapabilities: Bool) throws {
        guard let key = Base64.decodeLenient(credential.hostPublicKeyB64), key.count == 32 else {
            throw OrcaLinkError.e2ee(.hostKeyMismatch)
        }
        self.credential = credential
        self.options = options
        self.declareCapabilities = declareCapabilities
        self.session = E2EEv2ClientSession(hostPublicKey: key, ciphers: ciphers)
    }

    /// Dials, runs the E2EE v2 handshake, authenticates, then reads `status.get`. Retries once without the
    /// optional parts an older host may refuse: the AES-GCM cipher offer (close 4001) and capabilities on token
    /// auth (`bad_auth`), as Orca's own clients do.
    public static func connect(_ credential: HostCredential, options: Options = Options()) async throws -> OrcaLinkConnection {
        var ciphers: [E2EECipher]? = credential.aes256Gcm == true ? [.aes256Gcm, .xsalsa20Poly1305] : nil
        var declare = true
        var lastError: Error?
        for _ in 0..<3 {
            do {
                let c = try OrcaLinkConnection(credential: credential, options: options, ciphers: ciphers, declareCapabilities: declare)
                try await c.open()
                let status = try await c.call("status.get", timeout: options.connectTimeout)
                c.queue.sync { c.hostStatus = HostStatus(status) }
                return c
            } catch let e as OrcaLinkError where e.helloRefused && ciphers != nil {
                ciphers = nil; lastError = e
            } catch let e as OrcaLinkError where e.authShapeRefused && declare {
                declare = false; lastError = e
            }
        }
        throw lastError ?? OrcaLinkError.timedOut("connect")
    }

    private func open() async throws {
        guard let url = URL(string: credential.endpoint), let scheme = url.scheme?.lowercased(), scheme == "ws" || scheme == "wss" else {
            throw OrcaLinkError.invalidEndpoint(credential.endpoint)
        }
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = 8 * 1024 * 1024 + 64
        let params: NWParameters = scheme == "wss" ? .tls : .tcp
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        let conn = NWConnection(to: .url(url), using: params)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async {
                self.connectContinuation = cont
                self.nw = conn
                conn.stateUpdateHandler = { [weak self] st in self?.onState(st) }
                conn.start(queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + self.options.connectTimeout) { [weak self] in
                    guard let self, self.state != .ready, self.state != .closed else { return }
                    self.fail(OrcaLinkError.timedOut(self.stageName))
                }
            }
        }
    }

    private var stageName: String {
        switch state {
        case .connecting: return "connect"
        case .awaitingReady: return "handshake"
        case .awaitingAuth: return "auth"
        case .ready: return "session"
        case .closed: return "close"
        }
    }

    // MARK: Socket events (on queue)

    private func onState(_ st: NWConnection.State) {
        switch st {
        case .ready:
            guard state == .connecting else { return }
            state = .awaitingReady
            send(text: session.helloText())
            receiveNext()
        case .waiting(let err):
            fail(OrcaLinkError.unreachable(err.debugDescription))
        case .failed(let err):
            fail(OrcaLinkError.unreachable(err.debugDescription))
        case .cancelled:
            fail(OrcaLinkError.closedByHost(code: nil, stage: stageName))
        default:
            break
        }
    }

    private func receiveNext() {
        nw?.receiveMessage { [weak self] data, context, isComplete, error in
            guard let self else { return }
            if let error {
                self.fail(OrcaLinkError.unreachable(error.debugDescription))
                return
            }
            let md = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            let bytes = data ?? Data()
            self.lastHeard = Date()
            switch md?.opcode {
            case .text?:
                self.statsValue.framesIn += 1; self.statsValue.bytesIn += bytes.count
                self.onText(String(decoding: bytes, as: UTF8.self))
            case .binary?:
                self.statsValue.framesIn += 1; self.statsValue.bytesIn += bytes.count
                self.onBinary([UInt8](bytes))
            case .close?:
                self.fail(OrcaLinkError.closedByHost(code: md.map { Self.closeCode($0.closeCode) } ?? nil, stage: self.stageName))
                return
            default:
                if data == nil, isComplete, md == nil {
                    self.fail(OrcaLinkError.closedByHost(code: nil, stage: self.stageName))
                    return
                }
            }
            if self.state != .closed { self.receiveNext() }
        }
    }

    static func closeCode(_ c: NWProtocolWebSocket.CloseCode) -> Int {
        switch c {
        case .protocolCode(let p): return Int(p.rawValue)
        case .applicationCode(let v): return Int(v)
        case .privateCode(let v): return Int(v)
        @unknown default: return -1
        }
    }

    private func onText(_ text: String) {
        switch state {
        case .awaitingReady:
            do {
                try session.acceptReady(text)
                state = .awaitingAuth
                let caps = declareCapabilities ? options.clientCapabilities : nil
                send(text: try session.sealTokenAuth(deviceToken: credential.deviceToken, clientCapabilities: caps))
            } catch let e as E2EEError {
                fail(OrcaLinkError.e2ee(e))
            } catch {
                fail(error)
            }
        case .awaitingAuth:
            guard let plain = session.openText(text) else { return fail(OrcaLinkError.e2ee(.undecryptable)) }
            do {
                try session.classifyAuthReply(plain)
                state = .ready
                startPings()
                connectContinuation?.resume()
                connectContinuation = nil
            } catch let e as E2EEError {
                fail(OrcaLinkError.e2ee(e))
            } catch {
                fail(error)
            }
        case .ready:
            guard let plain = session.openText(text) else { return fail(OrcaLinkError.e2ee(.undecryptable)) }
            router.handle(plain)
        case .connecting, .closed:
            break
        }
    }

    private func onBinary(_ frame: [UInt8]) {
        guard state == .ready else { return fail(OrcaLinkError.e2ee(.invalidReady("binary frame before auth"))) }
        guard let plain = session.openBinary(frame) else { return fail(OrcaLinkError.e2ee(.undecryptable)) }
        do {
            if let inflated = try CompressedFrame.inflate(plain) {
                statsValue.compressedFrames += 1
                if case .text(let t) = inflated { router.handle(t) }
            }
            // Other binary frames (terminal output, screencasts) belong to channels this client never opens.
        } catch {
            fail(OrcaLinkError.e2ee(.undecryptable))
        }
    }

    private func send(text: String) {
        let md = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "text", metadata: [md])
        statsValue.framesOut += 1
        nw?.send(content: Data(text.utf8), contentContext: ctx, isComplete: true, completion: .contentProcessed { [weak self] err in
            if let err { self?.fail(OrcaLinkError.unreachable(err.debugDescription)) }
        })
    }

    private func startPings() {
        guard options.pingInterval > 0 else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        let interval = options.pingInterval
        t.schedule(deadline: .now() + interval, repeating: interval)
        t.setEventHandler { [weak self] in
            guard let self, self.state == .ready else { return }
            if Date().timeIntervalSince(self.lastHeard) > interval * 2.5 {
                self.fail(OrcaLinkError.timedOut("keepalive (no pong or frame for \(Int(interval * 2.5)) s)"))
                return
            }
            let md = NWProtocolWebSocket.Metadata(opcode: .ping)
            md.setPongHandler(self.queue) { [weak self] err in if err == nil { self?.lastHeard = Date() } }
            let ctx = NWConnection.ContentContext(identifier: "ping", metadata: [md])
            self.nw?.send(content: Data(), contentContext: ctx, isComplete: true, completion: .idempotent)
        }
        t.resume()
        pingTimer = t
    }

    private func fail(_ error: Error) {
        guard state != .closed else { return }
        let wasReady = state == .ready
        state = .closed
        closeError = error
        pingTimer?.cancel(); pingTimer = nil
        nw?.stateUpdateHandler = nil
        nw?.cancel()
        if let c = connectContinuation { connectContinuation = nil; c.resume(throwing: error) }
        router.failAll(RPCError.closed(String(describing: error)))
        if wasReady { onClose?(error) }
    }

    // MARK: Requests

    /// Closes the socket; every pending call and subscription ends with `remote_runtime_unavailable`.
    public func close() {
        queue.async {
            guard self.state != .closed else { return }
            let md = NWProtocolWebSocket.Metadata(opcode: .close)
            md.closeCode = .protocolCode(.normalClosure)
            let ctx = NWConnection.ContentContext(identifier: "close", metadata: [md])
            self.nw?.send(content: nil, contentContext: ctx, isComplete: true, completion: .idempotent)
            self.fail(OrcaLinkError.closedByHost(code: 1000, stage: "close (by client)"))
        }
    }

    public var isOpen: Bool { queue.sync { state == .ready } }

    /// One request and its reply envelope; a host error is thrown as `RPCError`.
    public func callEnvelope(_ method: String, params: Any? = nil, timeout: TimeInterval = 30, id: String = UUID().uuidString.lowercased()) async throws -> RPCEnvelope {
        let text = RPCFrame.request(id: id, deviceToken: credential.deviceToken, method: method, params: params)
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<RPCEnvelope, Error>) in
            queue.async {
                guard self.state == .ready else {
                    return cont.resume(throwing: RPCError.closed(self.closeError.map { String(describing: $0) } ?? "The connection is not open."))
                }
                let timer = DispatchWorkItem { [weak self] in
                    if let done = self?.router.cancelReply(id) { done(.failure(.timeout(method))) }
                }
                self.router.expectReply(id) { result in
                    timer.cancel()
                    switch result {
                    case .success(let env): cont.resume(returning: env)
                    case .failure(let err): cont.resume(throwing: err)
                    }
                }
                self.queue.asyncAfter(deadline: .now() + timeout, execute: timer)
                do {
                    self.send(text: try self.session.sealText(text))
                } catch {
                    if let done = self.router.cancelReply(id) { timer.cancel(); done(.failure(RPCError.closed("seal failed"))) }
                }
            }
        }
    }

    /// One request's result. A reply too large for one frame (`reply_staged`) is read back in parts.
    public func call(_ method: String, params: Any? = nil, timeout: TimeInterval = 30) async throws -> LinkJSON {
        let id = UUID().uuidString.lowercased()
        do {
            return try await callEnvelope(method, params: params, timeout: timeout, id: id).result
        } catch let e as RPCError where e.code == StagedReply.stagedCode {
            return try await StagedReply.read(handle: e.data, requestId: id) { replyId, offset in
                try await self.call(StagedReply.readMethod, params: ["replyId": replyId, "offset": offset], timeout: timeout)
            }
        }
    }

    /// Starts a streaming request. Cancel it (or close the connection) to stop; for `agentSession.subscribe` also
    /// send `agentSession.unsubscribe` so the host drops its reader at once.
    public func subscribe(_ method: String, params: Any? = nil) -> LinkSubscription {
        let id = UUID().uuidString.lowercased()
        var continuation: AsyncThrowingStream<LinkJSON, Error>.Continuation!
        let events = AsyncThrowingStream<LinkJSON, Error>(bufferingPolicy: .bufferingNewest(4096)) { continuation = $0 }
        let cont = continuation!
        let text = RPCFrame.request(id: id, deviceToken: credential.deviceToken, method: method, params: params)
        let cancel: () -> Void = { [weak self] in
            self?.queue.async { self?.router.cancelStream(id) }
            cont.finish()
        }
        cont.onTermination = { [weak self] _ in self?.queue.async { self?.router.cancelStream(id) } }
        queue.async {
            guard self.state == .ready else {
                return cont.finish(throwing: RPCError.closed(self.closeError.map { String(describing: $0) } ?? "The connection is not open."))
            }
            self.router.expectStream(id) { item in
                switch item {
                case .frame(let j): cont.yield(j)
                case .end: cont.finish()
                case .failed(let e): cont.finish(throwing: e)
                }
            }
            do { self.send(text: try self.session.sealText(text)) } catch { self.router.cancelStream(id); cont.finish(throwing: error) }
        }
        return LinkSubscription(id: id, method: method, events: events, onCancel: cancel)
    }
}

/// Large replies (client capability `rpc.staged-reply.v1`): the host answers `reply_staged` with
/// `{replyId, length}` and the reply's JSON text is read with `rpc.readStagedReply {replyId, offset}`.
/// `length` and offsets count UTF-16 code units, as JavaScript strings do.
enum StagedReply {
    static let stagedCode = "reply_staged"
    static let readMethod = "rpc.readStagedReply"
    static let maxLength = 64 * 1024 * 1024

    static func read(handle: LinkJSON, requestId: String, readPart: (String, Int) async throws -> LinkJSON) async throws -> LinkJSON {
        let replyId = handle["replyId"].string
        let length = Int(handle["length"].int)
        guard !replyId.isEmpty, length > 0, length <= maxLength else {
            throw RPCError(code: "invalid_runtime_response", message: "Invalid staged reply handle.")
        }
        var parts: [String] = []
        var offset = 0
        while offset < length {
            let part = try await readPart(replyId, offset)
            let text = part["text"].string
            let units = text.utf16.count
            guard units > 0, offset + units <= length else {
                throw RPCError(code: "invalid_runtime_response", message: "Invalid staged reply part.")
            }
            parts.append(text)
            offset += units
        }
        guard case .envelope(let env) = RPCFrame.parse(parts.joined()), env.id == requestId else {
            throw RPCError(code: "invalid_runtime_response", message: "Invalid staged reply.")
        }
        if let e = env.error { throw e }
        return env.result
    }
}
