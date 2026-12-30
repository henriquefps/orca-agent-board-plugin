import Foundation
import NIOEmbedded
import NIOHTTP1
import OrcaLink
import Testing
@testable import EngineKit

/// Files a chat cites: `chat.files` resolves them on the host (the demo's invented files here) and gives tokens;
/// `/chat/file` streams them with Range, a type from a fixed list and a sandbox for anything that could run script.
extension ChatTests {
    static let mine = HTTPHeaders([("Tailscale-User-Login", "me@example.com"), ("Host", "box.ts.net:8445"), ("Sec-Fetch-Site", "same-origin")])

    /// A browser on the demo board asks about `paths` in its first chat; the answers by path.
    func askFiles(_ s: Server, _ paths: [String]) async throws -> (key: String, files: [String: WireValue]) {
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        let first = try await lines(ch) { ls in ls.contains { $0["board"] != nil } }
        let cards = first.first { $0["board"] != nil }?["board"]?["items"]?.array ?? []
        let key = try #require(cards.first { $0["chat"] == .bool(true) }?["id"]?.string)
        let list = String(decoding: try JSONSerialization.data(withJSONObject: paths), as: UTF8.self)
        s.receive(id, #"{"id":"f","type":"chat.files","key":"\#(key)","paths":\#(list)}"#)
        let r = try await lines(ch) { ls in self.reply(ls, "f") != nil }
        let files = reply(r, "f")?["result"]?["files"]?.array ?? []
        s.closed(id)
        return (key, Dictionary(files.compactMap { f in f["path"]?.string.map { ($0, f) } }, uniquingKeysWith: { a, _ in a }))
    }

    func body(_ r: Site.Response) async throws -> Data {
        guard let st = r.stream else { return r.body }
        var d = Data()
        for try await part in st() { d.append(part) }
        return d
    }

    func header(_ r: Site.Response, _ name: String) -> String? { r.extra.first { $0.0.lowercased() == name.lowercased() }?.1 }

    @Test func citedFilesGetTokensAndMissingOnesDont() async throws {
        let (_, s) = await served()
        let (_, f) = try await askFiles(s, ["docs/screenshots/profiles-empty.png", "~/Downloads/profiles-walkthrough.webm", "~/Downloads/profiles-report.pdf",
                                            "notes/profiles-plan.md", "/tmp/profiles-crash.log", "https://example.com/a.png", "notes/profiles-plan.md"])
        #expect(f["docs/screenshots/profiles-empty.png"]?["kind"]?.string == "image" && f["docs/screenshots/profiles-empty.png"]?["token"]?.string?.count == 32)
        #expect(f["~/Downloads/profiles-walkthrough.webm"]?["kind"]?.string == "video")
        #expect(f["~/Downloads/profiles-report.pdf"]?["kind"]?.string == "pdf" && f["~/Downloads/profiles-report.pdf"]?["size"]?.int == DemoFiles.pdf.utf8.count)
        #expect(f["notes/profiles-plan.md"]?["kind"]?.string == "text" && f["notes/profiles-plan.md"]?["name"]?.string == "profiles-plan.md")
        #expect(f["/tmp/profiles-crash.log"]?["exists"] == .bool(false) && f["/tmp/profiles-crash.log"]?["token"] == nil)
        // A URL is never sent to the host; a path asked twice is answered once.
        #expect(f["https://example.com/a.png"] == nil && f.count == 5)
    }

    @Test func aTokenStreamsItsFileWholeOrByRange() async throws {
        let (_, s) = await served()
        let (_, f) = try await askFiles(s, ["~/Downloads/profiles-walkthrough.webm", "docs/screenshots/profiles-empty.png", "notes/profiles-plan.md"])
        let video = try #require(f["~/Downloads/profiles-walkthrough.webm"]?["token"]?.string)
        let bytes = try #require(DemoFiles.all["~/Downloads/profiles-walkthrough.webm"]?.data)

        let whole = await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(video)", headers: Self.mine, body: Data(), owner: "me@example.com")
        #expect(whole.status == .ok && whole.type == "video/webm" && whole.length == Int64(bytes.count))
        let wholeBytes = try await body(whole)
        #expect(wholeBytes == bytes)
        #expect(header(whole, "Accept-Ranges") == "bytes" && header(whole, "Cache-Control") == "no-store" && header(whole, "Content-Disposition") == nil)
        #expect(whole.csp?.hasPrefix("sandbox") == true)

        var ranged = Self.mine; ranged.add(name: "Range", value: "bytes=100-")
        let part = await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(video)", headers: ranged, body: Data(), owner: "me@example.com")
        #expect(part.status == .partialContent && header(part, "Content-Range") == "bytes 100-\(bytes.count - 1)/\(bytes.count)")
        let partBytes = try await body(part)
        #expect(partBytes == bytes.subdata(in: 100..<bytes.count))

        var past = Self.mine; past.add(name: "Range", value: "bytes=\(bytes.count)-")
        let none = await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(video)", headers: past, body: Data(), owner: "me@example.com")
        #expect(none.status == .rangeNotSatisfiable && header(none, "Content-Range") == "bytes */\(bytes.count)")

        // Larger than a chunk: read in 512 KiB parts, joined.
        let image = try #require(f["docs/screenshots/profiles-empty.png"]?["token"]?.string)
        let png = await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(image)", headers: Self.mine, body: Data(), owner: "me@example.com")
        let pngBytes = try await body(png)
        #expect(png.type == "image/png" && pngBytes == DemoFiles.all["docs/screenshots/profiles-empty.png"]?.data)

        let text = try #require(f["notes/profiles-plan.md"]?["token"]?.string)
        let dl = await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(text)&dl=1", headers: Self.mine, body: Data(), owner: "me@example.com")
        #expect(dl.type == "application/octet-stream" && header(dl, "Content-Disposition")?.hasPrefix("attachment; filename=\"profiles-plan.md\"") == true)
        let inline = await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(text)", headers: Self.mine, body: Data(), owner: "me@example.com")
        #expect(inline.type == "text/plain; charset=utf-8" && header(inline, "Content-Disposition") == nil)
    }

    @Test func fileTokensAreRefusedToOthersAndExpire() async throws {
        let (_, s) = await served()
        let (_, f) = try await askFiles(s, ["notes/profiles-plan.md"])
        let token = try #require(f["notes/profiles-plan.md"]?["token"]?.string)
        var cross = Self.mine; cross.replaceOrAdd(name: "Sec-Fetch-Site", value: "cross-site")
        #expect(await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(token)", headers: cross, body: Data(), owner: "me@example.com").status == .forbidden)
        var other = Self.mine; other.replaceOrAdd(name: "Tailscale-User-Login", value: "someone@example.com")
        #expect(await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(token)", headers: other, body: Data(), owner: "me@example.com").status == .forbidden)
        #expect(await s.chatHTTP(method: .GET, uri: "/chat/file?t=0123456789abcdef0123456789abcdef", headers: Self.mine, body: Data(), owner: "me@example.com").status == .notFound)
        var post = Self.mine; post.add(name: "Origin", value: "https://box.ts.net:8445")
        #expect(await s.chatHTTP(method: .POST, uri: "/chat/file?t=\(token)", headers: post, body: Data(), owner: "me@example.com").status == .methodNotAllowed)
        // 15 minutes after its last use, a token is gone.
        let links = s.chats.fileLinks
        let later = Date().addingTimeInterval(ChatFileLinks.ttl + 1)
        links.now = { later }
        #expect(await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(token)", headers: Self.mine, body: Data(), owner: "me@example.com").status == .notFound)
    }

    /// The phone opens every file from the board's own page (`same-origin`). A request that arrives without that page
    /// (`none`: a tab an installed app opened outside itself; `cross-site`; `same-site`) is refused, token or not.
    @Test func fileRouteAcceptsOnlyTheBoardsOwnPage() async throws {
        let (_, s) = await served()
        let (_, f) = try await askFiles(s, ["~/Downloads/profiles-report.pdf"])
        let token = try #require(f["~/Downloads/profiles-report.pdf"]?["token"]?.string)
        func status(_ site: String?, _ uri: String) async -> HTTPResponseStatus {
            var h = Self.mine
            if let site { h.replaceOrAdd(name: "Sec-Fetch-Site", value: site) } else { h.remove(name: "Sec-Fetch-Site") }
            return await s.chatHTTP(method: .GET, uri: uri, headers: h, body: Data(), owner: "me@example.com").status
        }
        #expect(await status("same-origin", "/chat/file?t=\(token)&dl=1") == .ok)
        for site in ["none", "cross-site", "same-site"] { #expect(await status(site, "/chat/file?t=\(token)&dl=1") == .forbidden) }
        #expect(await status("same-origin", "/chat/file") == .notFound)
    }

    @Test func aLapsedGrantIsResolvedAgainOnce() async throws {
        let (e, s) = await served()
        let host = LapsingGrants()
        e.chatPortOverride = host
        let (_, f) = try await askFiles(s, ["~/Downloads/profiles-report.pdf"])
        let token = try #require(f["~/Downloads/profiles-report.pdf"]?["token"]?.string)
        host.lapse = true
        let r = await s.chatHTTP(method: .GET, uri: "/chat/file?t=\(token)", headers: Self.mine, body: Data(), owner: "me@example.com")
        let pdf = try await body(r)
        #expect(r.status == .ok && pdf == Data(DemoFiles.pdf.utf8))
        #expect(host.resolves == 2)
    }

    @Test func hostsWithoutTheMethodsKeepPathsAsText() async throws {
        let (e, s) = await served()
        e.chatPortOverride = FakeChatHost()
        let (_, f) = try await askFiles(s, ["notes/profiles-plan.md"])
        #expect(f["notes/profiles-plan.md"]?["exists"] == .bool(false) && f["notes/profiles-plan.md"]?["token"] == nil)
    }

    /// A screenshot the demo's agent read shows under its steps: `/chat/image` reads it on the host (`files.readChatImage`
    /// there), as an image type from the fixed list, never cached; anything else is not found.
    @Test func aStepsImageIsReadOnItsHost() async throws {
        let (_, s) = await served()
        let (key, _) = try await askFiles(s, [])
        func get(_ path: String) async -> Site.Response {
            func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
            return await s.chatHTTP(method: .GET, uri: "/chat/image?key=\(q(key))&path=\(q(path))",
                             headers: Self.mine, body: Data(), owner: "me@example.com")
        }
        let r = await get(DemoChat.screenshot)
        #expect(r.status == .ok && r.type == "image/png" && r.body == DemoFiles.all["docs/screenshots/profiles-empty.png"]?.data)
        #expect(header(r, "Cache-Control") == "no-store" && r.csp?.hasPrefix("sandbox") == true)
        // The second screenshot, so the viewer has a set of the chat's images to step through.
        #expect(await get(DemoChat.screenshotFixed).body == DemoChat.screenshotFixedPNG)
        #expect(DemoChat.shared.items("c-x").compactMap { ChatItem(LinkJSON($0)).images }.flatMap { $0 } == [DemoChat.screenshot, DemoChat.screenshotFixed])
        #expect(await get("/work/profiles/other.png").status == .notFound)
        #expect(ChatRoutes.image(Data("<svg/>".utf8), mime: "image/svg+xml") == nil && ChatRoutes.image(Data("x".utf8), mime: "text/html") == nil)
        #expect(ChatRoutes.image(Data("x".utf8), mime: "IMAGE/WEBP")?.type == "image/webp")
    }

    /// The phone keeps an image and a visual with their chat: what it has already is not sent again, in either theme, and what
    /// only stands in for a visual carries no tag to keep it by.
    @Test func whatThePhoneHasIsNotSentAgain() async throws {
        let (e, s) = await served()
        let (key, _) = try await askFiles(s, [])
        func get(_ what: String, has tag: String? = nil) async -> Site.Response {
            var h = Self.mine
            if let tag { h.add(name: "If-None-Match", value: "\"\(tag)\"") }
            return await s.chatHTTP(method: .GET, uri: "/chat/\(what)&key=\(key.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)", headers: h, body: Data(), owner: "me@example.com")
        }
        for (what, again) in [("image?path=\(DemoChat.screenshot)", "image?path=\(DemoChat.screenshot)"), ("visual?file=shot.png&dark=0", "visual?file=shot.png&dark=1")] {
            let r = await get(what), tag = try #require(header(r, "X-Copy"))
            #expect(r.status == .ok && header(r, "Cache-Control") == "no-store")
            let same = await get(again, has: tag), other = await get(again, has: "0123")
            #expect(same.status == .notModified && same.body.isEmpty && other.status == .ok && other.body.count == r.body.count + (what == again ? 0 : -1))
        }
        e.chatPortOverride = LapsingGrants()
        let old = await get("visual?file=old.png"), part = await get("visual?file=part.html")
        #expect(old.status == .ok && header(old, "X-Copy") == nil && part.status == .ok && header(part, "X-Copy") == nil)
    }

    /// A screenshot deleted after the agent read it still shows, from the copy its read returned.
    @Test func aReadImageThatIsGoneShowsItsCopy() async throws {
        let (_, s) = await served()
        let (key, _) = try await askFiles(s, [])
        let copy = try await DemoChat.shared.chatUpload("c-x", name: "shot.png", bytes: DemoChat.screenshotFixedPNG)
        func get(_ path: String, copy: String) async -> Site.Response {
            func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
            return await s.chatHTTP(method: .GET, uri: "/chat/image?key=\(q(key))&path=\(q(path))&copy=\(q(copy))", headers: Self.mine, body: Data(), owner: "me@example.com")
        }
        let r = await get("/tmp/gone.png", copy: copy)
        #expect(r.status == .ok && r.type == "image/png" && r.body == DemoChat.screenshotFixedPNG)
        #expect(await get(DemoChat.screenshot, copy: copy).body == DemoFiles.all["docs/screenshots/profiles-empty.png"]?.data) // the file itself comes first
        #expect(await get("/tmp/gone.png", copy: "/tmp/gone-too.png").status == .notFound)
    }

    /// A draft's image: "not found" only when its host says so, since the phone then drops it from the draft.
    @Test func aHostThatDoesNotAnswerHasNotLostTheImage() async throws {
        let (e, s) = await served()
        let (key, _) = try await askFiles(s, [])
        e.chatPortOverride = LapsingGrants()
        func get(_ name: String) async -> Site.Response {
            func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
            return await s.chatHTTP(method: .HEAD, uri: "/chat/image?key=\(q(key))&path=\(q("/home/me/.config/orca/agent-session-attachments/0b1c2d3e-0000-4000-a000-000000000001/\(name)"))",
                                    headers: Self.mine, body: Data(), owner: "me@example.com")
        }
        #expect(await get("gone.png").status == .notFound)
        #expect(await get("asleep.png").status == .badGateway)
    }

    /// "Search filters" waits on a sign-in too: an approval whose subject is a page to open, as Orca writes an agent's
    /// URL request; the other chats have none.
    @Test func theDemoAsksForASignIn() {
        let urls = { (sid: String) in DemoChat.shared.items(sid).map { ChatItem(LinkJSON($0)) }.filter { $0.subject == "url" } }
        let s = urls(DemoChat.compacting)
        #expect(s.count == 1 && s[0].url?.hasPrefix("https://linear.app/") == true && s[0].resolution == "pending" && s[0].options?.map(\.id) == ["open", "decline"])
        #expect(urls("c-x").isEmpty)
    }

    @Test func typesComeFromAFixedListAndNothingRunsAsAPage() {
        typealias P = ChatFilePolicy
        #expect(P.kind(name: "a.PNG") == .image && P.kind(name: "a.mp4") == .video && P.kind(name: "a.m4a") == .audio && P.kind(name: "a.pdf") == .pdf)
        #expect(P.kind(name: "a.swift") == .text && P.kind(name: "a.swift", binary: true) == .other && P.kind(name: "Dockerfile") == .text)
        #expect(P.kind(name: "a.exe") == .other && P.kind(name: "noext") == .other && P.kind(name: ".png") == .other)
        // HTML, XML and the like show as text, in a sandbox.
        for n in ["a.html", "a.htm", "a.xhtml", "a.xml"] {
            let h = P.headers(name: n, kind: P.kind(name: n), size: 10, download: false)
            #expect(h.type == "text/plain; charset=utf-8" && h.csp.hasPrefix("sandbox") && h.disposition == nil)
        }
        // An SVG shows in an <img>, and downloads when opened as a page.
        let svg = P.headers(name: "a.svg", kind: .image, size: 10, download: false)
        #expect(svg.type == "image/svg+xml" && svg.csp.hasPrefix("sandbox") && svg.disposition?.hasPrefix("attachment") == true)
        let other = P.headers(name: "run.sh.exe", kind: .other, size: 10, download: false)
        #expect(other.type == "application/octet-stream" && other.csp.hasPrefix("sandbox") && other.disposition?.hasPrefix("attachment") == true)
        // Past the inline cap a file downloads; video streams at any size.
        #expect(P.headers(name: "big.log", kind: .text, size: 3 << 20, download: false).disposition != nil)
        #expect(P.headers(name: "big.png", kind: .image, size: 41 << 20, download: false).disposition != nil)
        #expect(P.headers(name: "big.mp4", kind: .video, size: 4 << 30, download: false).disposition == nil)
        #expect(P.headers(name: "r.pdf", kind: .pdf, size: 10, download: false).disposition == nil)
        // A name with quotes or accents stays one header value.
        #expect(P.headers(name: "relatório \"final\".txt", kind: .text, size: 1, download: true).disposition
            == "attachment; filename=\"relat_rio _final_.txt\"; filename*=UTF-8''relat%C3%B3rio%20%22final%22.txt")
    }

    @Test func rangesAreReadAsRFC9110Says() {
        typealias P = ChatFilePolicy
        #expect(P.range(nil, size: 100) == .full)
        #expect(P.range("bytes=0-", size: 100) == .part(0, 99))
        #expect(P.range("bytes=10-19", size: 100) == .part(10, 19))
        #expect(P.range("bytes=90-200", size: 100) == .part(90, 99))
        #expect(P.range("bytes=-10", size: 100) == .part(90, 99))
        #expect(P.range("bytes=-500", size: 100) == .part(0, 99))
        #expect(P.range("bytes=100-", size: 100) == .unsatisfiable)
        #expect(P.range("bytes=-0", size: 100) == .unsatisfiable)
        #expect(P.range("bytes=5-1", size: 100) == .full)
        #expect(P.range("bytes=0-1,5-6", size: 100) == .full)
        #expect(P.range("items=0-1", size: 100) == .full)
        #expect(P.range("bytes=a-b", size: 100) == .full)
        #expect(P.range("bytes=0-", size: 0) == .unsatisfiable)
    }

    @Test func pathsTheBrowserMaySend() {
        #expect(ChatFilePolicy.acceptable("~/Downloads/a b.png") && ChatFilePolicy.acceptable("C:\\Users\\me\\a.txt"))
        #expect(!ChatFilePolicy.acceptable("") && !ChatFilePolicy.acceptable("https://x/a.png") && !ChatFilePolicy.acceptable("a\nb.txt")
            && !ChatFilePolicy.acceptable(String(repeating: "a", count: 1025)))
    }

    @Test func tokensAreCapped() {
        let links = ChatFileLinks()
        let e = ChatFileLinks.Entry(key: "k", host: "h", sessionId: "s", worktree: "id:w", pathText: "a.txt", source: .workspace(worktree: "id:w", relativePath: "a.txt"),
                                    name: "a.txt", kind: .text, expires: Date().addingTimeInterval(60))
        let first = links.mint(e)
        for _ in 0..<ChatFileLinks.maxTokens { _ = links.mint(e) }
        #expect(links.tokens.count == ChatFileLinks.maxTokens && links.entry(first) == nil)
    }
}

/// The demo's files behind a host whose grants lapse once (`terminal_file_grant_expired`), as Orca's do after 10 minutes.
final class LapsingGrants: ChatPort, @unchecked Sendable {
    let demo = DemoChat.shared
    private let lock = NSLock()
    private var _lapse = false, _resolves = 0
    var lapse: Bool { get { lock.withLock { _lapse } } set { lock.withLock { _lapse = newValue } } }
    var resolves: Int { lock.withLock { _resolves } }
    func resolveChatPath(worktree: String, sessionId: String, pathText: String) async throws -> PathResolution {
        lock.withLock { _resolves += 1 }
        return try await demo.resolveChatPath(worktree: worktree, sessionId: sessionId, pathText: pathText)
    }
    func fileStat(_ source: FileSource) async throws -> FileStat {
        if case .grant = source, lock.withLock({ let l = _lapse; _lapse = false; return l }) { throw RPCError(code: "terminal_file_grant_expired", message: "Grant expired") }
        return try await demo.fileStat(source)
    }
    func fileChunk(_ source: FileSource, offset: Int64, length: Int) async throws -> FileChunk { try await demo.fileChunk(source, offset: offset, length: length) }
    func supports(_ capability: String) -> Bool { true }
    func chatStream(_ sessionId: String) -> ChatStream { demo.chatStream(sessionId) }
    func chatHistory(_ sessionId: String, before cursor: ChatCursor, limit: Int) async throws -> ChatPage { try await demo.chatHistory(sessionId, before: cursor, limit: limit) }
    func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String], queue: Bool, continuing: String?, operationId: String?) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    func chatCancel(_ sessionId: String, fence: Int64?) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    func chatDeleteQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    func chatSendQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    func chatApprove(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, optionId: String, feedback: String?) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    func chatAnswer(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, answers: [ChatAnswer]) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    func chatSetOption(_ sessionId: String, fence: Int64?, key: String, value: String) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    func chatItem(_ sessionId: String, itemId: String) async throws -> ChatItem { throw RPCError(code: "not_found", message: "") }
    func chatCommands(_ sessionId: String) async throws -> [ChatCommand] { [] }
    func chatOptions(_ sessionId: String) async throws -> ChatOptions { throw RPCError(code: "not_found", message: "") }
    func chatUpload(_ sessionId: String, name: String, bytes: Data) async throws -> String { "" }
    /// A host from before images could be named, and one that stops answering midway.
    func chatVisual(_ sessionId: String, file: String) async throws -> String? {
        if file == "old.png" { throw RPCError(code: "invalid_argument", message: "file") }
        return #"<img src="a.png">"#
    }
    func chatVisualImage(_ sessionId: String, src: String, maxBytes: Int) async throws -> (data: Data, mime: String)? { throw RPCError(code: "runtime_timeout", message: "no answer") }
    func chatAttachment(path: String) async throws -> (data: Data, mime: String)? {
        throw RPCError(code: path.contains("asleep") ? "runtime_timeout" : "not_found", message: "no")
    }
    func chatHostImage(worktree: String, path: String) async throws -> (data: Data, mime: String)? { nil }
    func chatCreate(worktree: String, agent: String) async throws -> String { "" }
    func chatAgents() async throws -> [String] { [] }
}
