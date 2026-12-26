import AgentBoardCore
import AgentBoardLink
import Foundation
import NIOEmbedded
import NIOWebSocket
import Testing
@testable import EngineKit

/// Silencing as the person does it: a phone's `silence.*` intents or the computer's shell, a clock the test sets, and what
/// each phone's push service then gets.
@MainActor
@Suite(.serialized) struct SilenceTests {
    /// One browser with Web Push and one Android phone on the same board.
    @MainActor final class World {
        let android: AndroidTests.World, browser = PushReceiver(), web = RecordingTransport(), file = tempDir() + "/silence.json"
        private(set) var push: PushCenter
        let channel = EmbeddedChannel()
        let id: Int
        var now: Int64 = 0

        init(at time: String) async throws {
            android = try await AndroidTests.World(AndroidTests.permission)
            let subs = PushSubscriberFile(path: tempDir() + "/push.json")
            subs.save([PushSubscriber(endpoint: "https://push.example.net/a", p256dh: browser.p256dh, auth: browser.authSecret, prefs: PushPrefs(), addedAt: 0)])
            push = PushCenter(vapid: VAPID(), file: subs, transport: web, silence: Silence(file: file))
            id = android.server.open(channel)
            wire()
            now = Self.ms(time)
            android.center.liveDelay = { _ in }
            android.server.receive(id, #"{"type":"client.hello","view":null}"#)
        }
        private func wire() {
            push.silence.clock = { [unowned self] in now }
            android.center.clock = { [unowned self] in now }
            push.android = android.center
            android.server.push = push
        }
        /// The engine starts again: only what is on disk stays.
        func restart() {
            push = PushCenter(vapid: push.vapid, file: push.file, transport: web, silence: Silence(file: file))
            wire()
        }

        static func ms(_ s: String) -> Int64 { Int64(ISO8601DateFormatter().date(from: s)!.timeIntervalSince1970 * 1000) }
        /// The clock goes to `time`, and the engine looks at it.
        func at(_ time: String) async { now = Self.ms(time); push.checkSilence(); await settle() }
        func settle() async {
            await android.settle()
            for _ in 0..<500 where push.inFlight > 0 { try? await Task.sleep(nanoseconds: 5_000_000) }
        }
        func show(_ state: AgentState, _ at: Int64) async {
            android.snap.workspaces[0].agents[0].state = state
            android.snap.workspaces[0].agents[0].updatedAt = at
            push.observe(android.snap)
            await settle()
        }
        /// A phone's intent; whether the engine took it.
        @discardableResult func ask(_ intent: String) async throws -> Bool {
            _ = try lines()
            android.server.receive(id, intent)
            let ok = try lines().first { $0["type"]?.string == "reply" }?["ok"]?.bool
            await settle()
            return try #require(ok)
        }
        func lines() throws -> [WireValue] {
            var out: [WireValue] = []
            while let f = try channel.readOutbound(as: WebSocketFrame.self) { out.append(WireValue.parse(Data(f.data.readableBytesView))!) }
            return out
        }
        /// The titles each phone got since the last call, and the Android phone's live states.
        func got() throws -> (web: [String], android: [String], live: [[String: Any]]) {
            let sent = web.lock.withLock { let r = web.requests; web.requests = []; return r }
            let w = try sent.map { try JSONSerialization.jsonObject(with: browser.open($0.httpBody!)) as! [String: Any] }
            let a = try android.firebase.opened(by: android.phone)
            android.firebase.clear()
            return (w.map { $0["title"] as! String }, a.compactMap { $0["title"] as? String }, a.compactMap { $0["live"] as? [String: Any] })
        }
        var silent: Bool { push.silence.end != nil }
    }

    @Test func nothingArrivesForTwoHoursThenOneSummary() async throws {
        let w = try await World(at: "2026-12-14T10:00:00Z")
        _ = await w.android.call("/android/update", ["live": true])
        await w.show(.working, 1)
        #expect(try w.got().live.last?["working"] as? Int == 1)

        #expect(try await w.ask(#"{"id":"1","type":"silence.start","minutes":120}"#))
        #expect(try w.got().live.map(\.isEmpty) == [true], "the live notification goes")
        await w.show(.waiting, 2)
        let test = await w.android.call("/android/test", [:])
        #expect(test.body["silenced"] as? Bool == true)
        let web = await w.push.handle(method: "POST", path: "/push/test", body: Data(#"{"endpoint":"https://push.example.net/a"}"#.utf8))
        #expect(String(decoding: web!.body, as: UTF8.self).contains(#""silenced":true"#))
        await w.at("2026-12-14T11:59:59Z")
        var got = try w.got()
        #expect(got.web.isEmpty && got.android.isEmpty && got.live.isEmpty)

        await w.at("2026-12-14T12:00:00Z")
        got = try w.got()
        #expect(got.web == ["1 agent waits for you"] && got.android == got.web)
        #expect(got.live.last?["waiting"] as? Int == 1, "the live notification is back")
        // Then as before: nothing twice, and a new prompt notifies.
        await w.at("2026-12-14T12:00:01Z")
        await w.show(.working, 3)
        #expect(try w.got().web.isEmpty)
        await w.show(.waiting, 4)
        got = try w.got()
        #expect(got.web == ["Fix the build"] && got.android == got.web)

        // Nobody waits at the end: no summary.
        #expect(try await w.ask(#"{"id":"2","type":"silence.start","minutes":60}"#))
        await w.show(.working, 5)
        await w.show(.waiting, 6)
        await w.show(.working, 7)
        await w.at("2026-12-14T13:00:01Z")
        got = try w.got()
        #expect(got.web.isEmpty && got.android.isEmpty && !w.silent)
    }

    /// A read of the board that comes right at the end, before the clock was looked at: the summary, and not the card too.
    @Test func turnedBackOnEarlyOrByTheNextReadOneSummary() async throws {
        let w = try await World(at: "2026-12-14T10:00:00Z")
        await w.show(.working, 1)
        try await w.ask(#"{"id":"1","type":"silence.start","minutes":480}"#)
        await w.show(.waiting, 2)
        #expect(try await w.ask(#"{"id":"2","type":"silence.stop"}"#))
        #expect(try w.got().web == ["1 agent waits for you"])
        await w.show(.working, 3)
        try await w.ask(#"{"id":"3","type":"silence.start","minutes":60}"#)
        w.now += 3_600_000
        await w.show(.waiting, 4)
        let got = try w.got()
        #expect(got.web == ["1 agent waits for you"] && got.android == got.web)
    }

    @Test func aPeriodHoldsOverMidnightOnItsDays() async throws {
        let w = try await World(at: "2026-12-31T22:59:59Z") // a Thursday
        #expect(try await w.ask(#"{"id":"1","type":"silence.addPeriod","from":1380,"to":480,"days":[4],"zone":"UTC"}"#))
        #expect(!w.silent)
        for (time, held) in [("2026-12-31T23:00:00Z", true), ("2027-01-01T00:00:00Z", true), ("2027-01-01T07:59:59Z", true), ("2027-01-01T08:00:00Z", false), ("2027-01-01T23:30:00Z", false)] {
            await w.at(time)
            #expect(w.silent == held, "\(time)")
        }
        // Turned back on inside it: until it starts again. Off, it never starts.
        await w.at("2027-01-07T23:30:00Z")
        #expect(w.silent)
        try await w.ask(#"{"id":"2","type":"silence.stop"}"#)
        await w.at("2027-01-08T03:00:00Z")
        #expect(!w.silent)
        await w.at("2027-01-14T23:30:00Z")
        #expect(w.silent)
        let period = w.push.silence.state.periods[0].id
        #expect(try await w.ask(#"{"id":"3","type":"silence.setPeriod","on":false,"period":"\#(period)"}"#))
        #expect(!w.silent)
        #expect(try await w.ask(#"{"id":"4","type":"silence.addPeriod","from":0,"to":60,"days":[],"zone":"UTC"}"#) == false)
        #expect(try await w.ask(#"{"id":"5","type":"silence.addPeriod","from":0,"to":60,"days":[1],"zone":"Nowhere/Else"}"#) == false)
    }

    /// 23:00 to 08:00 in Lisbon, saved in winter: its clock says so also on the night it goes forward, and from Tokyo's.
    @Test func aPeriodKeepsItsZonesHours() async throws {
        let w = try await World(at: "2027-03-27T22:30:00Z")
        try await w.ask(#"{"id":"1","type":"silence.addPeriod","from":1380,"to":480,"days":[0,1,2,3,4,5,6],"zone":"Europe/Lisbon"}"#)
        #expect(!w.silent)
        await w.at("2027-03-27T23:00:00Z")
        #expect(w.push.silence.end == World.ms("2027-03-28T07:00:00Z"), "08:00 in summer time")
        await w.at("2027-03-28T07:00:00Z")
        #expect(!w.silent)
        await w.at("2027-03-28T22:00:00Z")
        #expect(w.silent)

        let tokyo = try await World(at: "2026-12-14T13:59:00Z")
        try await tokyo.ask(#"{"id":"1","type":"silence.addPeriod","from":1380,"to":480,"days":[1],"zone":"Asia/Tokyo"}"#)
        #expect(!tokyo.silent)
        await tokyo.at("2026-12-14T14:00:00Z")
        #expect(tokyo.push.silence.end == World.ms("2026-12-14T23:00:00Z"))
    }

    /// Two hours that end inside a period go on to the period's end, through a restart of the engine; and what every phone is told.
    @Test func endsInsideAPeriodAndSurvivesARestart() async throws {
        let w = try await World(at: "2026-12-14T22:00:00Z")
        await w.show(.working, 1)
        try await w.ask(#"{"id":"1","type":"silence.addPeriod","from":1380,"to":480,"days":[1],"zone":"UTC"}"#)
        try await w.ask(#"{"id":"2","type":"silence.start","minutes":120}"#)
        _ = try w.lines()
        w.android.server.fanout(full: false)
        let line = try w.lines().first { $0["type"]?.string == "silence" }
        #expect(line?["end"]?.int.map(Int64.init) == World.ms("2026-12-15T08:00:00Z") && line?["periods"]?.array?.count == 1)
        await w.at("2026-12-15T00:00:01Z")
        #expect(w.silent)
        w.restart()
        await w.show(.working, 1)
        await w.show(.waiting, 2)
        #expect(try w.got().web.isEmpty)
        // Its end passes while the engine is down: the summary comes with the first read of the board.
        w.restart()
        await w.at("2026-12-15T09:00:00Z")
        #expect(try w.got().web.isEmpty)
        await w.show(.waiting, 2)
        let got = try w.got()
        #expect(got.web == ["1 agent waits for you"] && got.android == got.web)
    }

    /// `--silence` in another process writes the file; the running engine takes it at its next look.
    @Test func theShellSilencesTheRunningEngine() async throws {
        let w = try await World(at: "2026-12-14T10:00:00Z")
        await w.show(.working, 1)
        func shell(_ arg: String) -> String? { let s = Silence(file: w.file); s.clock = { w.now }; return s.command(arg) }
        #expect(shell("25:00") == nil && shell("soon") == nil && shell("") == nil)
        #expect(shell("09:30") != nil)
        await w.at("2026-12-14T10:00:01Z")
        #expect(w.push.silence.end == World.ms("2026-12-15T09:30:00Z"), "the next 09:30 on the computer's clock")
        await w.show(.waiting, 2)
        #expect(try w.got().web.isEmpty)
        #expect(shell("off") != nil)
        await w.at("2026-12-14T10:00:02Z")
        #expect(try w.got().web == ["1 agent waits for you"])
    }
}
