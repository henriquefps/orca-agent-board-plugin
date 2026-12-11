import AgentBoardCore
import Foundation
import OrcaLink

/// What one frame of `agentSession.subscribe` says: the suggestion (set, cleared or not mentioned) and whether the
/// chat is working, when the frame tells.
public struct SuggestionFrame: Equatable, Sendable {
    public var change: SuggestionChange
    public var working: Bool?

    /// Frames: a `snapshot` first, then `batch` frames; `promptSuggestion: {id, text}` sets it, `null` clears it.
    /// `working` sits on the frame, or inside `batch`, `snapshot` or `page`. A frame without either says nothing.
    public static func parse(_ f: LinkJSON) -> SuggestionFrame {
        var change = SuggestionChange.unchanged
        if f.object.keys.contains("promptSuggestion") {
            let s = f["promptSuggestion"]
            if s.isNull { change = .cleared }
            else if let id = s["id"].optString { change = .set(id: id, text: s["text"].string) }
            else { change = .cleared }
        }
        if f["type"].string == "end" { change = .cleared }
        return SuggestionFrame(change: change, working: workingState(f))
    }

    /// The frame with every text replaced by its length (the suggestion by its id and length), arrays cut to two
    /// items and nesting to five levels: its shape only, for test fixtures (`AGENTBOARD_SUGGESTION_RECORD`).
    public static func redacted(_ f: LinkJSON) -> Any { redact(f.raw, key: "", depth: 0) }

    private static let keptStrings: Set<String> = ["type", "sessionId", "epoch", "kind", "status", "role", "stage", "state"]
    private static func redact(_ v: Any?, key: String, depth: Int) -> Any {
        guard let v, !(v is NSNull) else { return NSNull() }
        if depth > 5 { return "<…>" }
        if let d = v as? [String: Any] {
            if key == "promptSuggestion" {
                return ["id": d["id"] ?? NSNull(), "text": "<\((d["text"] as? String)?.count ?? 0) chars>"]
            }
            var o: [String: Any] = [:]
            for (k, x) in d { o[k] = redact(x, key: k, depth: depth + 1) }
            return o
        }
        if let a = v as? [Any] { return a.prefix(2).map { redact($0, key: key, depth: depth + 1) } }
        if let s = v as? String { return keptStrings.contains(key) && s.count <= 64 ? s : "<\(s.count) chars>" }
        return v
    }

    static func workingState(_ f: LinkJSON) -> Bool? {
        for path in [["working"], ["batch", "working"], ["snapshot", "working"], ["page", "working"]] {
            var j = f
            for k in path { j = j[k] }
            if let b = j.raw as? NSNumber, CFGetTypeID(b) == CFBooleanGetTypeID() { return b.boolValue }
        }
        return nil
    }
}

/// What the reader tells the board about one chat.
public enum SuggestionEvent: Equatable, Sendable {
    /// A frame changed the suggestion or the working state. `latencyMs`: for a new suggestion, how long after the
    /// turn ended on this subscription it arrived (nil when the turn's end was not seen).
    case frame(SuggestionChange, working: Bool?, latencyMs: Int?)
    /// The subscription ended (removed, socket closed, refused): its suggestion can no longer be kept fresh.
    case ended
}

/// One open chat stream, as the reader sees it (a protocol-free pair so tests can play recorded frames).
public struct SuggestionStream: Sendable {
    public var events: AsyncThrowingStream<LinkJSON, Error>
    /// Stops the stream locally (the events end).
    public var cancel: @Sendable () -> Void
    /// Tells the host to drop this reader at once (`agentSession.unsubscribe`).
    public var unsubscribe: @Sendable () async -> Void
    public init(events: AsyncThrowingStream<LinkJSON, Error>, cancel: @escaping @Sendable () -> Void, unsubscribe: @escaping @Sendable () async -> Void) {
        self.events = events; self.cancel = cancel; self.unsubscribe = unsubscribe
    }
}

/// Keeps one `agentSession.subscribe` with `promptSuggestions` open per wanted chat, on the host's existing OrcaLink
/// connection (the 0.8.0 `HostLink`; the connection demultiplexes streams by request id), and nothing else.
/// `set` is the only control: it opens what is new and closes, with `agentSession.unsubscribe`, what is gone. A
/// stream that ends (socket closed on a reconnect, host refusal) leaves the set and is opened again by the next
/// `set`, except within `retryAfter` of a stream that ended before any frame.
public final class SuggestionReader: @unchecked Sendable {
    public typealias Opener = @Sendable (SuggestionTarget) async -> SuggestionStream?
    public typealias Sink = @Sendable (SuggestionTarget, SuggestionEvent) -> Void
    /// Optional sink for every frame, redacted (`SuggestionFrame.redacted`), for recording fixtures. Debug only.
    public nonisolated(unsafe) static var recordSink: (@Sendable (SuggestionTarget, Any) -> Void)?

    private struct Entry { var target: SuggestionTarget; var token: UUID; var task: Task<Void, Never> }
    private let lock = NSLock()
    private var active: [String: Entry] = [:]
    private var failedAt: [String: Date] = [:]
    private let open: Opener
    private let sink: Sink
    private let retryAfter: TimeInterval

    public init(retryAfter: TimeInterval = 30, open: @escaping Opener, sink: @escaping Sink) {
        self.open = open; self.sink = sink; self.retryAfter = retryAfter
    }

    /// The chats with a stream open (or opening).
    public var sessions: Set<String> { lock.withLock { Set(active.keys) } }
    public var count: Int { lock.withLock { active.count } }

    /// Makes the open streams match `targets` (already capped and ordered by the policy).
    public func set(_ targets: [SuggestionTarget]) {
        let want = Dictionary(targets.map { ($0.sessionId, $0) }, uniquingKeysWith: { a, _ in a })
        var stop: [String: Task<Void, Never>] = [:]
        lock.withLock {
            for (sid, e) in active where want[sid] != e.target {
                stop[sid] = e.task
                active[sid] = nil
            }
            let now = Date()
            for (sid, t) in want where active[sid] == nil {
                if let f = failedAt[sid], now.timeIntervalSince(f) < retryAfter { continue }
                failedAt[sid] = nil
                let token = UUID()
                // Waits for the same chat's previous stream to finish its unsubscribe, so it cannot drop this one.
                let previous = stop[sid]
                active[sid] = Entry(target: t, token: token, task: Task.detached { [weak self] in
                    _ = await previous?.value
                    await self?.run(t, token: token)
                })
            }
        }
        for t in stop.values { t.cancel() }
    }

    public func stopAll() { set([]) }

    private func run(_ t: SuggestionTarget, token: UUID) async {
        var frames = 0
        if !Task.isCancelled, let s = await open(t) {
            await withTaskCancellationHandler {
                var working: Bool?
                var endedAt: Date?
                do {
                    for try await f in s.events {
                        frames += 1
                        if let r = Self.recordSink { r(t, SuggestionFrame.redacted(f)) }
                        let p = SuggestionFrame.parse(f)
                        var latency: Int?
                        if let w = p.working {
                            if working == true && !w { endedAt = Date() }
                            if w { endedAt = nil }
                            working = w
                        }
                        if case .set = p.change, let e = endedAt { latency = Int(Date().timeIntervalSince(e) * 1000) }
                        if p.change != .unchanged || p.working != nil { sink(t, .frame(p.change, working: p.working, latencyMs: latency)) }
                    }
                } catch {}
            } onCancel: { s.cancel() }
            s.cancel()
            // Never unsubscribe a chat a newer stream reads (it would drop that reader on the host).
            if !lock.withLock({ active[t.sessionId] != nil && active[t.sessionId]?.token != token }) { await s.unsubscribe() }
        }
        let superseded: Bool = lock.withLock {
            if active[t.sessionId]?.token == token {
                active[t.sessionId] = nil
                if frames == 0 { failedAt[t.sessionId] = Date() }
            }
            return active[t.sessionId] != nil
        }
        // A newer stream reads this chat now: its frames, not this ending, decide the suggestion.
        if !superseded { sink(t, .ended) }
    }
}

extension SuggestionReader {
    /// The reader on the board's links: a chat's stream opens on its host's live connection, only when that host
    /// advertises `agent-session.prompt-suggestions.v1` (the subscribe params are strict: never sent otherwise).
    public convenience init(links: LinkManager, sink: @escaping Sink) {
        self.init(open: { [weak links] t in
            guard let links, let key = links.status(label: t.host)?.key, let l = links.link(key), let h = await l.handle,
                  h.connection.isOpen, h.connection.supports(HostCapability.promptSuggestions) else { return nil }
            let c = h.connection
            let (sub, declared) = c.subscribeSession(t.sessionId, promptSuggestions: true)
            guard declared else { sub.cancel(); return nil }
            return SuggestionStream(events: sub.events, cancel: { sub.cancel() }, unsubscribe: {
                if c.isOpen { await c.unsubscribeSession(t.sessionId) }
            })
        }, sink: sink)
    }
}
