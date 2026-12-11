import Testing
@testable import AgentBoardCore

@Suite struct StallTests {
    @Test func staysQuietUnderThreshold() {
        var d = StallDetector(threshold: 3)
        #expect(d.check(silent: 0.2) == nil)
        #expect(d.check(silent: 3) == nil)
    }
    @Test func logsOncePerStall() {
        var d = StallDetector(threshold: 3)
        #expect(d.check(silent: 3.4) == 3)
        #expect(d.check(silent: 4.4) == nil)
        #expect(d.check(silent: 30) == nil)
    }
    @Test func logsAgainAfterRecovery() {
        var d = StallDetector(threshold: 3)
        #expect(d.check(silent: 5) == 5)
        #expect(d.check(silent: 0.1) == nil)
        #expect(d.check(silent: 6) == 6)
    }
}
