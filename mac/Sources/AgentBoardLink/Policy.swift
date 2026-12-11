import Foundation

// The connection layer's rules, pure and clock-free so they can be tested: the per-host connection state
// machine with exponential backoff, which path (OrcaLink or the CLI) reads a host, and the debounce window that
// turns a burst of status events into one refetch.

// MARK: Backoff

/// Exponential backoff: `baseMs`, doubling per attempt up to `maxMs`, with ±`jitter` spread so hosts that dropped
/// together do not redial in step.
public struct Backoff: Equatable, Sendable {
    public var baseMs = 1_000
    public var maxMs = 60_000
    public var jitter = 0.2
    public init(baseMs: Int = 1_000, maxMs: Int = 60_000, jitter: Double = 0.2) {
        self.baseMs = baseMs; self.maxMs = maxMs; self.jitter = jitter
    }

    /// The wait before attempt `attempt` (1 is the first retry). `random` is in 0...1 (0.5 means no jitter).
    public func delayMs(attempt: Int, random: Double) -> Int {
        let n = max(1, attempt)
        let raw = Double(baseMs) * pow(2, Double(min(n - 1, 30)))
        let capped = min(Double(maxMs), raw)
        let spread = 1 + jitter * (min(1, max(0, random)) * 2 - 1)
        return max(0, Int(capped * spread))
    }
}

// MARK: Connection state machine

/// Why a dial or a live connection failed, in the kinds the machine treats differently.
public enum LinkFailure: Equatable, Sendable {
    /// Unreachable, timed out, closed: retry with backoff.
    case network(String)
    /// The host said no (revoked device, unknown token, another host key, another runtime): retry rarely.
    case refused(String)

    public var reason: String { switch self { case .network(let r), .refused(let r): return r } }
}

/// Where one host's OrcaLink connection stands.
public enum LinkPhase: Equatable, Sendable {
    /// No credential for this host in the Keychain: the CLI reads it.
    case unpaired
    /// Dialling. `attempt` 1 is the first dial after start or pairing.
    case connecting(attempt: Int)
    case connected
    /// Lost or failed; the next dial is in `retryMs`.
    case waiting(attempt: Int, retryMs: Int, reason: String)
    /// The host refused this device; retried rarely in case it was transient. Pair again to fix.
    case refused(reason: String, retryMs: Int)
    case stopped

    public var isConnected: Bool { self == .connected }
    /// Paired but not connected after having tried: the health strip shows the host as degraded.
    public var isDown: Bool {
        switch self {
        case .waiting, .refused: return true
        case .connecting(let a): return a > 1
        default: return false
        }
    }
}

/// The per-host connection state machine. Events in, effects out; the owner performs the effects.
public struct LinkMachine: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case credentialFound, credentialRemoved
        case dialSucceeded, dialFailed(LinkFailure)
        case closed(LinkFailure)
        case retryDue
        case stop
    }

    public enum Effect: Equatable, Sendable {
        case dial
        case scheduleRetry(ms: Int)
        case subscribe
        case teardown
    }

    public private(set) var phase: LinkPhase = .unpaired
    /// Failed dials since the last good connection.
    public private(set) var failures = 0
    public private(set) var everConnected = false
    public var backoff: Backoff
    /// The wait after a refusal (a revoked device does not come back on its own).
    public var refusedRetryMs = 5 * 60_000

    public init(backoff: Backoff = Backoff()) { self.backoff = backoff }

    public mutating func handle(_ e: Event, random: Double = 0.5) -> [Effect] {
        switch (e, phase) {
        case (.stop, _):
            phase = .stopped
            return [.teardown]
        case (.credentialRemoved, _):
            phase = .unpaired
            failures = 0
            return [.teardown]
        case (_, .stopped):
            return []
        case (.credentialFound, .unpaired), (.credentialFound, .refused):
            failures = 0
            phase = .connecting(attempt: 1)
            return [.teardown, .dial]
        case (.credentialFound, _):
            return []
        case (.dialSucceeded, .connecting):
            phase = .connected
            failures = 0
            everConnected = true
            return [.subscribe]
        case (.dialFailed(let f), .connecting):
            failures += 1
            return fail(f, random: random)
        case (.closed(let f), .connected):
            failures = 1
            var fx: [Effect] = [.teardown]
            fx += fail(f, random: random)
            return fx
        case (.retryDue, .waiting), (.retryDue, .refused):
            phase = .connecting(attempt: failures + 1)
            return [.dial]
        default:
            // Late or duplicate events (a close after a stop, a retry after a new pairing) change nothing.
            return []
        }
    }

    private mutating func fail(_ f: LinkFailure, random: Double) -> [Effect] {
        switch f {
        case .network(let why):
            let ms = backoff.delayMs(attempt: failures, random: random)
            phase = .waiting(attempt: failures, retryMs: ms, reason: why)
            return [.scheduleRetry(ms: ms)]
        case .refused(let why):
            phase = .refused(reason: why, retryMs: refusedRetryMs)
            return [.scheduleRetry(ms: refusedRetryMs)]
        }
    }
}

// MARK: Source selection

/// Why a host is read through the CLI this time.
public enum CliReason: String, Equatable, Sendable {
    case notPaired, connecting, reconnecting, refused, unsupported, readFailed, stopped
}

public enum ReadSource: Equatable, Sendable {
    case link
    case cli(CliReason)
    public var isLink: Bool { self == .link }
}

/// Which path reads a host now. `unsupported`: the host answered `method_not_found` for a read the board needs
/// (checked again on the next connection).
public func readSource(_ phase: LinkPhase, unsupported: Bool) -> ReadSource {
    switch phase {
    case .connected: return unsupported ? .cli(.unsupported) : .link
    case .unpaired: return .cli(.notPaired)
    case .connecting(let a): return .cli(a > 1 ? .reconnecting : .connecting)
    case .waiting: return .cli(.reconnecting)
    case .refused: return .cli(.refused)
    case .stopped: return .cli(.stopped)
    }
}

/// Whether the CLI read of a paired host counts as degraded (its OrcaLink should be up and is not).
public func linkDownForHealth(_ source: ReadSource) -> Bool {
    switch source {
    case .cli(.reconnecting), .cli(.refused), .cli(.readFailed): return true
    default: return false
    }
}

// MARK: Polling

/// The fixed poll (0.9.1, no setting): a host whose OrcaLink pushes changes is read on each push and by a safety
/// poll every 60 s; every other host (the CLI fallback, or a link without push) every 15 s.
public enum PollPolicy {
    public static let tickSeconds = 15
    public static let safetySeconds = 60

    /// What one tick reads, `sinceFull` seconds after the last full read: nil means every host; otherwise only
    /// these hosts (empty: nothing).
    public static func due(hosts: [String], pushed: Set<String>, sinceFull: Double) -> Set<String>? {
        // Half a second of slack, so a 60 s safety poll does not slip to the next tick.
        if sinceFull >= Double(safetySeconds) - 0.5 || pushed.isEmpty { return nil }
        return Set(hosts.filter { !pushed.contains($0) })
    }
}

// MARK: Debounce

/// Collects keys (hosts) that changed and says when to act: `quietMs` after the last change, but never later
/// than `maxWaitMs` after the first, so a host that streams events constantly still refreshes.
public struct DebounceWindow: Equatable, Sendable {
    public var quietMs: Int64
    public var maxWaitMs: Int64
    public private(set) var pending: Set<String> = []
    public private(set) var firstAt: Int64?
    public private(set) var lastAt: Int64?

    public init(quietMs: Int64 = 400, maxWaitMs: Int64 = 1_500) { self.quietMs = quietMs; self.maxWaitMs = maxWaitMs }

    public mutating func add(_ key: String, at now: Int64) {
        pending.insert(key)
        if firstAt == nil { firstAt = now }
        lastAt = now
    }

    /// When the pending keys are due, or nil when nothing is pending.
    public var dueAt: Int64? {
        guard let f = firstAt, let l = lastAt else { return nil }
        return min(l + quietMs, f + maxWaitMs)
    }

    /// The pending keys if they are due at `now` (and clears them), else nil.
    public mutating func take(at now: Int64) -> Set<String>? {
        guard let due = dueAt, now >= due else { return nil }
        let out = pending
        pending = []; firstAt = nil; lastAt = nil
        return out
    }
}

/// Drives a `DebounceWindow` with real time: `signal(key)` from any thread; `fire` runs on the main actor with the
/// keys that changed.
public final class Debouncer: @unchecked Sendable {
    private let lock = NSLock()
    private var window: DebounceWindow
    private var timer: Task<Void, Never>?
    private let fire: @Sendable (Set<String>) async -> Void

    public init(quietMs: Int64 = 400, maxWaitMs: Int64 = 1_500, fire: @escaping @Sendable (Set<String>) async -> Void) {
        window = DebounceWindow(quietMs: quietMs, maxWaitMs: maxWaitMs)
        self.fire = fire
    }

    static func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    public func signal(_ key: String) {
        lock.lock()
        window.add(key, at: Self.nowMs())
        let due = window.dueAt ?? Self.nowMs()
        timer?.cancel()
        timer = Task { [weak self] in
            let wait = max(0, due - Self.nowMs())
            try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000)
            if Task.isCancelled { return }
            await self?.flush()
        }
        lock.unlock()
    }

    private func flush() async {
        let keys = lock.withLock { window.take(at: Self.nowMs() + 1) }
        if let keys, !keys.isEmpty { await fire(keys) }
    }
}
