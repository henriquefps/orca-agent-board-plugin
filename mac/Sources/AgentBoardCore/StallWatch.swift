import Foundation

/// The decision half of the main-thread stall watchdog: given how long the main thread has been silent, say
/// whether to log now. One line per stall; the next one needs the main thread to answer in between.
public struct StallDetector {
    public let threshold: TimeInterval
    private var reported = false
    public init(threshold: TimeInterval = 3) { self.threshold = threshold }

    /// `silent` is the time since the main thread last answered. Returns the seconds to log, once per stall.
    public mutating func check(silent: TimeInterval) -> Int? {
        if silent <= threshold { reported = false; return nil }
        if reported { return nil }
        reported = true
        return Int(silent.rounded(.down))
    }
}

/// Uses `systemUptime`, which does not advance while the Mac sleeps, so waking up is not a stall.
/// A 1 s background timer that asks the main queue to stamp the time. If the stamp goes stale for more than
/// the threshold, `onStall` gets one line for the app log. No UI, nothing but a timer when idle.
public final class MainThreadWatchdog: @unchecked Sendable {
    private let queue = DispatchQueue(label: "agent-board.watchdog", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var detector: StallDetector
    private var lastPong = ProcessInfo.processInfo.systemUptime
    private let lock = NSLock()
    private let onStall: (String) -> Void

    public init(threshold: TimeInterval = 3, onStall: @escaping (String) -> Void) {
        detector = StallDetector(threshold: threshold)
        self.onStall = onStall
    }

    public func start() {
        guard timer == nil else { return }
        lastPong = ProcessInfo.processInfo.systemUptime
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(250))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t
        t.resume()
    }

    private func tick() {
        lock.lock()
        let silent = ProcessInfo.processInfo.systemUptime - lastPong
        let n = detector.check(silent: silent)
        lock.unlock()
        if let n { onStall("main thread stalled for \(n) s") }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock(); self.lastPong = ProcessInfo.processInfo.systemUptime; self.lock.unlock()
        }
    }
}
