import AgentBoardCore
import AgentBoardLink
import Crypto
import CryptoExtras
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NIOHTTP1
import OrcaLink
import Testing
@testable import EngineKit

/// Google's side: gives a token, keeps each message, and answers it as told.
final class FakeFirebase: FCMTransport, @unchecked Sendable {
    let lock = NSLock()
    var tokenRequests: [URLRequest] = [], messages: [URLRequest] = []
    var answers: [(Int, String)] = []

    func send(_ r: URLRequest) async -> (status: Int, body: Data)? {
        lock.withLock {
            if r.url!.host == "oauth2.googleapis.com" {
                tokenRequests.append(r)
                return (200, Data(#"{"access_token":"at-\#(tokenRequests.count)","expires_in":3599}"#.utf8))
            }
            messages.append(r)
            let a = answers.isEmpty ? (200, "{}") : answers.removeFirst()
            return (a.0, Data(a.1.utf8))
        }
    }

    static let key = try! _RSA.Signing.PrivateKey(keySize: .bits2048)
    static func account(tokenURL: String = "https://oauth2.googleapis.com/token") -> Data {
        try! JSONSerialization.data(withJSONObject: ["type": "service_account", "project_id": "demo-project", "client_email": "sender@demo-project.example",
                                                     "private_key": key.pemRepresentation, "token_uri": tokenURL])
    }

    /// Each message as its phone reads it.
    func opened(by p: PushReceiver) throws -> [[String: Any]] {
        try lock.withLock { messages }.map { r in
            let m = try #require((JSONSerialization.jsonObject(with: r.httpBody!) as? [String: Any])?["message"] as? [String: Any])
            let sealed = try #require(((m["data"] as? [String: String])?["p"]).flatMap(Base64URL.decode))
            return try #require(JSONSerialization.jsonObject(with: p.open(sealed)) as? [String: Any])
        }
    }
    func clear() { lock.withLock { messages = [] } }
}

/// A chat's host with one page, which the test changes, and the writes it got.
final class FakePromptHost: ChatPort, @unchecked Sendable {
    let demo = DemoChat()
    var pageNow: ChatPage
    var writes: [String] = []
    init(_ p: ChatPage) { pageNow = p }
    static func page(_ items: [[String: Any]], working: Bool = false, epoch: String = "e1") -> ChatPage {
        ChatPage(LinkJSON(["items": items, "working": working, "fence": 7, "epoch": epoch, "hasOlder": false]))
    }
    func supports(_ capability: String) -> Bool { true }
    func chatTail(_ sessionId: String, limit: Int) async throws -> ChatPage { pageNow }
    func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String], queue: Bool, continuing: String?) async throws -> ChatWrite {
        writes.append("send \(fence ?? 0) \(text)"); return .accepted(LinkJSON([:]))
    }
    func chatApprove(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, optionId: String, feedback: String?) async throws -> ChatWrite {
        writes.append("approve \(itemId) \(revision) \(optionId)"); return .accepted(LinkJSON([:]))
    }
    func chatAnswer(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, answers: [ChatAnswer]) async throws -> ChatWrite {
        writes.append("answer \(itemId) \(answers[0].questionId) \(answers[0].other ?? "")"); return .accepted(LinkJSON([:]))
    }
    // The rest is the demo's.
    func chatStream(_ s: String) -> ChatStream { demo.chatStream(s) }
    func chatHistory(_ s: String, before c: ChatCursor, limit: Int) async throws -> ChatPage { try await demo.chatHistory(s, before: c, limit: limit) }
    func chatCancel(_ s: String, fence: Int64?) async throws -> ChatWrite { try await demo.chatCancel(s, fence: fence) }
    func chatDeleteQueued(_ s: String, fence: Int64?, messageId: String) async throws -> ChatWrite { try await demo.chatDeleteQueued(s, fence: fence, messageId: messageId) }
    func chatSendQueued(_ s: String, fence: Int64?, messageId: String) async throws -> ChatWrite { try await demo.chatSendQueued(s, fence: fence, messageId: messageId) }
    func chatSetOption(_ s: String, fence: Int64?, key: String, value: String) async throws -> ChatWrite { try await demo.chatSetOption(s, fence: fence, key: key, value: value) }
    func chatRewind(_ s: String, fence: Int64?, itemId: String, epoch: String, restoreFiles: Bool?) async throws -> ChatRewind { ChatRewind(refused: "busy") }
    func chatRewindCheckpoint(_ s: String, itemId: String) async throws -> String? { nil }
    func chatItem(_ s: String, itemId: String) async throws -> ChatItem { try await demo.chatItem(s, itemId: itemId) }
    func chatCommands(_ s: String) async throws -> [ChatCommand] { [] }
    func chatOptions(_ s: String) async throws -> ChatOptions { try await demo.chatOptions(s) }
    func chatUpload(_ s: String, name: String, bytes: Data) async throws -> String { "" }
    func chatVisual(_ s: String, file: String) async throws -> String? { nil }
    func chatVisualImage(_ s: String, src: String, maxBytes: Int) async throws -> (data: Data, mime: String)? { nil }
    func chatAttachment(path: String) async throws -> (data: Data, mime: String)? { nil }
    func chatHostImage(worktree: String, path: String) async throws -> (data: Data, mime: String)? { nil }
    func chatCreate(worktree: String, agent: String) async throws -> String { "" }
    func chatAgents() async throws -> [String] { [] }
    func chatMentionBots() async throws -> [ChatMentionBot] { [] }
    func chatMentionBotChats(botId: String, callerSessionId: String) async throws -> [ChatMentionChat] { [] }
    func chatMentionFiles(worktree: String, query: String, limit: Int) async throws -> [String] { [] }
    func resolveChatPath(worktree: String, sessionId: String, pathText: String) async throws -> PathResolution { DemoFiles.resolve(pathText) }
    func fileStat(_ source: FileSource) async throws -> FileStat { FileStat(size: 0) }
    func fileChunk(_ source: FileSource, offset: Int64, length: Int) async throws -> FileChunk { FileChunk(data: Data(), eof: true) }
}

@MainActor
@Suite(.serialized) struct AndroidTests {
    /// The engine with one card ("Pick a provider", session s1), its chat's host, and one registered phone.
    @MainActor final class World {
        let engine: Engine, server: Server, inbox = Inbox(store: nil), firebase = FakeFirebase(), host: FakePromptHost
        let center: AndroidCenter, push: PushCenter, phone = PushReceiver(), file = tempDir() + "/android-devices.json"
        var device = "", secret = ""
        var snap = BoardSnapshot()

        init(_ page: ChatPage, session: String = "s1") async throws {
            engine = makeEngine().0
            engine.inputs.mobileLinks = true
            host = FakePromptHost(page)
            engine.chatPortOverride = host
            server = Server(engine: engine)
            center = AndroidCenter(sender: FCMSender(account: try #require(FCMAccount(json: FakeFirebase.account())), transport: firebase), file: file)
            center.connect(engine, chats: server.chats, inbox: inbox)
            center.opensChat = { _ in true }
            center.readChat = { [engine] card in
                guard let t = try? await engine.chatTarget(card), let p = try? await t.port.chatTail(t.sessionId, limit: 30) else { return nil }
                return AndroidChat(target: t, page: p)
            }
            push = PushCenter(vapid: nil, file: PushSubscriberFile(path: tempDir() + "/none.json"))
            push.android = center
            snap.workspaces = [BoardWorkspace(id: "Mac Mini|wt1", host: "Mac Mini", project: "k", repo: "shop", name: "feat",
                                              agents: [BoardAgent(id: "Mac Mini|wt1|s1", orcaSessionId: session, paneKey: "structured-agent-session-\(session):leaf", kind: .chat, state: .working, title: "Fix the build", last: "May I?")])]
            let r = await center.handle(path: "/android/register", headers: HTTPHeaders(), body: registration())
            let o = try #require(JSONSerialization.jsonObject(with: r.body) as? [String: String])
            device = try #require(o["device"]); secret = try #require(o["secret"])
        }

        func registration() -> Data { try! JSONSerialization.data(withJSONObject: ["fid": "fid-1", "p256dh": phone.p256dh, "auth": phone.authSecret]) }

        func show(_ state: AgentState, at: Int64 = 1) async {
            snap.workspaces[0].agents[0].state = state
            snap.workspaces[0].agents[0].updatedAt = at
            engine.inputs.snapshot = snap
            push.observe(snap)
            await settle()
        }
        func settle() async { for _ in 0..<500 where center.inFlight > 0 { try? await Task.sleep(nanoseconds: 5_000_000) } }

        func call(_ path: String, _ body: [String: Any], secret s: String? = nil, device d: String? = nil, time: Int64? = nil) async -> (code: Int, body: [String: Any]) {
            let data = try! JSONSerialization.data(withJSONObject: body), at = String(time ?? Engine.clock)
            let mac = HMAC<SHA256>.authenticationCode(for: AndroidCenter.signed(path, at, data), using: SymmetricKey(data: Base64URL.decode(s ?? secret)!))
            let r = await center.handle(path: path, headers: HTTPHeaders([("X-Orca-Device", d ?? device), ("X-Orca-Time", at), ("X-Orca-Signature", Base64URL.encode(Data(mac)))]), body: data)
            return (Int(r.status.code), (try? JSONSerialization.jsonObject(with: r.body) as? [String: Any]) ?? [:])
        }
        func act(_ note: String, _ action: String, text: String? = nil) async -> (code: Int, body: [String: Any]) {
            await call("/android/action", ["note": note, "action": action].merging(text.map { ["text": $0] } ?? [:]) { $1 })
        }
        /// The last note the phone got.
        func note() throws -> [String: Any] { try #require(try firebase.opened(by: phone).last) }
    }

    static let ask = DemoChat.item("a1", 1, 0, turn: nil, DemoChat.text("assistant", "May I?"))
    static var permission: ChatPage { FakePromptHost.page([ask, DemoChat.prompt("p1")], working: true) }

    // MARK: Firebase

    @Test func signsATokenRequestAndSendsOneCiphertext() async throws {
        let f = FakeFirebase()
        let account = try #require(FCMAccount(json: FakeFirebase.account()))
        let s = FCMSender(account: account, transport: f)
        #expect(await s.send("AAAA", to: "phone", high: true, ttl: 60) == .sent)
        #expect(await s.send("BBBB", to: "phone", high: false, ttl: 60) == .sent)
        #expect(f.tokenRequests.count == 1, "the access token is kept")

        let form = String(decoding: try #require(f.tokenRequests[0].httpBody), as: UTF8.self)
        #expect(form.hasPrefix("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion="))
        let jwt = try #require(form.components(separatedBy: "assertion=").last).split(separator: ".").map(String.init)
        let sig = _RSA.Signing.RSASignature(rawRepresentation: try #require(Base64URL.decode(jwt[2])))
        #expect(FakeFirebase.key.publicKey.isValidSignature(sig, for: SHA256.hash(data: Data("\(jwt[0]).\(jwt[1])".utf8)), padding: .insecurePKCS1v1_5))
        let claims = try #require(JSONSerialization.jsonObject(with: Base64URL.decode(jwt[1])!) as? [String: Any])
        #expect(claims["aud"] as? String == "https://oauth2.googleapis.com/token" && claims["iss"] as? String == "sender@demo-project.example")
        #expect(claims["scope"] as? String == "https://www.googleapis.com/auth/firebase.messaging")

        let r = f.messages[0]
        #expect(r.url?.absoluteString == "https://fcm.googleapis.com/v1/projects/demo-project/messages:send")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer at-1")
        let m = try #require((JSONSerialization.jsonObject(with: r.httpBody!) as? [String: Any])?["message"] as? [String: Any])
        #expect(m["fid"] as? String == "phone" && m["data"] as? [String: String] == ["p": "AAAA"] && m["notification"] == nil)
        #expect((m["android"] as? [String: String]) == ["priority": "HIGH", "ttl": "60s"])
    }

    @Test func anExpiredTokenIsAskedAgainOnceAndOnlyUnregisteredDropsAPhone() async throws {
        let f = FakeFirebase()
        let s = FCMSender(account: try #require(FCMAccount(json: FakeFirebase.account())), transport: f)
        f.answers = [(401, "{}")]
        #expect(await s.send("A", to: "p", high: true, ttl: 1) == .sent)
        #expect(f.tokenRequests.count == 2)
        f.answers = [(404, #"{"error":{"code":404,"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}"#)]
        #expect(await s.send("A", to: "p", high: true, ttl: 1) == .gone)
        f.answers = [(404, #"{"error":{"code":404,"status":"NOT_FOUND"}}"#), (400, #"{"error":{"details":[{"errorCode":"INVALID_ARGUMENT"}]}}"#)]
        #expect(await s.send("A", to: "p", high: true, ttl: 1) == .failed("HTTP 404"))
        #expect(await s.send("A", to: "p", high: true, ttl: 1) == .failed("HTTP 400"))
    }

    @Test func onlyAServiceAccountWithAnHttpsTokenAddress() {
        #expect(FCMAccount(json: Data("{}".utf8)) == nil)
        #expect(FCMAccount(json: FakeFirebase.account(tokenURL: "http://127.0.0.1:9/token")) == nil)
        #expect(FCMAccount(json: FakeFirebase.account(tokenURL: "http://127.0.0.1:9/token"), local: true) != nil)
        #expect(FCMAccount(json: FakeFirebase.account(tokenURL: "http://example.com/token"), local: true) == nil)
    }

    // MARK: Registering

    @Test func registersKeepsAndDropsAPhone() async throws {
        let w = try await World(Self.permission)
        #expect(Base64URL.decode(w.secret)?.count == 32)
        #expect(try FileManager.default.attributesOfItem(atPath: w.file)[.posixPermissions] as? Int == 0o600)
        // The same app again: a new id and secret, the old ones worthless.
        let r = await w.center.handle(path: "/android/register", headers: HTTPHeaders(), body: w.registration())
        #expect(r.status == .ok && w.center.devices.count == 1)
        #expect(await w.call("/android/test", [:]).code == 403)
        let bad = try JSONSerialization.data(withJSONObject: ["fid": "t", "p256dh": "AAAA", "auth": w.phone.authSecret])
        #expect(await w.center.handle(path: "/android/register", headers: HTTPHeaders(), body: bad).status == .badRequest)
        // Without Firebase's key on the computer: a clear 503.
        let off = AndroidCenter(sender: nil, file: tempDir() + "/none.json")
        #expect(await off.handle(path: "/android/register", headers: HTTPHeaders(), body: w.registration()).status == .serviceUnavailable)
    }

    @Test func everyRouteNeedsTheDevicesSecret() async throws {
        let w = try await World(Self.permission)
        for path in ["/android/test", "/android/update", "/android/action", "/android/unregister"] {
            #expect(await w.center.handle(path: path, headers: HTTPHeaders(), body: Data("{}".utf8)).status == .forbidden, "unsigned \(path)")
            #expect(await w.call(path, [:], secret: AndroidCenter.random(32)).code == 403, "another secret \(path)")
            #expect(await w.call(path, [:], device: "nobody").code == 403)
            #expect(await w.call(path, [:], time: Engine.clock - 6 * 60_000).code == 403, "an old request")
            #expect(await w.call(path, [:], time: .min).code == 403)
        }
        // A signature is for one path and body.
        let at = String(Engine.clock), mac = HMAC<SHA256>.authenticationCode(for: AndroidCenter.signed("/android/test", at, Data("{}".utf8)), using: SymmetricKey(data: Base64URL.decode(w.secret)!))
        let h = HTTPHeaders([("X-Orca-Device", w.device), ("X-Orca-Time", at), ("X-Orca-Signature", Base64URL.encode(Data(mac)))])
        #expect(await w.center.handle(path: "/android/unregister", headers: h, body: Data("{}".utf8)).status == .forbidden)
        #expect(await w.center.handle(path: "/android/test", headers: h, body: Data(#"{"a":1}"#.utf8)).status == .forbidden)
        #expect(await w.center.handle(path: "/android/test", headers: h, body: Data("{}".utf8)).status == .ok)

        #expect(await w.call("/android/update", ["prefs": ["needsYou": false], "fid": "fid-2"]).code == 200)
        #expect(w.center.devices[0].prefs.needsYou == false && w.center.devices[0].fid == "fid-2")
        #expect(await w.call("/android/unregister", [:]).code == 200)
        #expect(w.center.devices.isEmpty)
    }

    // MARK: Notifications and their buttons

    @Test func aPermissionIsApprovedOnceAndTheNoteClears() async throws {
        let w = try await World(Self.permission)
        await w.show(.working)
        #expect(w.firebase.messages.isEmpty)
        await w.show(.waiting, at: 2)
        let n = try w.note()
        #expect(n["title"] as? String == "Fix the build" && n["kind"] as? String == "needsYou" && n["id"] as? String == "Mac Mini|wt1|s1")
        #expect(n["body"] as? String == "needs you · shop · Mac Mini\nMay I?")
        #expect(n["actions"] as? [String] == ["approve", "deny"])
        #expect(n["asks"] as? String == "Allow Bash? · Open the pull request")
        #expect(n["runs"] as? String == "gh pr create --fill --base main")
        let id = try #require(n["note"] as? String)
        // The words stay out of the file.
        let saved = try String(contentsOfFile: w.file, encoding: .utf8)
        #expect(!saved.contains("May I?") && !saved.contains("gh pr"))

        #expect(await w.act(id, "reply", text: "yes").code == 400, "not offered")
        #expect(await w.act("another", "approve").code == 409)
        #expect(await w.act(id, "approve").code == 200)
        #expect(w.host.writes == ["approve p1 1 allow"])
        // The answer got lost and the phone sends it again: once is enough. The other button is too late.
        #expect(await w.act(id, "approve").code == 200)
        #expect(await w.act(id, "deny").body["gone"] as? Bool == true)
        #expect(w.host.writes.count == 1)

        w.firebase.clear()
        await w.show(.working, at: 3)
        #expect(try w.note()["clear"] as? String == "Mac Mini|wt1|s1")
        #expect(w.center.devices[0].notes.isEmpty)
        #expect(await w.act(id, "approve").code == 409)
    }

    /// Its message has what would run whole or offers no Approve, and the engine refuses one sent anyway.
    @Test func approveNeedsTheWholeCommandInTheMessage() async throws {
        func world(_ detail: Any) async throws -> (World, [String: Any]) {
            var item = DemoChat.prompt("p1"), body = item["body"] as! [String: Any]
            body["detail"] = detail
            item["body"] = body
            let w = try await World(FakePromptHost.page([Self.ask, item], working: true))
            await w.show(.working)
            await w.show(.waiting, at: 2)
            return (w, try w.note())
        }
        func json(_ o: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .prettyPrinted]), as: UTF8.self) }
        func size(_ n: [String: Any]) -> Int { AndroidCenter.encoded(n)!.count }

        // The longest that fits, and one character more.
        let room = AndroidCenter.maxPayload - size(try await world("x").1) + 1
        let most = String(repeating: "a", count: room)
        var (w, n) = try await world(most)
        #expect(size(n) == AndroidCenter.maxPayload && n["runs"] as? String == most && n["actions"] as? [String] == ["approve", "deny"])
        #expect(await w.act(try #require(n["note"] as? String), "approve").code == 200)
        #expect(w.host.writes == ["approve p1 1 allow"])

        // Too long, cut by Orca already, with a character that hides text, or not said at all.
        for detail in [most + "a", json(["command": String(repeating: "é\"\n", count: 2000)]), "rm -r a…",
                       "rm -r a\n[Orca: output truncated — 2048 bytes total, digest 0123456789ab]", "rm -r \u{202E}a", NSNull()] as [Any] {
            (w, n) = try await world(detail)
            #expect(size(n) <= AndroidCenter.maxPayload && n["actions"] as? [String] == ["deny"])
            #expect((n["runs"] as? String)?.hasSuffix("…") ?? (detail is NSNull))
            let id = try #require(n["note"] as? String)
            #expect(await w.act(id, "approve").code == 400)
            #expect(w.host.writes.isEmpty)
            #expect(await w.act(id, "deny").code == 200)
            #expect(w.host.writes == ["approve p1 1 deny"])
        }

        // A call with more than a command reads as its card in the chat does.
        let more = json(["command": "ls", "run_in_background": true])
        #expect(try await world(more).1["runs"] as? String == more)
        #expect(try await world(json(["command": "ls -l", "description": "List"])).1["runs"] as? String == "ls -l")
    }

    @Test func aStaleApproveNeverApprovesANewerPrompt() async throws {
        let w = try await World(Self.permission)
        await w.show(.working)
        await w.show(.waiting, at: 2)
        let old = try #require(try w.note()["note"] as? String)
        var next = DemoChat.prompt("p1")
        next["itemId"] = "p2"
        w.host.pageNow = FakePromptHost.page([Self.ask, next], working: true)
        #expect(await w.act(old, "approve").code == 409)
        // The same prompt revised, and the same ids after a rewind.
        w.host.pageNow = FakePromptHost.page([Self.ask, DemoChat.prompt("p1").merging(["revision": 2]) { $1 }], working: true)
        #expect(await w.act(old, "approve").code == 409)
        w.host.pageNow = FakePromptHost.page([Self.ask, DemoChat.prompt("p1")], working: true, epoch: "e2")
        #expect(await w.act(old, "approve").code == 409)
        #expect(w.host.writes.isEmpty)
        // The card never left "needs you": the new prompt replaces the notification, with a button of its own.
        w.host.pageNow = FakePromptHost.page([Self.ask, next], working: true)
        w.firebase.clear()
        await w.show(.waiting, at: 3)
        let fresh = try #require(try w.note()["note"] as? String)
        #expect(fresh != old)
        #expect(await w.act(old, "approve").code == 409)
        #expect(await w.act(fresh, "deny").code == 200)
        #expect(w.host.writes == ["approve p2 1 deny"])
    }

    @Test func aReplyAnswersAQuestionOrGoesToTheChat() async throws {
        let w = try await World(FakePromptHost.page([Self.ask, DemoChat.prompt("q1")], working: true))
        await w.show(.working)
        await w.show(.waiting, at: 2)
        var id = try #require(try w.note()["note"] as? String)
        #expect(try w.note()["actions"] as? [String] == ["reply"])
        #expect(await w.act(id, "reply", text: "  ").code == 400)
        #expect(await w.act(id, "reply", text: "main").code == 200)

        // No prompt: a message, unless the chat moved since.
        w.host.pageNow = FakePromptHost.page([Self.ask])
        await w.show(.working, at: 3)
        await w.show(.waiting, at: 4)
        id = try #require(try w.note()["note"] as? String)
        #expect(try w.note()["actions"] as? [String] == ["reply"])
        w.host.pageNow = FakePromptHost.page([Self.ask, DemoChat.item("u2", 2, 1, turn: nil, DemoChat.text("user", "Done already"))])
        #expect(await w.act(id, "reply", text: "Yes").code == 409)
        w.host.pageNow = FakePromptHost.page([Self.ask])
        #expect(await w.act(id, "reply", text: "Yes").code == 200)
        #expect(w.host.writes == ["answer q1 q1 main", "send 7 Yes"])
    }

    @Test func goAheadOnlyWhereTheInboxOffersIt() async throws {
        let w = try await World(FakePromptHost.page([Self.ask]))
        await w.show(.working)
        var row = InboxRow(key: "k", cardId: "Mac Mini|wt1|s1", title: "Fix the build", project: "shop", workspace: "feat", branch: "main", machine: "Mac Mini",
                           member: "", touchedAt: 0, turns: [InboxTurn(id: "t1", text: "May I?", at: 1, state: .question, goAhead: true)])
        w.center.row = { _ in row }
        w.center.notify(w.inbox.note(row, row.turns[0], group: .topLevel), profiles: [])
        await w.settle()
        let n = try w.note(), id = try #require(n["note"] as? String)
        #expect(n["actions"] as? [String] == ["reply", "goAhead"] && n["inbox"] as? String == "k")
        // The brief comes later: the same notification, quietly, with its ask.
        row.brief = InboxBrief(about: "a", status: "s", ask: "Say whether it may merge.", optional: false, effort: .quick, minutes: 1, unblocks: "", stale: false, at: 1, model: "m")
        w.center.update(w.inbox.note(row, row.turns[0], group: .topLevel))
        await w.settle()
        let u = try w.note()
        #expect(u["quiet"] as? Bool == true && (u["body"] as? String)?.hasSuffix("\nSay whether it may merge.") == true)
        #expect(await w.act(id, "goAhead").code == 409, "replaced")
        #expect(await w.act(try #require(u["note"] as? String), "goAhead").code == 200)
        #expect(w.host.writes == ["send 7 Go ahead"])
        // Answered from another place: the notification clears.
        row.turns[0].answeredAt = 5
        await w.show(.working, at: 2)
        #expect(try w.note()["clear"] as? String == "Mac Mini|wt1|s1")
    }

    @Test func aGroupMembersChatOffersNoReply() async throws {
        let w = try await World(FakePromptHost.page([Self.ask]), session: "bot-group-member-1")
        await w.show(.working)
        await w.show(.waiting, at: 2)
        let n = try w.note()
        #expect(n["actions"] as? [String] == [])
        #expect(await w.act(try #require(n["note"] as? String), "reply", text: "Hi").code == 400)
        #expect(w.host.writes.isEmpty)
    }

    @Test func aPlanAndASignInAreReadInTheChat() async throws {
        for item in [DemoChat.signIn, DemoChat.shared.items(DemoChat.planning).last { ($0["body"] as? [String: Any])?["kind"] as? String == "approval" }!] {
            let w = try await World(FakePromptHost.page([Self.ask, item], working: true))
            await w.show(.working)
            await w.show(.waiting, at: 2)
            #expect(try w.note()["actions"] as? [String] == [])
        }
    }

    @Test func aPhoneFirebaseNoLongerKnowsIsDropped() async throws {
        let w = try await World(Self.permission)
        w.firebase.answers = [(404, #"{"error":{"details":[{"errorCode":"UNREGISTERED"}]}}"#)]
        await w.show(.working)
        await w.show(.waiting, at: 2)
        #expect(w.center.devices.isEmpty)
        #expect(AndroidCenter(sender: nil, file: w.file).devices.isEmpty)
    }

    /// Over HTTP: the owner's login and this site's own origin for every POST, and the app's two files for GET.
    @Test func routesOverHTTP() async throws {
        let owner = "owner@example.com", dir = tempDir()
        try Data(#"{"versionCode":7}"#.utf8).write(to: URL(fileURLWithPath: "\(dir)/app.json"))
        try Data("x".utf8).write(to: URL(fileURLWithPath: "\(dir)/other.txt"))
        let center = AndroidCenter(sender: nil, file: "\(dir)/devices.json")
        var site = Site(owner: owner, webDir: tempDir(), avatarDir: tempDir(), strings: Data("{}".utf8))
        site.androidDir = dir
        site.android = { p, h, b in await center.handle(path: p, headers: h, body: b) }
        let ch = try await Server(engine: makeEngine().0).listen(host: "127.0.0.1", port: 0, site: site)
        defer { _ = ch.close() }
        func status(_ method: String, _ path: String, _ headers: [String: String]) async throws -> Int {
            var r = URLRequest(url: URL(string: "http://127.0.0.1:\(ch.localAddress!.port!)\(path)")!)
            r.httpMethod = method
            if method == "POST" { r.httpBody = Data("{}".utf8) }
            for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
            return ((try await URLSession.shared.data(for: r)).1 as! HTTPURLResponse).statusCode
        }
        let login = ["Tailscale-User-Login": owner, "Host": "box.ts.net:8445"], own = login.merging(["Origin": "https://box.ts.net:8445"]) { $1 }
        #expect(try await status("POST", "/android/register", login) == 403)
        #expect(try await status("POST", "/android/register", login.merging(["Origin": "https://evil.example"]) { $1 }) == 403)
        #expect(try await status("POST", "/android/register", own) == 503)
        #expect(try await status("POST", "/android/action", own) == 403)
        #expect(try await status("GET", "/android/app.json", [:]) == 403)
        #expect(try await status("GET", "/android/app.json", login) == 200)
        #expect(try await status("GET", "/android/orca-agents.apk", login) == 404)
        #expect(try await status("GET", "/android/other.txt", login) == 404)
    }
}
