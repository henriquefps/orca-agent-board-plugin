import Foundation

// The board's refresh cadence, pure and clock-free so it can be tested: which hosts a poll tick reads, the
// debounce window that turns a burst of status events into one refetch, and the queue of refreshes asked for while
// one runs.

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

/// Where `Debouncer` reads the time and waits; tests supply their own so they advance time explicitly.
public protocol DebounceClock: Sendable {
    func nowMs() -> Int64
    /// Returns once `nowMs() >= ms`, or throws when the task is cancelled.
    func sleep(untilMs ms: Int64) async throws
}

public struct SystemDebounceClock: DebounceClock {
    public init() {}
    public func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    public func sleep(untilMs ms: Int64) async throws {
        let wait = max(0, ms - nowMs())
        try await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000)
    }
}

/// Drives a `DebounceWindow` with real time: `signal(key)` from any thread; `fire` runs on the main actor with the
/// keys that changed.
public final class Debouncer: @unchecked Sendable {
    private let lock = NSLock()
    private var window: DebounceWindow
    private var timer: Task<Void, Never>?
    private let clock: DebounceClock
    private let fire: @Sendable (Set<String>) async -> Void

    public init(quietMs: Int64 = 400, maxWaitMs: Int64 = 1_500, clock: DebounceClock = SystemDebounceClock(),
                fire: @escaping @Sendable (Set<String>) async -> Void) {
        window = DebounceWindow(quietMs: quietMs, maxWaitMs: maxWaitMs)
        self.clock = clock
        self.fire = fire
    }

    public func signal(_ key: String) {
        lock.lock()
        let now = clock.nowMs()
        window.add(key, at: now)
        let due = window.dueAt ?? now
        timer?.cancel()
        timer = Task { [weak self, clock] in
            try? await clock.sleep(untilMs: due)
            if Task.isCancelled { return }
            await self?.flush()
        }
        lock.unlock()
    }

    private func flush() async {
        let keys = lock.withLock { window.take(at: clock.nowMs() + 1) }
        if let keys, !keys.isEmpty { await fire(keys) }
    }
}

// MARK: Refresh queue

/// What runs after a refresh ends: nothing, a read of every host, or a read of only these hosts.
public enum RefreshNext: Equatable, Sendable {
    case none
    case all
    case only(Set<String>)
}

/// One refresh at a time. A refresh asked for while one runs is queued: a full one wins over any partial ones, and
/// partial ones add up. The queued refresh runs right after the running one ends.
public struct RefreshQueue: Equatable, Sendable {
    public private(set) var running = false
    public private(set) var pendingFull = false
    public private(set) var pendingOnly: Set<String> = []
    public init() {}

    /// True: start the refresh now. False: it was queued behind the running one.
    public mutating func begin(only: Set<String>?) -> Bool {
        if running {
            if let only { pendingOnly.formUnion(only) } else { pendingFull = true }
            return false
        }
        running = true
        return true
    }

    /// Ends the running refresh and says what to run next (the queue is then empty).
    public mutating func end() -> RefreshNext {
        running = false
        if pendingFull { pendingFull = false; pendingOnly = []; return .all }
        if !pendingOnly.isEmpty { let next = pendingOnly; pendingOnly = []; return .only(next) }
        return .none
    }
}
