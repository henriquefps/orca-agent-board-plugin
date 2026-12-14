import Foundation
import Testing
@testable import AgentBoardLink

@Suite struct BackoffTests {
    @Test func doublesUpToTheCap() {
        let b = Backoff(baseMs: 1_000, maxMs: 60_000, jitter: 0.2)
        #expect((1...8).map { b.delayMs(attempt: $0, random: 0.5) } == [1_000, 2_000, 4_000, 8_000, 16_000, 32_000, 60_000, 60_000])
        #expect(b.delayMs(attempt: 0, random: 0.5) == 1_000)
        #expect(b.delayMs(attempt: 1_000, random: 0.5) == 60_000)
    }

    @Test func jitterSpreadsBothWays() {
        let b = Backoff(baseMs: 1_000, maxMs: 60_000, jitter: 0.2)
        #expect(b.delayMs(attempt: 3, random: 0) == 3_200)
        #expect(b.delayMs(attempt: 3, random: 1) == 4_800)
        #expect(b.delayMs(attempt: 7, random: 1) == 72_000)
        #expect(b.delayMs(attempt: 3, random: 7) == 4_800)
    }
}

@Suite struct LinkMachineTests {
    @Test func unpairedUntilACredentialAppears() {
        var m = LinkMachine()
        #expect(m.phase == .unpaired)
        #expect(m.handle(.retryDue).isEmpty && m.phase == .unpaired)
        #expect(m.handle(.credentialFound) == [.teardown, .dial])
        #expect(m.phase == .connecting(attempt: 1))
        #expect(!m.phase.isDown)
    }

    @Test func connectsAndSubscribes() {
        var m = LinkMachine()
        _ = m.handle(.credentialFound)
        #expect(m.handle(.dialSucceeded) == [.subscribe])
        #expect(m.phase == .connected && m.everConnected && m.failures == 0)
        #expect(m.handle(.credentialFound).isEmpty)
    }

    @Test func failedDialsBackOffExponentially() {
        var m = LinkMachine(backoff: Backoff(baseMs: 1_000, maxMs: 8_000, jitter: 0))
        _ = m.handle(.credentialFound)
        var waits: [Int] = []
        for _ in 0..<5 {
            let fx = m.handle(.dialFailed(.network("refused")))
            guard case .scheduleRetry(let ms)? = fx.first else { Issue.record("no retry"); return }
            waits.append(ms)
            #expect(m.phase.isDown)
            #expect(m.handle(.retryDue) == [.dial])
        }
        #expect(waits == [1_000, 2_000, 4_000, 8_000, 8_000])
        #expect(m.phase == .connecting(attempt: 6))
        _ = m.handle(.dialSucceeded)
        #expect(m.failures == 0 && m.phase == .connected)
    }

    @Test func aDropReconnectsQuicklyFromTheStart() {
        var m = LinkMachine(backoff: Backoff(baseMs: 1_000, maxMs: 60_000, jitter: 0))
        _ = m.handle(.credentialFound)
        _ = m.handle(.dialFailed(.network("x")))
        _ = m.handle(.retryDue)
        _ = m.handle(.dialFailed(.network("x")))
        _ = m.handle(.retryDue)
        _ = m.handle(.dialSucceeded)
        #expect(m.handle(.closed(.network("socket closed"))) == [.teardown, .scheduleRetry(ms: 1_000)])
        #expect(m.phase == .waiting(attempt: 1, retryMs: 1_000, reason: "socket closed"))
        #expect(m.phase.isDown)
    }

    @Test func refusalsRetryRarely() {
        var m = LinkMachine()
        _ = m.handle(.credentialFound)
        let fx = m.handle(.dialFailed(.refused("revoked")))
        #expect(fx == [.scheduleRetry(ms: 5 * 60_000)])
        #expect(m.phase == .refused(reason: "revoked", retryMs: 5 * 60_000))
        // Pairing again dials at once.
        #expect(m.handle(.credentialFound) == [.teardown, .dial])
    }

    @Test func unpairAndStopWinOverEverything() {
        var m = LinkMachine()
        _ = m.handle(.credentialFound)
        _ = m.handle(.dialSucceeded)
        #expect(m.handle(.credentialRemoved) == [.teardown])
        #expect(m.phase == .unpaired)
        _ = m.handle(.credentialFound)
        #expect(m.handle(.stop) == [.teardown])
        #expect(m.handle(.credentialFound).isEmpty && m.handle(.dialSucceeded).isEmpty && m.phase == .stopped)
    }

    @Test func lateEventsChangeNothing() {
        var m = LinkMachine()
        _ = m.handle(.credentialFound)
        _ = m.handle(.dialSucceeded)
        #expect(m.handle(.dialSucceeded).isEmpty)
        #expect(m.handle(.retryDue).isEmpty)
        #expect(m.handle(.dialFailed(.network("late"))).isEmpty)
        #expect(m.phase == .connected)
    }
}

@Suite struct SourceSelectionTests {
    @Test func eachPhaseHasItsSource() {
        #expect(readSource(.connected, unsupported: false) == .link)
        #expect(readSource(.connected, unsupported: true) == .cli(.unsupported))
        #expect(readSource(.unpaired, unsupported: false) == .cli(.notPaired))
        #expect(readSource(.connecting(attempt: 1), unsupported: false) == .cli(.connecting))
        #expect(readSource(.connecting(attempt: 3), unsupported: false) == .cli(.reconnecting))
        #expect(readSource(.waiting(attempt: 2, retryMs: 10, reason: "x"), unsupported: false) == .cli(.reconnecting))
        #expect(readSource(.refused(reason: "x", retryMs: 1), unsupported: false) == .cli(.refused))
        #expect(readSource(.stopped, unsupported: false) == .cli(.stopped))
    }

    @Test func onlyAPairedHostThatShouldBeUpIsDegraded() {
        #expect(!linkDownForHealth(.link))
        #expect(!linkDownForHealth(.cli(.notPaired)))
        #expect(!linkDownForHealth(.cli(.connecting)))
        #expect(!linkDownForHealth(.cli(.unsupported)))
        #expect(linkDownForHealth(.cli(.reconnecting)))
        #expect(linkDownForHealth(.cli(.refused)))
        #expect(linkDownForHealth(.cli(.readFailed)))
    }
}

@Suite struct PollPolicyTests {
    @Test func fixedIntervals() {
        #expect(PollPolicy.tickSeconds == 15 && PollPolicy.safetySeconds == 60)
    }

    @Test func pushedHostsWaitForTheSafetyPoll() {
        let hosts = ["Local", "CachyOS", "Winboat"]
        #expect(PollPolicy.due(hosts: hosts, pushed: ["Local", "CachyOS"], sinceFull: 15) == ["Winboat"], "the CLI host every tick")
        #expect(PollPolicy.due(hosts: hosts, pushed: Set(hosts), sinceFull: 45) == [], "all pushed: nothing until 60 s")
        #expect(PollPolicy.due(hosts: hosts, pushed: Set(hosts), sinceFull: 60) == nil, "the 60 s safety poll reads everything")
        #expect(PollPolicy.due(hosts: hosts, pushed: Set(hosts), sinceFull: 59.6) == nil, "a tick a little early still counts")
    }

    @Test func withoutPushEveryTickIsFull() {
        #expect(PollPolicy.due(hosts: ["Local", "CachyOS"], pushed: [], sinceFull: 15) == nil)
    }
}

@Suite struct DebounceTests {
    @Test func firesAfterQuiet() {
        var w = DebounceWindow(quietMs: 400, maxWaitMs: 1_500)
        #expect(w.dueAt == nil && w.take(at: 0) == nil)
        w.add("Local", at: 1_000)
        w.add("CachyOS", at: 1_100)
        #expect(w.dueAt == 1_500)
        #expect(w.take(at: 1_499) == nil)
        #expect(w.take(at: 1_500) == ["Local", "CachyOS"])
        #expect(w.dueAt == nil && w.pending.isEmpty)
    }

    @Test func aSteadyStreamStillFiresByMaxWait() {
        var w = DebounceWindow(quietMs: 400, maxWaitMs: 1_500)
        for t in stride(from: Int64(0), through: 1_400, by: 100) { w.add("Local", at: t); #expect(w.take(at: t) == nil) }
        #expect(w.dueAt == 1_500)
        #expect(w.take(at: 1_500) == ["Local"])
    }

    @Test func driverCoalescesABurst() async throws {
        let seen = Collector()
        let d = Debouncer(quietMs: 60, maxWaitMs: 1_000) { keys in await seen.add(keys) }
        for _ in 0..<5 { d.signal("Local"); try await Task.sleep(nanoseconds: 10_000_000) }
        d.signal("Winboat")
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(await seen.batches == [["Local", "Winboat"]])
    }

    @Test func driverRespectsMaxWait() async throws {
        let seen = Collector()
        let d = Debouncer(quietMs: 80, maxWaitMs: 200) { keys in await seen.add(keys) }
        let start = Date()
        // A second of signals 20 ms apart never goes quiet: only maxWait flushes (about 5 times; a busy CI runner
        // fires its timers late, so the bounds are loose).
        while Date().timeIntervalSince(start) < 1.0 { d.signal("Local"); try await Task.sleep(nanoseconds: 20_000_000) }
        try await Task.sleep(nanoseconds: 300_000_000)
        let n = await seen.batches.count
        #expect(n >= 2 && n <= 7)
    }
}

actor Collector {
    var batches: [Set<String>] = []
    func add(_ k: Set<String>) { batches.append(k) }
}
