import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

// Opening an agent in THIS Mac's Orca window, also when it lives on a paired Orca server: the local
// runtime's `terminal.reveal` RPC over its Unix socket (the call Orca's own CLI makes in
// `paired-terminal-desktop-reveal.js`). Requests are newline-delimited JSON `{id, authToken, method, params}`.

/// What `terminal.reveal` needs to show one agent.
public struct RevealTarget: Equatable, Sendable {
    public var worktreeId: String
    public var tabId: String
    public var leafId: String
    /// `local`, or `runtime:<environment id>` for a paired server.
    public var executionHostId: String
}

/// `encodeURIComponent`, as Orca builds `runtime:<id>`.
func encodeURIComponent(_ s: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-_.!~*'()")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
}

public func runtimeExecutionHostId(environmentId: String?) -> String {
    guard let id = environmentId, !id.isEmpty else { return "local" }
    return "runtime:\(encodeURIComponent(id))"
}

/// The pane key is `<tabId>:<leafId>` (a chat's tab is `structured-agent-session-<orcaSessionId>`).
public func splitPaneKey(_ paneKey: String) -> (tabId: String, leafId: String)? {
    guard let i = paneKey.lastIndex(of: ":") else { return nil }
    let tab = String(paneKey[..<i]), leaf = String(paneKey[paneKey.index(after: i)...])
    return tab.isEmpty || leaf.isEmpty ? nil : (tab, leaf)
}

public func revealTarget(workspace w: BoardWorkspace, agent a: BoardAgent?) -> RevealTarget? {
    guard let key = a?.paneKey, let pane = splitPaneKey(key), !w.worktreeId.isEmpty else { return nil }
    return RevealTarget(worktreeId: w.worktreeId, tabId: pane.tabId, leafId: pane.leafId,
                        executionHostId: runtimeExecutionHostId(environmentId: w.environmentId))
}

/// A workspace with no agent to reveal: `terminal.reveal` with a placeholder tab. Orca switches the window to the
/// workspace first (also a paired server's, as `runtime:<id>`) and keeps showing its own tabs, since the placeholder
/// matches none. Nil for the floating workspace and when the server did not give a worktree id.
public func workspaceFocusTarget(_ w: BoardWorkspace) -> RevealTarget? {
    guard !w.floating, !w.worktreeId.isEmpty else { return nil }
    return RevealTarget(worktreeId: w.worktreeId, tabId: "agent-board-focus", leafId: "agent-board-focus",
                        executionHostId: runtimeExecutionHostId(environmentId: w.environmentId))
}

/// Selecting a chat's tab. `terminal.reveal` only focuses terminal panes: for a chat it switches the window to the
/// workspace and leaves whatever tab was showing. `session.tabs.activate` (what Orca's phone client sends) selects the
/// chat's tab on the host that owns the workspace. `navigation` says whose view follows: `host` moves that host's own
/// window (this computer's, for its own chats; it follows only while it is on that workspace, so the board switches the
/// workspace first), `clients` moves the views paired to that host (a desktop window viewing a paired server's
/// workspace keeps the selection while elsewhere, so the board selects first and switches after, with no flash).
/// A server that advertises `serverLayoutCapability` draws its paired desktops from its own layout: their windows pick
/// their own tab there and ignore `clients`, and nothing outside Orca can pick it, so the board does not ask.
public struct ChatTabRequest: Equatable, Sendable {
    public static let method = "session.tabs.activate"
    /// A paired server whose desktops draw its workspaces from its layout (`layout.remoteClient.v1`).
    public static let serverLayoutCapability = "layout.remoteClient.v1"
    /// A workspace selector, `id:<worktreeId>`.
    public var worktree: String
    /// `agent-session:<orca session id>`.
    public var tabId: String
    /// `host` for this Mac's chats, `clients` for a paired server's.
    public var navigation: String

    public var params: [String: String] { ["worktree": worktree, "tabId": tabId, "navigation": navigation] }
    /// Remote chats are selected before the window switches to their workspace; local ones after.
    public var selectsBeforeSwitch: Bool { navigation == "clients" }
}

/// The request selecting a chat's tab; nil for terminal agents (`terminal.reveal` focuses their pane), the floating
/// workspace, and chats without a worktree or Orca session id.
public func chatTabRequest(workspace w: BoardWorkspace, agent a: BoardAgent?) -> ChatTabRequest? {
    guard let a, a.kind == .chat, !w.floating, !w.worktreeId.isEmpty, let ref = orcaSessionRef(a) else { return nil }
    return ChatTabRequest(worktree: "id:\(w.worktreeId)", tabId: "agent-session:\(ref.dropFirst(ORCA_SESSION_PREFIX.count))",
                          navigation: w.env == "local" ? "host" : "clients")
}

/// What became of a chat-tab selection. The reply's tab list is not read: over the runtime socket it can still be the
/// list from before the selection, so "selected" means the host found the tab and took the request.
public enum TabSelectOutcome: Equatable, Sendable {
    case selected
    /// Not sent: the paired server's desktops pick their own tab (`ChatTabRequest.serverLayoutCapability`).
    case windowPicksTab
    case failed(code: String, message: String)

    public var ok: Bool { self == .selected }
    public var summary: String {
        switch self {
        case .selected: return "session.tabs.activate: ok"
        case .windowPicksTab: return "session.tabs.activate: not sent (\(ChatTabRequest.serverLayoutCapability))"
        case .failed(let c, let m): return "session.tabs.activate: \(c): \(m)"
        }
    }
}

public enum RevealOutcome: Equatable, Sendable {
    case navigated
    case notNavigated(String?)
    case failed(code: String, message: String)

    public var ok: Bool { self == .navigated }
    /// The reply as the user reads it.
    public var summary: String {
        switch self {
        case .navigated: return "reveal.navigated: true"
        case .notNavigated(let r): return "reveal.navigated: false" + (r.map { " (\($0))" } ?? "")
        case .failed(let c, let m): return "\(c): \(m)"
        }
    }
}

public enum RevealCodec {
    /// One request line, newline-terminated.
    public static func encode(id: String, authToken: String, target: RevealTarget) throws -> Data {
        try encode(id: id, authToken: authToken, method: "terminal.reveal",
                   params: ["worktreeId": target.worktreeId, "tabId": target.tabId, "leafId": target.leafId,
                            "executionHostId": target.executionHostId])
    }

    /// Any method, one line.
    public static func encode(id: String, authToken: String, method: String, params: [String: Any]) throws -> Data {
        let msg: [String: Any] = ["id": id, "authToken": authToken, "method": method, "params": params]
        var d = try JSONSerialization.data(withJSONObject: msg, options: [.withoutEscapingSlashes])
        d.append(0x0A)
        return d
    }

    /// A `session.tabs.activate` reply: `ok:true` is selected; `ok:false` (e.g. `tab_not_found`) is not.
    public static func decodeTabSelect(_ frame: Data, expectedId: String) -> TabSelectOutcome {
        guard let j = JSON.parse(frame), !j.object.isEmpty else {
            return .failed(code: "invalid_runtime_response", message: "The Orca runtime returned an invalid response frame.")
        }
        if j["id"].string != expectedId {
            return .failed(code: "invalid_runtime_response", message: "The Orca runtime returned a mismatched response id.")
        }
        if j["ok"].raw as? Bool == true { return .selected }
        let e = j["error"]
        return .failed(code: e["code"].optString ?? "error", message: e["message"].optString ?? "Orca refused the request")
    }

    public static func isKeepalive(_ frame: Data) -> Bool { JSON.parse(frame)?["_keepalive"].isNull == false }

    /// A response frame: `result.reveal.navigated`, or `ok:false` with an error. Checks the request id.
    public static func decode(_ frame: Data, expectedId: String) -> RevealOutcome {
        guard let j = JSON.parse(frame), !j.object.isEmpty else {
            return .failed(code: "invalid_runtime_response", message: "The Orca runtime returned an invalid response frame.")
        }
        if j["id"].string != expectedId {
            return .failed(code: "invalid_runtime_response", message: "The Orca runtime returned a mismatched response id.")
        }
        if j["ok"].raw as? Bool == false {
            let e = j["error"]
            return .failed(code: e["code"].optString ?? "error", message: e["message"].optString ?? "Orca refused the request")
        }
        let reveal = j["result"]["reveal"]
        if reveal["navigated"].isTrue { return .navigated }
        return .notNavigated(reveal["reason"].optString ?? reveal["error"].optString ?? reveal["message"].optString)
    }
}

/// `~/Library/Application Support/orca/orca-runtime.json`: the socket and the auth token.
/// The token is only ever held here and written to the socket: never printed or stored.
public struct RuntimeMetadata: CustomStringConvertible, CustomDebugStringConvertible, @unchecked Sendable {
    public let endpoint: String
    public let runtimeId: String?
    let authToken: String

    public init(endpoint: String, runtimeId: String?, authToken: String) {
        self.endpoint = endpoint; self.runtimeId = runtimeId; self.authToken = authToken
    }

    public static func load(path: String = "\(OrcaCLI.userDataDir)/orca-runtime.json") -> RuntimeMetadata? {
        guard let d = FileManager.default.contents(atPath: path), let j = JSON.parse(d) else { return nil }
        guard let t = j["transports"].array.first(where: { $0["kind"].string == "unix" }), let ep = t["endpoint"].optString,
              let token = j["authToken"].optString else { return nil }
        return RuntimeMetadata(endpoint: ep, runtimeId: j["runtimeId"].optString, authToken: token)
    }
    public var description: String { "RuntimeMetadata(endpoint: \(endpoint), authToken: <redacted>)" }
    public var debugDescription: String { description }
}

public protocol RuntimeTransport: Sendable {
    /// Writes `request` and returns the frames read until the first non-keepalive one (inclusive).
    func roundTrip(_ request: Data, endpoint: String, timeout: TimeInterval) throws -> [Data]
}

public struct TransportError: Error, CustomStringConvertible { public let description: String
    public init(_ d: String) { description = d } }

/// POSIX `AF_UNIX` socket, blocking, with send/receive timeouts.
public struct UnixSocketTransport: RuntimeTransport {
    public init() {}

    /// The socket's folder must be private to this user, or the token could go to a planted listener.
    static func directoryIsTrusted(_ endpoint: String) -> Bool {
        let dir = (endpoint as NSString).deletingLastPathComponent
        var st = stat()
        guard stat(dir, &st) == 0 else { return false }
        return st.st_uid == getuid() && (st.st_mode & 0o022) == 0
    }

    public func roundTrip(_ request: Data, endpoint: String, timeout: TimeInterval) throws -> [Data] {
        guard Self.directoryIsTrusted(endpoint) else { throw TransportError("Orca runtime socket directory is not private to this user.") }
        #if canImport(Darwin)
        let streamType = SOCK_STREAM
#else
        let streamType = Int32(SOCK_STREAM.rawValue)
#endif
        let fd = socket(AF_UNIX, streamType, 0)
        guard fd >= 0 else { throw TransportError("could not create a socket") }
        defer { close(fd) }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
#if canImport(Darwin)
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
#endif

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(endpoint.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { throw TransportError("socket path too long") }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            for (i, b) in bytes.enumerated() { buf[i] = b }
            buf[bytes.count] = 0
        }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let rc = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, len) } }
        guard rc == 0 else { throw TransportError("This Mac could not connect to Orca (is it running?)") }

        try request.withUnsafeBytes { raw in
            var off = 0
            while off < raw.count {
#if canImport(Darwin)
                let n = write(fd, raw.baseAddress! + off, raw.count - off)
#else
                let n = send(fd, raw.baseAddress! + off, raw.count - off, Int32(MSG_NOSIGNAL))
#endif
                if n <= 0 { throw TransportError("could not write to Orca") }
                off += n
            }
        }
        var frames: [Data] = []
        var pending = Data()
        var buf = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = read(fd, &buf, buf.count)
            if n == 0 { throw TransportError("Orca closed the connection before responding.") }
            if n < 0 { throw TransportError(errno == EAGAIN || errno == EWOULDBLOCK ? "Timed out waiting for the Orca runtime to respond." : "could not read from Orca") }
            pending.append(buf, count: n)
            while let nl = pending.firstIndex(of: 0x0A) {
                let line = pending[pending.startIndex..<nl]
                pending = Data(pending[pending.index(after: nl)...])
                if line.allSatisfy({ $0 == 0x20 || $0 == 0x0D }) { continue }
                frames.append(Data(line))
                if !RevealCodec.isKeepalive(Data(line)) { return frames }
            }
        }
    }
}

/// Reveals agents in this Mac's Orca window through the local runtime.
public final class RevealClient: @unchecked Sendable {
    private let metadata: @Sendable () -> RuntimeMetadata?
    private let transport: RuntimeTransport
    private let makeId: @Sendable () -> String
    public var timeout: TimeInterval = 8

    public init(metadata: @escaping @Sendable () -> RuntimeMetadata? = { RuntimeMetadata.load() },
                transport: RuntimeTransport = UnixSocketTransport(),
                makeId: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() }) {
        self.metadata = metadata; self.transport = transport; self.makeId = makeId
    }

    public func reveal(_ target: RevealTarget) async -> RevealOutcome {
        let r = await roundTrip(method: "terminal.reveal", params: ["worktreeId": target.worktreeId, "tabId": target.tabId,
                                                                     "leafId": target.leafId, "executionHostId": target.executionHostId])
        switch r {
        case .failure(let e): return .failed(code: e.code, message: e.message)
        case .success(let (frame, id)): return RevealCodec.decode(frame, expectedId: id)
        }
    }

    /// Selects a chat's tab on this Mac's own Orca (`ChatTabRequest`, navigation `host`).
    public func selectTab(_ r: ChatTabRequest) async -> TabSelectOutcome {
        switch await roundTrip(method: ChatTabRequest.method, params: r.params) {
        case .failure(let e): return .failed(code: e.code, message: e.message)
        case .success(let (frame, id)): return RevealCodec.decodeTabSelect(frame, expectedId: id)
        }
    }

    /// Any request on this computer's Orca: nil when it answered `ok`, else its error.
    public func call(_ method: String, params: [String: Any]) async -> String? {
        switch await roundTrip(method: method, params: params) {
        case .failure(let e): return e.message
        case .success(let (frame, id)):
            if case .failed(_, let message) = RevealCodec.decodeTabSelect(frame, expectedId: id) { return message }
            return nil
        }
    }

    struct CallError: Error { let code: String; let message: String }

    /// One request; the reply frame and the request id it must carry.
    private func roundTrip(method: String, params: [String: Any]) async -> Result<(Data, String), CallError> {
        let metadata = self.metadata, transport = self.transport, id = makeId(), timeout = self.timeout
        return await Task.detached {
            guard let meta = metadata() else {
                return .failure(CallError(code: "runtime_unavailable", message: "Orca is not running (no runtime metadata)."))
            }
            do {
                let req = try RevealCodec.encode(id: id, authToken: meta.authToken, method: method, params: params)
                let frames = try transport.roundTrip(req, endpoint: meta.endpoint, timeout: timeout)
                guard let last = frames.last else { return .failure(CallError(code: "runtime_unavailable", message: "Orca did not answer.")) }
                return .success((last, id))
            } catch {
                return .failure(CallError(code: "runtime_unavailable", message: "\(error)"))
            }
        }.value
    }
}
