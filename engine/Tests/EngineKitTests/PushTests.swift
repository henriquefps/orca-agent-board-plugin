import AgentBoardCore
import AgentBoardLink
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NIOCore
import NIOHTTP1
import NIOPosix
import Testing
@testable import EngineKit

/// A push service on 127.0.0.1: keeps each POST and answers 201, or 410 under `/gone/`.
final class FakePushService: @unchecked Sendable {
    struct Hit { var path: String; var headers: HTTPHeaders; var body: Data }
    let lock = NSLock()
    var hits: [Hit] = []
    var channel: Channel?

    func start() async throws -> Int {
        let me = self
        let ch = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .childChannelInitializer { c in c.pipeline.configureHTTPServerPipeline().flatMap { c.pipeline.addHandler(Handler(service: me)) } }
            .bind(host: "127.0.0.1", port: 0).get()
        channel = ch
        return ch.localAddress!.port!
    }

    /// One connection.
    final class Handler: ChannelInboundHandler {
        typealias InboundIn = HTTPServerRequestPart
        typealias OutboundOut = HTTPServerResponsePart
        let service: FakePushService
        var head: HTTPRequestHead?
        var body = ByteBuffer()
        init(service: FakePushService) { self.service = service }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            switch unwrapInboundIn(data) {
            case .head(let h): head = h; body.clear()
            case .body(var b): body.writeBuffer(&b)
            case .end:
                guard let h = head else { return }
                let hit = Hit(path: h.uri, headers: h.headers, body: Data(body.readableBytesView))
                service.lock.withLock { service.hits.append(hit) }
                let status: HTTPResponseStatus = h.uri.hasPrefix("/gone/") ? .gone : .created
                var headers = HTTPHeaders(); headers.add(name: "Content-Length", value: "0")
                context.write(wrapOutboundOut(.head(HTTPResponseHead(version: h.version, status: status, headers: headers))), promise: nil)
                context.writeAndFlush(wrapOutboundOut(.end(nil)), promise: nil)
            }
        }
    }
}

/// Records pushes without sending them.
final class RecordingTransport: PushTransport, @unchecked Sendable {
    let lock = NSLock()
    var requests: [URLRequest] = []
    var status = 201
    func post(_ request: URLRequest) async -> Int? { lock.withLock { requests.append(request); return status } }
}

@MainActor
@Suite(.serialized) struct PushTests {
    func tempFile() -> String { NSTemporaryDirectory() + "agent-board-push-test-\(UUID().uuidString).json" }

    func snapshot() -> BoardSnapshot {
        var s = BoardSnapshot()
        s.projects = ["k": "Shop"]
        s.workspaces = [BoardWorkspace(id: "Mac Mini|wt1", host: "Mac Mini", project: "k", repo: "shop", name: "feat",
                                       agents: [BoardAgent(id: "Mac Mini|wt1|s1", state: .working, title: "Fix the build", last: "Working")])]
        return s
    }

    func settle(_ c: PushCenter) async {
        for _ in 0..<400 where c.inFlight > 0 { try? await Task.sleep(nanoseconds: 10_000_000) }
    }

    /// End to end: a card starts needing you, the engine encrypts and signs a push, a local push service gets it,
    /// and the subscription's private key decrypts it. A subscription the service says is gone is dropped.
    @Test func sendsToAFakePushServiceThatDecrypts() async throws {
        let service = FakePushService()
        let port = try await service.start()
        defer { _ = service.channel?.close() }
        let phone = PushReceiver(), old = PushReceiver()
        let file = PushSubscriberFile(path: tempFile())
        defer { unlink(file.path) }
        file.save([
            PushSubscriber(endpoint: "http://127.0.0.1:\(port)/send/phone", p256dh: phone.p256dh, auth: phone.authSecret, prefs: PushPrefs(), addedAt: 0),
            PushSubscriber(endpoint: "http://127.0.0.1:\(port)/gone/old", p256dh: old.p256dh, auth: old.authSecret, prefs: PushPrefs(), addedAt: 0),
        ])
        let vapid = VAPID()
        let center = PushCenter(vapid: vapid, file: file)
        var s = snapshot()
        center.observe(s)
        await settle(center)
        #expect(service.hits.isEmpty, "the first snapshot never notifies")

        s.workspaces[0].agents[0].state = .waiting
        s.workspaces[0].agents[0].last = "May I push to main?"
        center.observe(s)
        await settle(center)
        let hits = service.lock.withLock { service.hits }
        #expect(hits.count == 2)
        let hit = try #require(hits.first { $0.path == "/send/phone" })
        #expect(hit.headers.first(name: "Content-Encoding") == "aes128gcm")
        #expect(hit.headers.first(name: "Urgency") == "high")
        #expect(hit.headers.first(name: "TTL") == "21600")
        #expect(hit.headers.first(name: "Topic") == WebPushRequest.topic("Mac Mini|wt1|s1"))
        let claims = try #require(PushReceiver.verify(authorization: hit.headers.first(name: "Authorization") ?? "", publicKey: vapid.publicKey))
        #expect(claims["aud"] as? String == "http://127.0.0.1:\(port)")
        #expect(claims["sub"] as? String == PushCenter.subject)
        let payload = try JSONSerialization.jsonObject(with: phone.open(hit.body)) as? [String: Any]
        #expect(payload?["id"] as? String == "Mac Mini|wt1|s1")
        #expect(payload?["kind"] as? String == "needsYou")
        #expect(payload?["title"] as? String == "Fix the build")
        #expect(payload?["body"] as? String == "needs you · Shop · Mac Mini\nMay I push to main?")
        // Not readable with another subscription's keys.
        #expect(throws: (any Error).self) { try old.open(hit.body) }
        // 410: dropped, from memory and the file.
        #expect(center.subscribers.map(\.endpoint) == ["http://127.0.0.1:\(port)/send/phone"])
        #expect(file.load().count == 1)

        // The same state again sends nothing.
        center.observe(s)
        await settle(center)
        #expect(service.lock.withLock { service.hits.count } == 2)
    }

    @Test func prefsChooseWhatEachPhoneGets() async {
        let t = RecordingTransport()
        let file = PushSubscriberFile(path: tempFile())
        defer { unlink(file.path) }
        let a = PushReceiver(), b = PushReceiver()
        file.save([
            PushSubscriber(endpoint: "https://push.example.net/a", p256dh: a.p256dh, auth: a.authSecret, prefs: PushPrefs(), addedAt: 0),
            PushSubscriber(endpoint: "https://push.example.net/b", p256dh: b.p256dh, auth: b.authSecret,
                           prefs: PushPrefs(needsYou: false, finished: true, failed: false), addedAt: 0),
        ])
        let center = PushCenter(vapid: VAPID(), file: file, transport: t)
        var s = snapshot()
        center.observe(s)
        s.workspaces[0].agents[0].state = .waiting
        center.observe(s)
        await settle(center)
        #expect(t.requests.map { $0.url!.lastPathComponent } == ["a"])
        s.workspaces[0].agents[0].state = .done; s.workspaces[0].agents[0].unread = true
        center.observe(s)
        await settle(center)
        #expect(t.requests.map { $0.url!.lastPathComponent } == ["a", "b"])
        #expect(t.requests[1].value(forHTTPHeaderField: "Urgency") == "normal")
    }

    /// "Which chats" travels with the subscription: the board's profiles decide for a phone that asks for its profile.
    @Test func profileAndChildrenChooseWhichChats() async {
        let t = RecordingTransport()
        let file = PushSubscriberFile(path: tempFile())
        defer { unlink(file.path) }
        let a = PushReceiver(), b = PushReceiver()
        file.save([
            PushSubscriber(endpoint: "https://push.example.net/a", p256dh: a.p256dh, auth: a.authSecret, prefs: PushPrefs(), addedAt: 0),
            PushSubscriber(endpoint: "https://push.example.net/b", p256dh: b.p256dh, auth: b.authSecret,
                           prefs: PushPrefs(onlyProfile: true, profile: "p"), addedAt: 0),
        ])
        let center = PushCenter(vapid: VAPID(), file: file, transport: t)
        let profiles = [BoardProfile(id: "p", name: "Other", members: ["elsewhere"])]
        var s = snapshot()
        s.workspaces[0].parentId = "w2"
        center.observe(s, profiles: profiles)
        s.workspaces[0].agents[0].state = .waiting
        center.observe(s, profiles: profiles)
        await settle(center)
        #expect(t.requests.isEmpty, "a child that needs you is not a failure")
        s.workspaces[0].agents[0].state = .done; s.workspaces[0].agents[0].interrupted = true
        center.observe(s, profiles: profiles)
        await settle(center)
        #expect(t.requests.map { $0.url!.lastPathComponent } == ["a"], "b's profile does not hold the project")
    }

    /// `--push-notice`: `{title, body, kind: "notice"}` plus `url` only for an https link, to every phone.
    @Test func noticeGoesToEveryPhoneWithOnlyHttpsLinks() async throws {
        func obj(_ d: Data) -> [String: Any] { (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:] }
        let ok = obj(PushCenter.noticePayload(title: "Orca watch", body: "shipped", url: "https://github.com/o/r/pull/7"))
        #expect(ok["title"] as? String == "Orca watch" && ok["body"] as? String == "shipped" && ok["kind"] as? String == "notice")
        #expect(ok["url"] as? String == "https://github.com/o/r/pull/7")
        #expect(ok["id"] == nil)
        for bad in ["http://example.com/", "javascript:alert(1)", "file:///etc/passwd", "/relative", "https://"] {
            #expect(obj(PushCenter.noticePayload(title: "t", body: "b", url: bad))["url"] == nil, "\(bad)")
        }
        #expect(obj(PushCenter.noticePayload(title: "t", body: "b", url: nil)).keys.sorted() == ["body", "kind", "title"])

        let t = RecordingTransport()
        let file = PushSubscriberFile(path: tempFile())
        defer { unlink(file.path) }
        let a = PushReceiver(), b = PushReceiver()
        // A notice ignores the card prefs: every subscribed phone gets it.
        file.save([
            PushSubscriber(endpoint: "https://push.example.net/a", p256dh: a.p256dh, auth: a.authSecret, prefs: PushPrefs(), addedAt: 0),
            PushSubscriber(endpoint: "https://push.example.net/b", p256dh: b.p256dh, auth: b.authSecret,
                           prefs: PushPrefs(needsYou: false, finished: false, failed: false), addedAt: 0),
        ])
        let center = PushCenter(vapid: VAPID(), file: file, transport: t)
        #expect(await center.notice(title: "Orca watch", body: "shipped", url: "https://github.com/o/r/pull/7") == 2)
        #expect(t.requests.map { $0.url!.lastPathComponent } == ["a", "b"])
        let payload = obj(try b.open(try #require(t.requests[1].httpBody)))
        #expect(payload["url"] as? String == "https://github.com/o/r/pull/7" && payload["kind"] as? String == "notice")
        t.status = 500
        #expect(await center.notice(title: "t", body: "b", url: nil) == 0)
    }

    @Test func routes() async throws {
        let t = RecordingTransport()
        let file = PushSubscriberFile(path: tempFile())
        defer { unlink(file.path) }
        let vapid = VAPID()
        let center = PushCenter(vapid: vapid, file: file, transport: t)
        func call(_ m: String, _ p: String, _ body: String = "") async -> (Int, [String: Any]) {
            let r = await center.handle(method: m, path: p, body: Data(body.utf8))!
            return (Int(r.status.code), (try? JSONSerialization.jsonObject(with: r.body) as? [String: Any]) ?? [:])
        }
        #expect(await center.handle(method: "GET", path: "/index.html", body: Data()) == nil)
        let key = await call("GET", "/push/key")
        #expect(key.0 == 200 && key.1["publicKey"] as? String == vapid.publicKey)

        let phone = PushReceiver()
        let sub = #"{"subscription":{"endpoint":"https://push.example.net/x","expirationTime":null,"keys":{"p256dh":"\#(phone.p256dh)","auth":"\#(phone.authSecret)"}},"prefs":{"needsYou":true,"finished":true,"failed":false}}"#
        #expect(await call("POST", "/push/subscribe", sub).0 == 200)
        #expect(center.subscribers.count == 1 && center.subscribers[0].prefs == PushPrefs(needsYou: true, finished: true, failed: false))
        // The same endpoint again updates its prefs.
        #expect(await call("POST", "/push/subscribe", sub.replacingOccurrences(of: #""failed":false"#, with: #""failed":true"#)).0 == 200)
        #expect(center.subscribers.count == 1 && center.subscribers[0].prefs.failed)
        #expect(file.load() == center.subscribers)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        // Refused: plain http, a short key.
        #expect(await call("POST", "/push/subscribe", sub.replacingOccurrences(of: "https://", with: "http://")).0 == 400)
        #expect(await call("POST", "/push/subscribe", sub.replacingOccurrences(of: phone.p256dh, with: "AAAA")).0 == 400)

        let test = await call("POST", "/push/test", #"{"endpoint":"https://push.example.net/x"}"#)
        #expect(test.0 == 200 && test.1["ok"] as? Bool == true)
        let body = try #require(t.requests.last?.httpBody)
        let payload = try JSONSerialization.jsonObject(with: phone.open(body)) as? [String: Any]
        #expect(payload?["title"] as? String == "Orca Agents" && payload?["id"] as? String == "")
        #expect(await call("POST", "/push/test", #"{"endpoint":"https://push.example.net/other"}"#).0 == 404)

        #expect(await call("POST", "/push/unsubscribe", #"{"endpoint":"https://push.example.net/x"}"#).0 == 200)
        #expect(center.subscribers.isEmpty && file.load().isEmpty)

        // Without the key (no Secret Service): a clear 503.
        let off = PushCenter(vapid: nil, file: file, transport: t)
        #expect(await off.handle(method: "GET", path: "/push/key", body: Data())?.status == .serviceUnavailable)
    }

    /// Over HTTP: the owner's login for every route, and POSTs only from the board's own page (another site in the
    /// owner's browser carries the same login).
    @Test func routesOverHTTPNeedTheOwnersOwnPage() async throws {
        let owner = "owner@example.com"
        let file = PushSubscriberFile(path: tempFile())
        defer { unlink(file.path) }
        let center = PushCenter(vapid: VAPID(), file: file, transport: RecordingTransport())
        var site = Site(owner: owner, webDir: tempDir(), avatarDir: tempDir(), strings: Data("{}".utf8))
        site.api = { m, p, b in await center.handle(method: m, path: p, body: b) }
        let e = Engine(storage: MemoryPrefsStorage([:]), send: { _ in }, options: { var o = Engine.Options(); o.demo = true; o.poll = false; return o }())
        let ch = try await Server(engine: e).listen(host: "127.0.0.1", port: 0, site: site)
        defer { _ = ch.close() }
        let base = "http://127.0.0.1:\(ch.localAddress!.port!)"
        func status(_ method: String, _ path: String, _ headers: [String: String]) async throws -> Int {
            var r = URLRequest(url: URL(string: base + path)!)
            r.httpMethod = method
            if method == "POST" { r.httpBody = Data(#"{"endpoint":"https://push.example.net/x"}"#.utf8) }
            for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
            let (_, resp) = try await URLSession.shared.data(for: r)
            return (resp as! HTTPURLResponse).statusCode
        }
        let login = ["Tailscale-User-Login": owner, "Host": "box.ts.net:8445"]
        #expect(try await status("GET", "/push/key", [:]) == 403)
        #expect(try await status("GET", "/push/key", login) == 200)
        #expect(try await status("POST", "/push/unsubscribe", login) == 403)
        #expect(try await status("POST", "/push/unsubscribe", login.merging(["Origin": "https://evil.example"]) { $1 }) == 403)
        #expect(try await status("POST", "/push/unsubscribe", login.merging(["Origin": "https://box.ts.net:8445"]) { $1 }) == 200)
    }
}
