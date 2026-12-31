import AgentBoardCore
import Foundation
import NIOCore
import NIOEmbedded
import NIOHTTP1
import NIOWebSocket
import Testing
@testable import EngineKit

/// `--serve`'s chat: `chat.*` messages over the WebSocket (on the demo's invented chat) and the HTTP routes' rules.
@MainActor
@Suite struct ChatTests {
    func served() async -> (Engine, Server) {
        _ = testSetup
        var o = Engine.Options()
        o.paths = testPaths(tempDir())
        o.demo = true
        o.poll = false
        let box = ServerBox()
        let e = Engine(storage: MemoryPrefsStorage([:]), send: { line in Task { @MainActor in box.server?.route(line) } }, options: o)
        let s = Server(engine: e)
        box.server = s
        e.inputs.mobileLinks = true
        e.fanout = { full in s.fanout(full: full) }
        await e.refresh()
        return (e, s)
    }

    func lines(_ ch: EmbeddedChannel, wait: UInt64 = 400_000_000) async throws -> [WireValue] {
        try await Task.sleep(nanoseconds: wait)
        var out: [WireValue] = []
        while let f = try ch.readOutbound(as: WebSocketFrame.self) {
            if let v = WireValue.parse(Data(String(buffer: f.data).utf8)) { out.append(v) }
        }
        return out
    }

    /// Lines until `done` holds for what arrived (or 5 s), so a slow machine doesn't fail on timing.
    func lines(_ ch: EmbeddedChannel, until done: ([WireValue]) -> Bool) async throws -> [WireValue] {
        var out: [WireValue] = []
        for _ in 0..<50 {
            out += try await lines(ch, wait: 100_000_000)
            if done(out) { break }
        }
        return out
    }

    func reply(_ ls: [WireValue], _ id: String) -> WireValue? { ls.first { $0["type"]?.string == "reply" && $0["id"]?.string == id } }

    /// Send all: the demo's chat that queues while it works lists two cards (the first with the queue's revision) and its
    /// running turn's id; `chat.queue.sendAll` joins them to the turn as one message, and the queue empties.
    @Test func sendAllJoinsTheQueueToTheRunningTurn() async throws {
        let (_, s) = await served()
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        let first = try await lines(ch) { ls in ls.contains { $0["board"] != nil } }
        let cards = first.first { $0["board"] != nil }?["board"]?["items"]?.array ?? []
        let key = try #require(cards.first { $0["chat"] == .bool(true) && $0["id"]?.string?.hasSuffix("|c-price") == true }?["id"]?.string)
        s.receive(id, #"{"id":"1","type":"chat.open","key":"\#(key)"}"#)
        let opened = try await lines(ch) { ls in self.reply(ls, "1") != nil && ls.contains { $0["type"]?.string == "chat.frame" } }
        #expect(reply(opened, "1")?["result"]?["caps"]?.strings?.contains("agent-session.queue-batch-live.v1") == true)
        let page = try #require(opened.first { $0["type"]?.string == "chat.frame" }?["page"])
        let queued = page["queued"]?.array ?? []
        #expect(queued.compactMap { $0["id"]?.string } == ["qb1", "qb2"] && queued.first?["batchRevision"]?.string == "demo-queue-1")
        #expect(page["items"]?.array?.contains { $0["kind"]?.string == "turn" && $0["turnId"]?.string == "demo-run-2" } == true)
        s.receive(id, #"{"id":"2","type":"chat.queue.sendAll","key":"\#(key)","revision":"demo-queue-1","messageIds":["qb1"]}"#)
        s.receive(id, #"{"id":"3","type":"chat.queue.sendAll","key":"\#(key)","revision":"demo-queue-1","messageIds":["qb1","qb2"],"liveTurnId":"demo-run-2"}"#)
        // Other tests share the demo and write to their own chats: look for this chat's frame by its text.
        let joined = { (f: WireValue) in f["type"]?.string == "chat.frame" && f["items"]?.array?.first?["text"]?.string?.contains("price of zero") == true }
        let sent = try await lines(ch) { ls in self.reply(ls, "2") != nil && self.reply(ls, "3") != nil && ls.contains(where: joined) }
        #expect(reply(sent, "2")?["ok"] == .bool(false))
        #expect(reply(sent, "3")?["ok"] == .bool(true))
        #expect(sent.first(where: joined)?["queued"]?.array?.isEmpty == true)
    }

    @Test func aBrowserOpensAChatGetsItsFramesAndWrites() async throws {
        let (_, s) = await served()
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        let first = try await lines(ch) { ls in ls.contains { $0["board"] != nil } }
        let cards = first.first { $0["board"] != nil }?["board"]?["items"]?.array ?? []
        // Structured chats on a machine connected over OrcaLink open here; the CLI-read machine's don't.
        let chatCard = try #require(cards.first { $0["chat"] == .bool(true) })
        #expect(cards.contains { $0["chat"] == nil && $0["host"]?.string == "Build server" } || !cards.contains { $0["host"]?.string == "Build server" })
        let key = try #require(chatCard["id"]?.string)

        s.receive(id, #"{"id":"1","type":"chat.open","key":"\#(key)"}"#)
        let opened = try await lines(ch) { ls in self.reply(ls, "1") != nil && ls.contains { $0["type"]?.string == "chat.frame" } }
        let header = try #require(reply(opened, "1")?["result"])
        #expect(header["key"]?.string == key && header["machine"]?.string != nil && header["sessionRef"]?.string?.hasPrefix("orca_session_id:") == true)
        #expect(header["caps"]?.strings?.contains("agent-session.queued-messages.v2") == true)
        let page = try #require(opened.first { $0["type"]?.string == "chat.frame" }?["page"])
        let items = page["items"]?.array ?? []
        #expect(items.contains { $0["kind"]?.string == "approval" && $0["resolution"]?.string == "pending" })
        #expect(items.contains { $0["kind"]?.string == "question" })
        #expect(items.contains { $0["edits"]?.array?.first?["added"]?.int == 4 })
        #expect(page["queued"]?.array?.count == 1 && page["working"] == .bool(true))
        // Another agent's mail reaches the browser with its sender and fields; the person's messages have none.
        let mail = try #require(items.first { $0["id"]?.string == "m1" }?["from"])
        #expect(mail["kind"]?.string == "mail" && mail["senders"]?.array?.first?["agent"]?.string == "codex")
        #expect(mail["mail"]?.array?.first?["type"]?.string == "worker_done" && mail["mail"]?.array?.first?["subject"]?.string == "Tests: empty and removed profiles covered")
        #expect(mail["mail"]?.array?.first?["body"]?.string?.hasPrefix("Added three cases") == true)
        #expect(items.first { $0["id"]?.string == "u1" }?["from"] == nil)
        #expect(s.chats.subscriptions == 1)

        s.receive(id, #"{"id":"2","type":"chat.send","key":"\#(key)","text":"Ship it","files":["/tmp/a b.txt"]}"#)
        let sent = try await lines(ch) { ls in self.reply(ls, "2") != nil && ls.contains { $0["type"]?.string == "chat.frame" } }
        #expect(reply(sent, "2")?["ok"] == .bool(true))
        let batch = try #require(sent.first { $0["type"]?.string == "chat.frame" && $0["items"] != nil })
        #expect(batch["items"]?.array?.first?["text"]?.string == "Ship it\n@\"/tmp/a b.txt\"")

        s.receive(id, #"{"id":"3","type":"chat.approve","key":"\#(key)","itemId":"p1","rev":1,"optionId":"allow"}"#)
        s.receive(id, #"{"id":"4","type":"chat.answer","key":"\#(key)","itemId":"q1","rev":1,"answers":[{"questionId":"q1","optionIds":["q1:main"]}]}"#)
        s.receive(id, #"{"id":"5","type":"chat.item","key":"\#(key)","itemId":"t5"}"#)
        s.receive(id, #"{"id":"6","type":"chat.options","key":"\#(key)"}"#)
        s.receive(id, #"{"id":"7","type":"chat.answer","key":"\#(key)","itemId":"q1","rev":1,"answers":[]}"#)
        s.receive(id, #"{"id":"8","type":"chat.queue.send","key":"\#(key)","messageId":"qm1"}"#)
        let more = try await lines(ch) { ls in ["3", "4", "5", "6", "7", "8"].allSatisfy { self.reply(ls, $0) != nil } }
        #expect(reply(more, "3")?["ok"] == .bool(true) && reply(more, "4")?["ok"] == .bool(true))
        #expect(reply(more, "5")?["result"]?["output"]?.string?.contains("3 tests passed") == true)
        #expect(reply(more, "6")?["result"]?["models"]?.array?.count == 4)
        #expect(reply(more, "6")?["result"]?["effort"]?.string == "high")
        #expect(reply(more, "6")?["result"]?["efforts"]?.array?.compactMap { $0["value"]?.string } == ["low", "medium", "high", "xhigh", "max"])
        #expect(reply(more, "7")?["ok"] == .bool(false))
        #expect(reply(more, "8")?["ok"] == .bool(true))

        // Leaving ends its chats on the host.
        s.closed(id)
        #expect(s.chats.subscriptions == 0)
    }

    @Test func usageComesFromTheChatsHost() async throws {
        let (_, s) = await served()
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        let first = try await lines(ch) { ls in ls.contains { $0["board"] != nil } }
        let key = try #require(first.first { $0["board"] != nil }?["board"]?["items"]?.array?.first { $0["chat"] == .bool(true) }?["id"]?.string)
        s.receive(id, #"{"id":"1","type":"chat.open","key":"\#(key)"}"#)
        s.receive(id, #"{"id":"2","type":"chat.options","key":"\#(key)"}"#)
        s.receive(id, #"{"id":"3","type":"chat.usage","key":"\#(key)"}"#)
        let r = try await lines(ch) { ls in ["1", "2", "3"].allSatisfy { self.reply(ls, $0) != nil } }
        // `/usage` is offered where the host serves it to paired devices and the chat's options report it.
        #expect(reply(r, "1")?["result"]?["caps"]?.strings?.contains("agent-session.account-usage.phone.v1") == true)
        #expect(reply(r, "2")?["result"]?["accountUsage"] == .bool(true))
        let u = try #require(reply(r, "3")?["result"])
        #expect(u["status"]?.string == "ok" && u["provider"]?.string == "claude" && u["account"]?["kind"]?.string == "managed")
        #expect(u["windows"]?.array?.compactMap { $0["label"]?.string } == ["5h", "7d", "Fable"])
        #expect(u["windows"]?.array?.first?["usedPercent"]?.int == 42 && u["windows"]?.array?.first?["resetsAt"] != nil)
        s.closed(id)
    }

    @Test func onlyOpenStructuredChatsTakeMessages() async throws {
        let (_, s) = await served()
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        _ = try await lines(ch)
        s.receive(id, #"{"id":"1","type":"chat.send","key":"nope","text":"hi"}"#)
        s.receive(id, #"{"id":"2","type":"chat.open","key":"nope"}"#)
        let r = try await lines(ch) { ls in self.reply(ls, "1") != nil && self.reply(ls, "2") != nil }
        #expect(reply(r, "1")?["error"]?["code"]?.string == "not_found")
        #expect(reply(r, "2")?["error"]?["code"]?.string == "not_found")
        s.closed(id)
    }

    /// A group member's chat: no message goes out, however it is asked for; stop and answers to its prompts do.
    @Test func aGroupMembersChatTakesNoMessage() async throws {
        let (e, s) = await served()
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        _ = try await lines(ch)
        let key = try #require(e.inputs.snapshot.workspaces.flatMap(\.agents).first { $0.orcaSessionId == "bot-group-member-demo" }?.id)
        // Not open yet (the Inbox's Go ahead), then open.
        s.receive(id, #"{"id":"1","type":"chat.send","key":"\#(key)","text":"Go ahead"}"#)
        s.receive(id, #"{"id":"2","type":"chat.open","key":"\#(key)"}"#)
        var r = try await lines(ch) { ls in self.reply(ls, "1") != nil && self.reply(ls, "2") != nil }
        #expect(reply(r, "1")?["error"]?["code"]?.string == "group_member")
        s.receive(id, #"{"id":"3","type":"chat.send","key":"\#(key)","text":"hi"}"#)
        s.receive(id, #"{"id":"4","type":"chat.queue.send","key":"\#(key)","messageId":"qm1"}"#)
        s.receive(id, #"{"id":"5","type":"chat.queue.sendAll","key":"\#(key)","revision":"r","messageIds":["a","b"]}"#)
        s.receive(id, #"{"id":"6","type":"chat.autoContinue","key":"\#(key)","turnItemId":"t","resetsAt":1,"on":true}"#)
        s.receive(id, #"{"id":"7","type":"chat.cancel","key":"\#(key)"}"#)
        s.receive(id, #"{"id":"8","type":"reply.open","agentId":"\#(key)"}"#)
        s.receive(id, #"{"id":"9","type":"chat.rewind","key":"\#(key)","itemId":"u1","epoch":"demo-1"}"#)
        r = try await lines(ch) { ls in ["3", "4", "5", "6", "7", "8", "9"].allSatisfy { self.reply(ls, $0) != nil } }
        for n in ["3", "4", "5", "6", "9"] { #expect(reply(r, n)?["error"]?["code"]?.string == "group_member", "\(n)") }
        #expect(reply(r, "7")?["ok"] == .bool(true))
        #expect(reply(r, "8")?["result"]?["opened"] == .bool(false))
        // Its Inbox row offers no Go ahead; another chat's still does.
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let rows = Inbox.demoRows(e.inputs.snapshot, now: now).compactMap { e.inboxRowVM($0) }
        #expect(rows.first { $0.key.hasSuffix("|bot-group-member-demo") }.map { $0.turn.goAhead == nil } == true)
        #expect(rows.contains { $0.turn.goAhead == true })
        s.closed(id)
    }

    @Test func structuredSessionComesFromThePaneKey() {
        #expect(structuredSessionId(BoardAgent(id: "w|s", paneKey: "structured-agent-session-abc123:tab-1", kind: .chat)) == "abc123")
        #expect(structuredSessionId(BoardAgent(id: "w|s", paneKey: "tab-1:leaf", kind: .terminal)) == nil)
        #expect(structuredSessionId(BoardAgent(id: "w|s", paneKey: nil, kind: .chat)) == nil)
    }

    @Test func filesAreReferencedAsOrcasComposerDoes() {
        #expect(fileReference("/tmp/a.txt") == "@/tmp/a.txt")
        #expect(fileReference("/tmp/a b.txt") == "@\"/tmp/a b.txt\"")
        #expect(fileReference("/tmp/a \"b\".txt") == "@'/tmp/a \"b\".txt'")
    }

    @Test func chatRoutesRefuseOtherSitesAndOthers() {
        let owner = "owner@example.com"
        let mine = HTTPHeaders([("Tailscale-User-Login", owner), ("Host", "box.ts.net:8445")])
        #expect(ChatRoutes.refusal(method: .GET, headers: mine, owner: owner) == nil)
        var same = mine; same.add(name: "Sec-Fetch-Site", value: "same-origin")
        #expect(ChatRoutes.refusal(method: .GET, headers: same, owner: owner) == nil)
        var cross = mine; cross.add(name: "Sec-Fetch-Site", value: "cross-site")
        #expect(ChatRoutes.refusal(method: .GET, headers: cross, owner: owner) != nil)
        #expect(ChatRoutes.refusal(method: .GET, headers: HTTPHeaders([("Host", "box.ts.net:8445")]), owner: owner) != nil)
        // An upload must come from the board's own page.
        #expect(ChatRoutes.refusal(method: .POST, headers: same, owner: owner) != nil)
        var post = same; post.add(name: "Origin", value: "https://box.ts.net:8445")
        #expect(ChatRoutes.refusal(method: .POST, headers: post, owner: owner) == nil)
        #expect(ChatRoutes.handles("/chat/upload?key=x") && !ChatRoutes.handles("/app.js"))
    }

    @Test func uploadNamesStayPlain() {
        #expect(ChatRoutes.fileName("../../etc/passwd") == "passwd")
        #expect(ChatRoutes.fileName("C:\\photos\\cat.jpg") == "cat.jpg")
        #expect(ChatRoutes.fileName("a\u{0}b\n.txt") == "ab.txt")
        #expect(ChatRoutes.fileName("..") == "file")
        #expect(ChatRoutes.fileName(String(repeating: "é", count: 300)).utf8.count <= 200)
    }

    @Test func visualsInlineLocalImagesAndLoseOutsideOrigins() {
        let html = #"<h1>Chart</h1><img src="plot.png"><img src='https://example.com/x.png'><img alt="a" src="data:image/png;base64,AA"><img src="/abs/b.jpg">"#
        #expect(ChatRoutes.localImageSources(html) == ["plot.png", "/abs/b.jpg"])
        let plain = ChatRoutes.visualDocument("<p>hi</p>", images: [:], dark: true)
        #expect(plain.csp.hasPrefix("sandbox allow-scripts;") && plain.csp.contains("https://cdn.jsdelivr.net") && plain.csp.contains("frame-ancestors 'self'"))
        #expect(plain.body.contains("--background:#0a0a0a") && plain.body.hasSuffix("<p>hi</p>"))
        // What web/media-sw.js changes in the copy it keeps to show it in the other theme.
        #expect(plain.body.hasPrefix(#"<html data-orca-theme="dark">"#))
        let inlined = ChatRoutes.visualDocument(html, images: ["plot.png": "data:image/png;base64,QQ=="], dark: false)
        #expect(inlined.body.contains(#"<img src="data:image/png;base64,QQ==">"#))
        // A name escaped for HTML is asked for as the file is called, and filled in where the page wrote it.
        #expect(ChatRoutes.attributeValue("Ana&#x27;s &amp; Bob&#39;s &quot;plot&quot;.png") == #"Ana's & Bob's "plot".png"#)
        #expect(ChatRoutes.attributeValue("a&b&amp;amp;&#x110000;.png") == "a&b&amp;&#x110000;.png", "decoded once; what is no character stays")
        #expect(!inlined.csp.contains("https://") && inlined.csp.contains("script-src 'nonce-") && inlined.csp.contains("connect-src 'none'"))
    }
}
