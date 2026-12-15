import Foundation
import Testing
@testable import AgentBoardCore
@testable import AgentBoardLink
@testable import OrcaLink

private func frame(_ s: String) -> LinkJSON { LinkJSON(JSONText.decodeObject(s)) }

/// Recorded `agentSession.subscribe` frames, redacted to their shape (`SuggestionFrame.redacted`, one JSON line each).
private func recorded() throws -> [LinkJSON] {
    let url = try #require(Bundle.module.url(forResource: "suggestion-frames", withExtension: "jsonl", subdirectory: "Fixtures"))
    return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map { LinkJSON(JSONText.decodeObject(String($0))?["frame"]) }
}

@Suite struct SuggestionFrameTests {
    @Test func suggestionSetAndCleared() {
        let set = SuggestionFrame.parse(frame(#"{"type":"batch","sessionId":"s","batch":{"items":[],"working":false},"promptSuggestion":{"id":"p1","text":"Now read it"}}"#))
        #expect(set == SuggestionFrame(change: .set(id: "p1", text: "Now read it"), working: false))
        #expect(SuggestionFrame.parse(frame(#"{"type":"batch","promptSuggestion":null,"working":true}"#)) == SuggestionFrame(change: .cleared, working: true))
        #expect(SuggestionFrame.parse(frame(#"{"type":"batch","batch":{"items":[]}}"#)) == SuggestionFrame(change: .unchanged, working: nil))
        #expect(SuggestionFrame.parse(frame(#"{"type":"end"}"#)).change == .cleared)
        #expect(SuggestionFrame.parse(frame(#"{"type":"batch","promptSuggestion":{"text":"no id"}}"#)).change == .cleared)
    }

    @Test func redactionKeepsShapeNotText() {
        let r = SuggestionFrame.redacted(frame(#"{"type":"batch","sessionId":"s1","promptSuggestion":{"id":"p1","text":"secret words here"},"batch":{"items":[{"text":"hello"},{"text":"a"},{"text":"b"}],"working":true}}"#))
        let text = String(decoding: try! JSONSerialization.data(withJSONObject: r, options: [.sortedKeys]), as: UTF8.self)
        #expect(!text.contains("secret") && !text.contains("hello"))
        #expect(text.contains(#""text":"<17 chars>""#))
        #expect(text.contains(#""working":true"#) && text.contains(#""type":"batch""#) && text.contains(#""id":"p1""#))
        let parsed = SuggestionFrame.parse(LinkJSON(r))
        #expect(parsed.working == true)
        #expect(parsed.change == .set(id: "p1", text: "<17 chars>"))
    }

    /// Real frames from a throwaway chat on this Mac (Sonnet, turns 3 and 4, recorded with
    /// AGENTBOARD_SUGGESTION_RECORD and redacted): the subscribe snapshot with `promptSuggestion: null`, turn 3 working,
    /// its suggestion, the clear when turn 4 starts (the suggestion was sent from the board), turn 4's suggestion.
    @Test func recordedTurns() throws {
        let frames = try recorded()
        #expect(frames.count == 32)
        var book = SuggestionBook()
        var seen: [String] = []
        for (i, f) in frames.enumerated() {
            let p = SuggestionFrame.parse(f)
            let before = book.suggestion("s")?.id
            book.apply("s", p.change, working: p.working, now: Int64(i))
            let after = book.suggestion("s")?.id
            if before != after { seen.append(after.map { "set \($0.prefix(8))" } ?? "cleared") }
        }
        #expect(seen == ["set cea363c8", "cleared", "set fbd7e4b2"])
        #expect(book.suggestion("s")?.text == "<46 chars>")
    }

    @Test func recordedTurnsThroughTheReader() async throws {
        let frames = try recorded()
        let rec = Recorder()
        let feed = FakeStream()
        let r = SuggestionReader(open: { _ in feed.stream }, sink: { rec.add($0, $1) })
        r.set([SuggestionTarget(host: "Local", sessionId: "s")])
        for f in frames { feed.cont.yield(f) }
        await until { rec.events.filter { if case .frame(.set, _, _) = $0.1 { true } else { false } }.count == 2 }
        let sets = rec.events.compactMap { e -> Int?? in if case .frame(.set, _, let l) = e.1 { return .some(l) } else { return nil } }
        #expect(sets.count == 2)
        #expect(sets.allSatisfy { $0 != nil }, "each suggestion came after a turn this stream saw end")
        r.stopAll()
    }
}

/// A stream the test feeds by hand.
private final class FakeStream: @unchecked Sendable {
    let stream: SuggestionStream
    let cont: AsyncThrowingStream<LinkJSON, Error>.Continuation
    private let lock = NSLock()
    private var _unsubscribed = 0
    var unsubscribed: Int { lock.withLock { _unsubscribed } }
    init() {
        var c: AsyncThrowingStream<LinkJSON, Error>.Continuation!
        let events = AsyncThrowingStream<LinkJSON, Error> { c = $0 }
        cont = c
        let box = Box()
        stream = SuggestionStream(events: events, cancel: { [c] in c?.finish() }, unsubscribe: { box.fire() })
        box.onFire = { [weak self] in self?.lock.withLock { self?._unsubscribed += 1 } }
    }
    final class Box: @unchecked Sendable { var onFire: (() -> Void)?; func fire() { onFire?() } }
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _events: [(String, SuggestionEvent)] = []
    var events: [(String, SuggestionEvent)] { lock.withLock { _events } }
    func add(_ t: SuggestionTarget, _ e: SuggestionEvent) { lock.withLock { _events.append((t.sessionId, e)) } }
}

private final class Streams: @unchecked Sendable {
    private let lock = NSLock()
    private var byId: [String: [FakeStream]] = [:]
    var refuse: Set<String> = []
    func open(_ t: SuggestionTarget) -> SuggestionStream? {
        lock.withLock {
            if refuse.contains(t.sessionId) { return nil }
            let s = FakeStream()
            byId[t.sessionId, default: []].append(s)
            return s.stream
        }
    }
    func last(_ id: String) -> FakeStream? { lock.withLock { byId[id]?.last } }
    func opened(_ id: String) -> Int { lock.withLock { byId[id]?.count ?? 0 } }
}

private func until(_ cond: () -> Bool) async {
    for _ in 0..<6_000 where !cond() { try? await Task.sleep(nanoseconds: 5_000_000) }
}

@Suite struct SuggestionReaderTests {
    let a = SuggestionTarget(host: "Local", sessionId: "a")
    let b = SuggestionTarget(host: "CachyOS", sessionId: "b")

    @Test func opensClosesAndUnsubscribes() async {
        let streams = Streams(), rec = Recorder()
        let r = SuggestionReader(open: { streams.open($0) }, sink: { rec.add($0, $1) })
        r.set([a, b])
        await until { streams.opened("a") == 1 && streams.opened("b") == 1 }
        #expect(r.count == 2 && r.sessions == ["a", "b"])
        streams.last("a")?.cont.yield(frame(#"{"type":"batch","working":true}"#))
        streams.last("a")?.cont.yield(frame(#"{"type":"batch","working":false}"#))
        streams.last("a")?.cont.yield(frame(#"{"type":"batch","promptSuggestion":{"id":"p","text":"Go"}}"#))
        await until { rec.events.count == 3 }
        if case .frame(.set(let id, _), _, let latency) = rec.events.last?.1 {
            #expect(id == "p")
            #expect(latency != nil, "the turn's end was seen on this stream")
        } else { Issue.record("no suggestion event") }
        r.set([b])
        await until { streams.last("a")?.unsubscribed == 1 }
        #expect(streams.last("a")?.unsubscribed == 1, "agentSession.unsubscribe for a chat that left the set")
        await until { rec.events.contains { $0.0 == "a" && $0.1 == .ended } }
        #expect(rec.events.contains { $0.0 == "a" && $0.1 == .ended })
        #expect(r.count == 1)
        r.stopAll()
        await until { r.count == 0 && streams.last("b")?.unsubscribed == 1 }
        #expect(r.count == 0, "turning the setting off closes everything")
        #expect(streams.last("b")?.unsubscribed == 1)
    }

    @Test func aStreamThatEndsIsOpenedAgainByTheNextSet() async {
        let streams = Streams(), rec = Recorder()
        let r = SuggestionReader(open: { streams.open($0) }, sink: { rec.add($0, $1) })
        r.set([a])
        await until { streams.opened("a") == 1 }
        streams.last("a")?.cont.yield(frame(#"{"type":"snapshot"}"#))
        streams.last("a")?.cont.finish(throwing: RPCError(code: "remote_runtime_unavailable", message: "closed"))
        await until { r.count == 0 }
        #expect(rec.events.contains { $0.1 == .ended })
        r.set([a])
        await until { streams.opened("a") == 2 }
        #expect(streams.opened("a") == 2, "after a reconnect the same set subscribes again")
        r.stopAll()
    }

    @Test func aRefusedChatWaitsBeforeTryingAgain() async {
        let streams = Streams(), rec = Recorder()
        streams.refuse = ["a"]
        let r = SuggestionReader(retryAfter: 60, open: { streams.open($0) }, sink: { rec.add($0, $1) })
        r.set([a])
        await until { r.count == 0 && rec.events.count == 1 }
        streams.refuse = []
        r.set([a])
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(streams.opened("a") == 0, "no retry storm on every board refresh")
        #expect(r.count == 0)
    }

    @Test func movingAChatToAnotherHostReplacesItsStream() async {
        let streams = Streams(), rec = Recorder()
        let r = SuggestionReader(open: { streams.open($0) }, sink: { rec.add($0, $1) })
        r.set([a])
        await until { streams.opened("a") == 1 }
        let first = streams.last("a")
        r.set([SuggestionTarget(host: "CachyOS", sessionId: "a")])
        await until { streams.opened("a") == 2 }
        await until { first?.unsubscribed == 1 }
        #expect(first?.unsubscribed == 1, "the old stream ends on the host: its unsubscribe names only that stream")
        #expect(r.count == 1)
        #expect(!rec.events.contains { $0.1 == .ended }, "the old stream's end does not clear the new one's suggestion")
        r.stopAll()
    }
}
