import AgentBoardCore
import Crypto
import Foundation
import NIOHTTP1
import OrcaLink

// The chat's HTTP routes, behind the same Tailscale-login check as every file:
// - `POST /chat/upload?key=<card>&name=<file>`: a file for a message (at most `maxUpload`), stored on the chat's host;
//   the Origin must be the board's own page.
// - `GET /chat/visual?key=<card>&file=<name.html or image>&dark=1`: a `::orca-visual` page, its local images inlined, for a
//   sandboxed iframe (`sandbox` in its own CSP too, so it never runs with the board's origin).
// - `GET /chat/image?key=<card>&path=<host path>[&copy=<stored path>]`: an image a message carries or a step showed the
//   agent (a screenshot it read), read as Orca mobile reads it: from the attachment store (`agentSessionAttachment.read`), any other path
//   with `files.readChatImage` in the chat's workspace (the host's chat-image rule decides); `copy`, what the agent's read
//   returned (in the attachment store), when that file can't be read. Two reads at a time; a type
//   from a fixed list (never SVG), `no-store`. A host without the method answers 404 and the phone shows no image.
// - `GET /chat/app?bot=<bot>&page=<name.html>&dark=1`: a page of a bot's app (a Custom block's, or the one that is the whole app), for a sandboxed iframe (BotAppPage.swift).
//   With `part=<name>` in place of `page`: one of the app's parts as JSON, its version in `X-Part`.
// - `GET /chat/file?t=<token>[&dl=1]`: a file the chat cites, by the token `chat.files` gave (ChatFiles.swift).
// An image and a visual the phone may keep with the chat (web/media-sw.js) carry `X-Copy`, a tag of what they are; asked with
// that tag in `If-None-Match` they answer 304 without the bytes. What stands in for one (a visual whose image the host did
// not answer for, the page of a host that can't show it) has no tag.
// The GETs refuse requests another site starts (`Sec-Fetch-Site`), so a page elsewhere can't make the owner's browser
// fetch them.

enum ChatRoutes {
    static let maxUpload = 20 * 1024 * 1024
    /// A visual's images, inlined, in all.
    static let maxVisualImages = 8 * 1024 * 1024

    /// The host did not answer: the file may well be there (the phone keeps a draft's image then, and drops one not found).
    static let unreachable: Set = ["runtime_timeout", "remote_runtime_unavailable"]

    static func handles(_ uri: String) -> Bool { uri.hasPrefix("/chat/") }

    /// Image reads in flight on the hosts: each reply can be megabytes, and a burst overflows a slow link (Orca's phone
    /// keeps two too).
    static let imageReads = Gate(2)

    /// An image's response: its type only from the fixed list (no SVG, which can run script), never cached.
    static func image(_ data: Data, mime: String) -> Site.Response? {
        let m = mime.lowercased()
        guard m != "image/svg+xml", ChatFilePolicy.images.values.contains(m), !data.isEmpty else { return nil }
        var r = Site.Response(status: .ok, type: m, body: data, csp: ChatFilePolicy.sandbox)
        r.extra = [("Cache-Control", "no-store"), ("Cross-Origin-Resource-Policy", "same-origin")]
        return r
    }

    /// `r` as an answer the phone may keep: `X-Copy` tells `bytes` apart, and one it already has goes without them.
    static func keepable(_ r: Site.Response, tagging bytes: Data, _ headers: HTTPHeaders) -> Site.Response {
        let tag = SHA256.hash(data: bytes).prefix(16).map { String(format: "%02x", $0) }.joined()
        var r = r
        r.extra.append(("X-Copy", tag))
        if headers.first(name: "If-None-Match") == "\"\(tag)\"" { r.status = .notModified; r.body = Data() }
        return r
    }

    static func query(_ uri: String) -> (path: String, items: [String: String]) {
        let c = URLComponents(string: uri)
        var items: [String: String] = [:]
        for q in c?.queryItems ?? [] { if let v = q.value { items[q.name] = v } }
        return (c?.path ?? "", items)
    }

    /// Why a chat route is refused, or nil.
    static func refusal(method: HTTPMethod, headers: HTTPHeaders, owner: String) -> String? {
        if let why = ServeAccess.refusal(headers, owner: owner, websocket: method == .POST) { return why }
        if let site = headers.first(name: "Sec-Fetch-Site"), site != "same-origin" { return "cross-site request" }
        return nil
    }

    /// A file name the host may store: its last path part, without control characters, at most 200 bytes.
    static func fileName(_ s: String) -> String {
        let last = s.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        var name = String(last.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }.map(Character.init))
        while name.utf8.count > 200 { name.removeFirst() }
        return name.isEmpty || name == "." || name == ".." ? "file" : name
    }

    static let cdnOrigins = "https://cdn.jsdelivr.net https://unpkg.com https://cdnjs.cloudflare.com https://esm.sh https://fonts.googleapis.com https://fonts.gstatic.com"

    /// The `src` of each `<img>` that names a file on the host (not a URL or inline data), in order, once each.
    static func localImageSources(_ html: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"<img\b[^>]*?\bsrc\s*=\s*(["'])(.*?)\1"#, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        var seen: [String] = []
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let r = Range(m.range(at: 2), in: html) else { continue }
            let src = String(html[r])
            let lower = src.lowercased()
            if lower.hasPrefix("http:") || lower.hasPrefix("https:") || lower.hasPrefix("data:") || lower.hasPrefix("blob:") || src.isEmpty { continue }
            if !seen.contains(src) { seen.append(src) }
        }
        return seen
    }

    /// An attribute's value as the browser reads it: the entities escaping writes and numeric ones.
    /// shortcut: other named ones (`&eacute;`) stay as written; a table of them when agents write any in a file's name.
    static func attributeValue(_ s: String) -> String {
        guard s.contains("&"), let re = try? NSRegularExpression(pattern: "&(?:#[xX]([0-9a-fA-F]{1,6})|#([0-9]{1,7})|(amp|lt|gt|quot|apos|nbsp));") else { return s }
        var out = "", last = s.startIndex
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let whole = Range(m.range, in: s) else { continue }
            func part(_ i: Int) -> String? { Range(m.range(at: i), in: s).map { String(s[$0]) } }
            let code = part(1).flatMap { UInt32($0, radix: 16) } ?? part(2).flatMap { UInt32($0) }
            let named = part(3).flatMap { ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}"][$0] }
            guard let c = named ?? code.flatMap(Unicode.Scalar.init).map({ String(Character($0)) }) else { continue }
            out += s[last..<whole.lowerBound] + c
            last = whole.upperBound
        }
        return out + s[last...]
    }

    /// The page the iframe loads: the board's theme colours and a size reporter first, then the visual. Both themes are in it
    /// and its first tag says which, for the phone to change in the copy it keeps. A page whose
    /// local images were inlined gets no outside origins and only the reporter's script (as Orca's own visuals:
    /// otherwise a script could send the images' bytes away).
    static func visualDocument(_ html: String, images: [String: String], dark: Bool, nonce: String = UUID().uuidString.replacingOccurrences(of: "-", with: "")) -> (body: String, csp: String) {
        var page = html
        for (src, uri) in images {
            page = page.replacingOccurrences(of: "\"\(src)\"", with: "\"\(uri)\"").replacingOccurrences(of: "'\(src)'", with: "'\(uri)'")
        }
        let night = "--background:#0a0a0a;--foreground:#fafafa;--muted:#262626;--muted-foreground:#a3a3a3;--border:#2e2e2e;--card:#171717;--primary:#60a5fa"
        let day = "--background:#ffffff;--foreground:#0a0a0a;--muted:#f5f5f5;--muted-foreground:#737373;--border:#e5e5e5;--card:#ffffff;--primary:#2563eb"
        // The sandbox's opaque origin has no web storage: reading it throws and stops the page's script. It gets one that
        // lasts while the page is open.
        let storage = "for(const n of ['localStorage','sessionStorage']){const m=new Map(),a={getItem:k=>m.has(String(k))?m.get(String(k)):null,setItem(k,v){m.set(String(k),String(v))},"
            + "removeItem(k){m.delete(String(k))},clear(){m.clear()},key:i=>[...m.keys()][i]??null,get length(){return m.size}};"
            + "Object.defineProperty(window,n,{configurable:true,value:new Proxy(a,{get:(_,k)=>k in a?a[k]:m.get(k),set:(_,k,v)=>(m.set(k,String(v)),true),deleteProperty:(_,k)=>(m.delete(k),true)})})}"
        let head = """
        <html data-orca-theme="\(dark ? "dark" : "light")"><style>:root{\(day);--font-sans:Inter,system-ui,sans-serif;--font-mono:ui-monospace,monospace;color-scheme:light}\
        :root:where([data-orca-theme=dark]){\(night);color-scheme:dark}\
        html{background:var(--background);color:var(--foreground);font-family:var(--font-sans);font-size:14px;line-height:1.5}body{margin:0}</style>\
        <script nonce="\(nonce)">\(storage)addEventListener('load',function(){var b=document.body,r=document.createRange(),s=function(){r.selectNodeContents(b);parent.postMessage({type:'orca-visual-size',height:Math.ceil(r.getBoundingClientRect().bottom+scrollY)+12},'*')};s();new ResizeObserver(s).observe(b)})</script>
        """
        let isolated = !images.isEmpty
        let scripts = isolated ? "'nonce-\(nonce)'" : "'unsafe-inline' data: blob: \(cdnOrigins)"
        let assets = isolated ? "'unsafe-inline' data: blob:" : "'unsafe-inline' data: blob: \(cdnOrigins)"
        let media = isolated ? "data: blob:" : "data: blob: \(cdnOrigins)"
        let csp = "sandbox allow-scripts; default-src 'none'; script-src \(scripts); style-src \(assets); font-src \(media); img-src \(media); "
            + "connect-src 'none'; frame-src 'none'; worker-src 'none'; object-src 'none'; media-src 'none'; form-action 'none'; base-uri 'none'; frame-ancestors 'self'"
        return (head + page, csp)
    }
}

extension Server {
    /// One request to a chat route (its access already checked here).
    func chatHTTP(method: HTTPMethod, uri: String, headers: HTTPHeaders, body: Data, owner: String) async -> Site.Response {
        func text(_ status: HTTPResponseStatus, _ s: String) -> Site.Response { Site.Response(status: status, type: "text/plain; charset=utf-8", body: Data((s + "\n").utf8)) }
        if let why = ChatRoutes.refusal(method: method, headers: headers, owner: owner) {
            log("serve: 403 chat route (\(why))")
            return Site.forbidden()
        }
        let (path, q) = ChatRoutes.query(uri)
        if path == "/chat/file" {
            guard method == .GET || method == .HEAD else { return Site.Response(status: .methodNotAllowed, type: "text/plain; charset=utf-8", body: Data()) }
            return await chatFile(q, headers: headers)
        }
        if path == "/chat/app", let name = q["part"] {
            guard method == .GET, let p = apps?.part(q["bot"], name) else { return text(.notFound, "Not found") }
            var r = Site.Response(status: .ok, type: "application/json", body: p.json)
            r.extra = [("Cache-Control", "no-store"), ("X-Part", p.hash)]
            return r
        }
        if path == "/chat/app" {
            guard method == .GET || method == .HEAD, let doc = apps?.page(q["bot"], q["page"], dark: q["dark"] == "1") else { return text(.notFound, "Not found") }
            var r = Site.Response(status: .ok, type: "text/html; charset=utf-8", body: Data(doc.body.utf8), csp: doc.csp)
            r.extra = [("Cache-Control", "no-store"), ("X-DNS-Prefetch-Control", "off")]
            return r
        }
        guard let key = q["key"] else { return text(.badRequest, "key is missing") }
        let target: ChatTarget
        do { target = try await engine.chatTarget(key) } catch let e as IntentError { return text(e.code == "unavailable" ? .serviceUnavailable : .notFound, e.message) } catch { return text(.notFound, "\(error)") }
        let port = target.port, sid = target.sessionId
        do {
            switch (method, path) {
            case (.POST, "/chat/upload"):
                guard port.supports(ChatCapability.attachments) else { return text(.notImplemented, L("This computer's Orca takes no attachments from paired devices.")) }
                let name = ChatRoutes.fileName(q["name"] ?? "file")
                let stored = try await port.chatUpload(sid, name: name, bytes: body)
                let o: [String: Any] = ["path": stored, "name": name, "bytes": body.count]
                return Site.Response(status: .ok, type: "application/json", body: (try? JSONSerialization.data(withJSONObject: o)) ?? Data())
            case (.GET, "/chat/visual"), (.HEAD, "/chat/visual"):
                guard let file = q["file"], file.range(of: #"\.(html|png|jpe?g|gif|webp|avif|bmp|svg)$"#, options: [.regularExpression, .caseInsensitive]) != nil, !file.contains("/"), !file.contains("..") else { return text(.badRequest, "bad file") }
                var page: String?, whole = true
                do { page = try await port.chatVisual(sid, file: file) } catch let e as RPCError where e.code == "invalid_argument" && !file.hasSuffix(".html") {
                    page = "<p>\(L("This computer's Orca can't show this image here yet."))</p>" // a host from before images could be named
                    whole = false
                }
                guard let html = page else { return text(.notFound, "Not found") }
                var images: [String: String] = [:], budget = ChatRoutes.maxVisualImages
                for src in ChatRoutes.localImageSources(html).prefix(32) {
                    guard budget > 0 else { break }
                    do {
                        guard let img = try await port.chatVisualImage(sid, src: ChatRoutes.attributeValue(src), maxBytes: budget) else { continue }
                        budget -= img.data.count
                        images[src] = "data:\(img.mime);base64,\(img.data.base64EncodedString())"
                    } catch { whole = false }
                }
                let doc = ChatRoutes.visualDocument(html, images: images, dark: q["dark"] == "1")
                var r = Site.Response(status: .ok, type: "text/html; charset=utf-8", body: Data(doc.body.utf8), csp: doc.csp)
                r.extra = [("Cache-Control", "no-store")]
                // The same page has the same tag in either theme and under any nonce.
                return whole ? ChatRoutes.keepable(r, tagging: Data(ChatRoutes.visualDocument(html, images: images, dark: false, nonce: "").body.utf8), headers) : r
            case (.GET, "/chat/image"), (.HEAD, "/chat/image"):
                guard let p = q["path"], !p.isEmpty, p.utf8.count <= 4096 else { return text(.badRequest, "bad path") }
                let worktree = target.worktree
                func read(_ p: String) async throws -> Site.Response? {
                    do {
                        let img = try await ChatRoutes.imageReads.run {
                            ChatImages.isStored(p) ? try await port.chatAttachment(path: p) : try await port.chatHostImage(worktree: worktree, path: p)
                        }
                        return img.flatMap { img in ChatRoutes.image(img.data, mime: img.mime).map { ChatRoutes.keepable($0, tagging: Data(img.mime.utf8) + img.data, headers) } }
                    } catch let e as RPCError where ChatRoutes.unreachable.contains(e.code) { throw e } catch { return nil } // the host's own refusal: not found
                }
                if let r = try await read(p) { return r }
                if let copy = q["copy"], copy.utf8.count <= 4096, ChatImages.isStored(copy), let r = try await read(copy) { return r }
                return text(.notFound, "Not found")
            default:
                return Site.Response(status: .methodNotAllowed, type: "text/plain; charset=utf-8", body: Data())
            }
        } catch let e as RPCError {
            log("serve: chat route failed (\(e.code))")
            return text(.badGateway, e.message)
        } catch {
            return text(.badGateway, "\(error)")
        }
    }
}

/// At most `n` tasks at once; the rest wait their turn in order.
actor Gate {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    init(_ n: Int) { free = n }

    func run<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
        if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
        defer { if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() } }
        return try await work()
    }
}
