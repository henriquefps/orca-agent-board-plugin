import Foundation

/// A tolerant read-only view over the host's JSON (fields come and go between Orca releases): every accessor
/// returns a neutral value instead of throwing. `raw` is what JSONSerialization produced.
public struct LinkJSON: @unchecked Sendable, CustomStringConvertible {
    public let raw: Any?
    public init(_ raw: Any?) { self.raw = raw }

    public subscript(_ key: String) -> LinkJSON { LinkJSON((raw as? [String: Any])?[key]) }
    public var array: [LinkJSON] { ((raw as? [Any]) ?? []).map { LinkJSON($0) } }
    public var object: [String: Any] { (raw as? [String: Any]) ?? [:] }
    public var isNull: Bool { raw == nil || raw is NSNull }
    public var string: String { (raw as? String) ?? "" }
    public var optString: String? { let s = string; return s.isEmpty ? nil : s }
    public var int: Int64 { JSONText.int(raw).map(Int64.init) ?? Int64((raw as? NSNumber)?.doubleValue ?? 0) }
    public var isTrue: Bool { JSONText.isTrue(raw) }
    /// A JSON boolean, or nil for anything else (numbers included).
    public var optBool: Bool? { (raw as? NSNumber).flatMap { JSONText.isBoolean($0) ? $0.boolValue : nil } }
    public var description: String { raw.map { JSONText.encode($0) } ?? "null" }
}

/// An error the host answered (`{ok: false, error: {code, message, data}}`) or one OrcaLink raised.
public struct RPCError: Error, CustomStringConvertible, Sendable {
    public var code: String
    public var message: String
    public var data: LinkJSON
    public init(code: String, message: String, data: LinkJSON = LinkJSON(nil)) {
        self.code = code; self.message = message; self.data = data
    }
    public var description: String { "\(code): \(message)" }

    static func timeout(_ method: String) -> RPCError { RPCError(code: "runtime_timeout", message: "Timed out waiting for \(method).") }
    static func closed(_ why: String) -> RPCError { RPCError(code: "remote_runtime_unavailable", message: why) }
}

/// One reply envelope: `{id, ok: true, result, streaming?, _meta: {runtimeId}}` or `{id, ok: false, error, _meta?}`.
/// Unknown fields are ignored, as Orca's own envelope schema strips them.
public struct RPCEnvelope: @unchecked Sendable {
    public var id: String
    public var ok: Bool
    public var result: LinkJSON
    public var streaming: Bool
    public var error: RPCError?
    public var runtimeId: String?
}

enum RPCFrame {
    case keepalive
    case envelope(RPCEnvelope)
    case invalid(String)

    static func parse(_ text: String) -> RPCFrame {
        guard let o = JSONText.decodeObject(text) else { return .invalid("not a JSON object") }
        if JSONText.isTrue(o["_keepalive"]) { return .keepalive }
        guard let id = o["id"] as? String else { return .invalid("no id") }
        let meta = o["_meta"] as? [String: Any]
        let runtimeId = meta?["runtimeId"] as? String
        if JSONText.isTrue(o["ok"]) {
            return .envelope(RPCEnvelope(id: id, ok: true, result: LinkJSON(o["result"]), streaming: JSONText.isTrue(o["streaming"]),
                                         error: nil, runtimeId: runtimeId))
        }
        guard let ok = o["ok"] as? NSNumber, JSONText.isBoolean(ok), !ok.boolValue,
              let e = o["error"] as? [String: Any], let code = e["code"] as? String else { return .invalid("bad envelope") }
        let err = RPCError(code: code, message: (e["message"] as? String) ?? code, data: LinkJSON(e["data"]))
        return .envelope(RPCEnvelope(id: id, ok: false, result: LinkJSON(nil), streaming: false, error: err, runtimeId: runtimeId))
    }

    /// A request as Orca's clients serialize it. `params` is left out when nil (JSON.stringify drops undefined).
    static func request(id: String, deviceToken: String, method: String, params: Any?) -> String {
        var o: [String: Any] = ["id": id, "deviceToken": deviceToken, "method": method]
        if let params { o["params"] = params }
        return JSONText.encode(o)
    }
}

/// Routes reply envelopes to whoever asked: one unary waiter per request id, or one stream per subscription id.
/// Not thread-safe: the connection calls it on its own serial queue.
final class RPCRouter {
    typealias Unary = (Result<RPCEnvelope, RPCError>) -> Void
    enum StreamItem { case frame(LinkJSON), end, failed(RPCError) }
    typealias StreamSink = (StreamItem) -> Void

    private var unary: [String: Unary] = [:]
    private var streams: [String: StreamSink] = [:]
    private(set) var keepalives = 0
    private(set) var strays = 0
    private(set) var invalid = 0

    var pendingCount: Int { unary.count + streams.count }

    func expectReply(_ id: String, _ done: @escaping Unary) { unary[id] = done }
    func expectStream(_ id: String, _ sink: @escaping StreamSink) { streams[id] = sink }
    func cancelReply(_ id: String) -> Unary? { unary.removeValue(forKey: id) }
    func cancelStream(_ id: String) { streams[id] = nil }
    func hasStream(_ id: String) -> Bool { streams[id] != nil }

    /// Delivers one decrypted text frame.
    func handle(_ text: String) {
        switch RPCFrame.parse(text) {
        case .keepalive:
            keepalives += 1
        case .invalid:
            invalid += 1
        case .envelope(let env):
            if let done = unary.removeValue(forKey: env.id) {
                done(env.ok ? .success(env) : .failure(env.error!))
            } else if let sink = streams[env.id] {
                if !env.ok {
                    streams[env.id] = nil
                    sink(.failed(env.error!))
                } else if !env.streaming {
                    // A handler that returned without streaming (the subscription closed at once).
                    streams[env.id] = nil
                    if !env.result.isNull { sink(.frame(env.result)) }
                    sink(.end)
                } else {
                    sink(.frame(env.result))
                    if env.result["type"].string == "end" {
                        streams[env.id] = nil
                        sink(.end)
                    }
                }
            } else {
                strays += 1
            }
        }
    }

    func failAll(_ error: RPCError) {
        let u = unary, s = streams
        unary = [:]; streams = [:]
        for (_, done) in u { done(.failure(error)) }
        for (_, sink) in s { sink(.failed(error)) }
    }
}
