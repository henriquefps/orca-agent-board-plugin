import Foundation
import AgentBoardCore
import NIOHTTP1
import OrcaLink

// Files an agent cites in a chat (docs/phone.md, "Files in the chat"). The browser sends the paths it found in one
// message (`chat.files {key, paths}`); the engine resolves each on the chat's host the way Orca mobile does
// (`files.resolveTerminalPath` with the chat as context, over OrcaLink) and answers, per path, whether it exists, its
// kind and size, and an opaque, short-lived token. `GET /chat/file?t=<token>` streams the file through the host's
// reads (a workspace file, or the grant Orca gave this client), with `Range`. The browser never sends a path to read.

/// How the phone shows a file.
public enum FileKind: String, Codable, Sendable { case image, video, audio, pdf, text, other }

/// What the route answers for a file: its type from a fixed list, never what the bytes look like.
public enum ChatFilePolicy {
    static let images = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp",
                         "avif": "image/avif", "bmp": "image/bmp", "ico": "image/x-icon", "svg": "image/svg+xml"]
    static let videos = ["mp4": "video/mp4", "m4v": "video/mp4", "mov": "video/quicktime", "webm": "video/webm", "ogv": "video/ogg"]
    static let audios = ["mp3": "audio/mpeg", "m4a": "audio/mp4", "aac": "audio/aac", "wav": "audio/wav", "ogg": "audio/ogg",
                         "oga": "audio/ogg", "opus": "audio/ogg", "flac": "audio/flac"]
    /// Shown as text. HTML, XML and the like are among them: as a page they could run script in the board's origin.
    static let texts: Set<String> = [
        "txt", "text", "md", "markdown", "mdx", "rst", "log", "out", "csv", "tsv", "json", "jsonl", "ndjson", "yaml", "yml", "toml", "ini",
        "cfg", "conf", "properties", "env", "lock", "diff", "patch", "sql", "graphql", "proto", "srt", "vtt", "tex",
        "swift", "js", "mjs", "cjs", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "java", "kt", "kts", "scala", "c", "h", "cc", "cpp", "hpp",
        "m", "mm", "cs", "fs", "php", "pl", "lua", "r", "dart", "ex", "exs", "erl", "hs", "clj", "zig", "nim", "vue", "svelte", "astro",
        "css", "scss", "sass", "less", "sh", "bash", "zsh", "fish", "ps1", "bat", "cmd", "gradle", "cmake", "mk", "dockerfile", "nix", "qml",
        "html", "htm", "xhtml", "xml", "xsl", "xslt", "plist", "xsd", "rss", "atom", "storyboard", "xib", "csproj", "sln",
    ]
    /// Inline viewing stops here; past it the file downloads. Video and audio stream with `Range` at any size.
    static let inlineCap: [FileKind: Int64] = [.image: 40 << 20, .pdf: 100 << 20, .text: 2 << 20]

    static func ext(_ name: String) -> String {
        let lower = name.lowercased()
        if lower == "dockerfile" || lower == "makefile" { return lower == "makefile" ? "mk" : "dockerfile" }
        guard let dot = lower.lastIndex(of: "."), dot != lower.startIndex else { return "" }
        return String(lower[lower.index(after: dot)...])
    }

    /// The kind from the name; `binary` (the host saw binary bytes) turns a would-be text file into `other`.
    public static func kind(name: String, binary: Bool = false) -> FileKind {
        let e = ext(name)
        if images[e] != nil { return .image }
        if videos[e] != nil { return .video }
        if audios[e] != nil { return .audio }
        if e == "pdf" { return .pdf }
        if texts.contains(e) { return binary ? .other : .text }
        return .other
    }

    /// No script of the file ever runs with the board's origin: a sandbox and nothing loaded from anywhere.
    static let sandbox = "sandbox; default-src 'none'; img-src 'self' data:; media-src 'self'; style-src 'unsafe-inline'; frame-ancestors 'none'"
    /// A PDF opens in the browser's viewer, which a sandbox would block; it runs no script with the page's origin.
    static let pdfPolicy = "default-src 'none'; object-src 'self'; plugin-types application/pdf; frame-ancestors 'none'"

    public struct Headers: Equatable, Sendable {
        public var type: String
        public var csp: String
        /// `attachment; filename*=…` when the file downloads, else nil.
        public var disposition: String?
    }

    /// The headers for one response: the type from the fixed list (text as `text/plain`), a download for unknown types,
    /// for files past the inline cap and when asked (`download`). SVG shows in an `<img>` (which ignores the
    /// disposition) and downloads when opened as a page.
    public static func headers(name: String, kind: FileKind, size: Int64, download: Bool) -> Headers {
        let e = ext(name)
        let attach = "attachment; filename=\"\(asciiName(name))\"; filename*=UTF-8''\(percent(name))"
        let over = inlineCap[kind].map { size > $0 } ?? false
        switch kind {
        case .image:
            return Headers(type: images[e]!, csp: sandbox, disposition: download || over || e == "svg" ? attach : nil)
        case .video: return Headers(type: videos[e]!, csp: sandbox, disposition: download ? attach : nil)
        case .audio: return Headers(type: audios[e]!, csp: sandbox, disposition: download ? attach : nil)
        case .pdf: return download || over ? Headers(type: "application/pdf", csp: sandbox, disposition: attach) : Headers(type: "application/pdf", csp: pdfPolicy, disposition: nil)
        case .text:
            return download || over ? Headers(type: "application/octet-stream", csp: sandbox, disposition: attach)
                : Headers(type: "text/plain; charset=utf-8", csp: sandbox, disposition: nil)
        case .other: return Headers(type: "application/octet-stream", csp: sandbox, disposition: attach)
        }
    }

    static func asciiName(_ s: String) -> String {
        let a = String(s.unicodeScalars.map { $0.isASCII && $0.value >= 0x20 && $0 != "\"" && $0 != "\\" && $0.value != 0x7F ? Character($0) : "_" })
        return a.isEmpty ? "file" : a
    }

    static func percent(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(0x7F)))
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? "file"
    }

    public enum Range: Equatable, Sendable {
        case full
        /// Inclusive bounds.
        case part(Int64, Int64)
        case unsatisfiable
    }

    /// One `Range: bytes=…` header for a file of `size` bytes: `a-b`, `a-` or `-n`. Several ranges, other units or a
    /// malformed header give the whole file (RFC 9110 lets a server ignore them); a start past the end is unsatisfiable.
    public static func range(_ header: String?, size: Int64) -> Range {
        guard let h = header?.trimmingCharacters(in: .whitespaces), h.lowercased().hasPrefix("bytes=") else { return .full }
        let spec = h.dropFirst(6).trimmingCharacters(in: .whitespaces)
        guard !spec.contains(","), let dash = spec.firstIndex(of: "-") else { return .full }
        let a = spec[..<dash].trimmingCharacters(in: .whitespaces), b = spec[spec.index(after: dash)...].trimmingCharacters(in: .whitespaces)
        let digits = { (s: String) in !s.isEmpty && s.allSatisfy(\.isASCII) && s.allSatisfy(\.isNumber) }
        if a.isEmpty {
            guard digits(b), let n = Int64(b) else { return .full }
            guard n > 0, size > 0 else { return .unsatisfiable }
            return .part(max(0, size - n), size - 1)
        }
        guard digits(a), let start = Int64(a) else { return .full }
        if !b.isEmpty && !digits(b) { return .full }
        let end = b.isEmpty ? size - 1 : min(Int64(b) ?? size - 1, size - 1)
        if !b.isEmpty, let e = Int64(b), e < start { return .full }
        guard start < size else { return .unsatisfiable }
        return .part(start, end)
    }

    /// A path the browser may ask about: one line, at most 1024 characters, not a URL.
    public static func acceptable(_ p: String) -> Bool {
        !p.isEmpty && p.count <= 1024 && !p.contains("://") && !p.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }
}

/// The tokens the browser holds for files it was told about, and the answers of the last minute.
@MainActor
public final class ChatFileLinks {
    public struct Entry: Sendable {
        var key: String
        var host: String
        var sessionId: String
        var worktree: String
        var pathText: String
        var source: FileSource
        var name: String
        var kind: FileKind
        var expires: Date
        /// Minted order: the oldest go first when the map is full.
        var seq = 0
    }

    /// What the browser hears about one path.
    struct Out: Encodable, Equatable {
        var path: String
        var exists: Bool
        var kind: FileKind?
        var size: Int64?
        var name: String?
        var token: String?
    }

    var tokens: [String: Entry] = [:]
    var answers: [String: (out: Out, at: Date)] = [:]
    /// Hosts that answered `method_not_found`: their paths stay text.
    var unsupported: Set<ObjectIdentifier> = []
    static let ttl: TimeInterval = 15 * 60
    static let remember: TimeInterval = 60
    static let maxTokens = 2000
    static let maxPaths = 40
    var now: () -> Date = Date.init

    func entry(_ token: String) -> Entry? {
        guard var e = tokens[token] else { return nil }
        guard e.expires > now() else { tokens[token] = nil; return nil }
        e.expires = now().addingTimeInterval(Self.ttl)
        tokens[token] = e
        return e
    }

    func update(_ token: String, source: FileSource) { tokens[token]?.source = source }

    var minted = 0

    func mint(_ e: Entry) -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        let t = bytes.map { String(format: "%02x", $0) }.joined()
        if tokens.count >= Self.maxTokens {
            let cut = tokens.sorted { ($0.value.expires, $0.value.seq) < ($1.value.expires, $1.value.seq) }.prefix(tokens.count - Self.maxTokens + 1)
            for (k, _) in cut { tokens[k] = nil }
        }
        minted += 1
        var e = e
        e.seq = minted
        tokens[t] = e
        return t
    }

    /// Resolves `paths` (one message's) for the chat behind `target`, a few at a time; answers seen in the last
    /// minute are reused.
    func resolve(_ paths: [String], key: String, target: ChatTarget) async -> [Out] {
        var seen = Set<String>()
        let list = paths.filter { ChatFilePolicy.acceptable($0) && seen.insert($0).inserted }.prefix(Self.maxPaths)
        let port = target.port
        if unsupported.contains(ObjectIdentifier(port)) { return list.map { Out(path: $0, exists: false) } }
        let t = now()
        answers = answers.filter { t.timeIntervalSince($0.value.at) < Self.remember }
        var out: [String: Out] = [:], todo: [String] = []
        for p in list {
            if let a = answers["\(key)\n\(p)"], a.out.token.map({ tokens[$0] != nil }) ?? true { out[p] = a.out } else { todo.append(p) }
        }
        let sid = target.sessionId, wt = target.worktree
        var results: [(String, Result<(PathResolution, FileStat?), Error>)] = []
        for batch in stride(from: 0, to: todo.count, by: 6).map({ Array(todo[$0..<min($0 + 6, todo.count)]) }) {
            await withTaskGroup(of: (String, Result<(PathResolution, FileStat?), Error>).self) { g in
                for p in batch {
                    g.addTask {
                        do {
                            let r = try await port.resolveChatPath(worktree: wt, sessionId: sid, pathText: p)
                            // A workspace file's size comes from `files.stat` (a grant carries its own).
                            var st: FileStat?
                            if let s = r.source(fallback: wt), case .workspace = s, r.target?.byteLength == nil { st = try? await port.fileStat(s) }
                            return (p, .success((r, st)))
                        } catch { return (p, .failure(error)) }
                    }
                }
                for await r in g { results.append(r) }
            }
        }
        for (p, r) in results {
            switch r {
            case .failure(let e):
                if let rpc = e as? RPCError, rpc.code == "method_not_found" { unsupported.insert(ObjectIdentifier(port)) }
                else { log("chat: a file path didn't resolve (\(ChatHub.describe(e)))") }
                out[p] = Out(path: p, exists: false)
            case .success(let (res, st)):
                guard let src = res.source(fallback: wt) else { out[p] = Out(path: p, exists: false); break }
                let name = (res.absolutePath ?? p).split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? p
                let kind = ChatFilePolicy.kind(name: name, binary: res.target?.binary ?? false)
                let token = mint(Entry(key: key, host: target.header.machine, sessionId: sid, worktree: wt, pathText: p, source: src,
                                       name: name, kind: kind, expires: now().addingTimeInterval(Self.ttl)))
                let o = Out(path: p, exists: true, kind: kind, size: res.target?.byteLength ?? st?.size, name: name, token: token)
                out[p] = o
                answers["\(key)\n\(p)"] = (o, now())
            }
        }
        return list.compactMap { out[$0] }
    }
}

extension ChatHub {
    /// `chat.files {key, paths}`: each path's answer, in order.
    func files(_ client: Int, _ key: String, _ m: WireValue) async throws -> WireValue {
        let paths = (m["paths"]?.strings ?? [])
        let target: ChatTarget
        if let t = open[client]?[key]?.target { target = t } else { target = try await engine.chatTarget(key) }
        let out = await fileLinks.resolve(paths, key: key, target: target)
        return .object(["files": wire(out)])
    }
}

extension Server {
    /// `GET /chat/file?t=<token>[&dl=1]`: the file behind a token, streamed in chunks from its host, a `Range` honoured.
    func chatFile(_ q: [String: String], headers: HTTPHeaders) async -> Site.Response {
        func text(_ status: HTTPResponseStatus, _ s: String) -> Site.Response { Site.Response(status: status, type: "text/plain; charset=utf-8", body: Data((s + "\n").utf8)) }
        let links = chats.fileLinks
        guard let token = q["t"], var e = links.entry(token) else { return text(.notFound, L("This link has expired: open the chat again.")) }
        let port: ChatPort
        do {
            let target = try await engine.chatTarget(e.key)
            guard target.header.machine == e.host else { return text(.notFound, "Not found") }
            port = target.port
        } catch let x as IntentError { return text(.notFound, x.message) } catch { return text(.notFound, "\(error)") }
        // The size now; a grant that expired or a file that changed is resolved again once, as Orca mobile does.
        var st: FileStat
        do {
            do { st = try await port.fileStat(e.source) } catch where FileParams.grantLost(error) {
                let r = try await port.resolveChatPath(worktree: e.worktree, sessionId: e.sessionId, pathText: e.pathText)
                guard let src = r.source(fallback: e.worktree) else { return text(.notFound, L("The file is no longer there.")) }
                e.source = src
                links.update(token, source: src)
                st = try await port.fileStat(src)
            }
        } catch let x as RPCError {
            log("serve: chat file stat failed (\(x.code))")
            return text(.badGateway, x.message)
        } catch { return text(.badGateway, "\(error)") }
        if st.isDirectory { return text(.notFound, "Not found") }
        let size = st.size, source = e.source
        var kind = e.kind
        // A text file whose first bytes hold a NUL is not text: it downloads.
        if kind == .text, size > 0, let first = try? await port.fileChunk(source, offset: 0, length: 8192), first.data.contains(0) { kind = .other }
        let h = ChatFilePolicy.headers(name: e.name, kind: kind, size: size, download: q["dl"] == "1")
        var extra: [(String, String)] = [("Accept-Ranges", "bytes"), ("Cache-Control", "no-store"), ("Cross-Origin-Resource-Policy", "same-origin")]
        if let d = h.disposition { extra.append(("Content-Disposition", d)) }
        var start: Int64 = 0, end = size - 1, status = HTTPResponseStatus.ok
        switch ChatFilePolicy.range(headers.first(name: "Range"), size: size) {
        case .full: break
        case .part(let a, let b): start = a; end = b; status = .partialContent; extra.append(("Content-Range", "bytes \(a)-\(b)/\(size)"))
        case .unsatisfiable:
            var r = Site.Response(status: .rangeNotSatisfiable, type: "text/plain; charset=utf-8", body: Data(), csp: ChatFilePolicy.sandbox)
            r.extra = extra + [("Content-Range", "bytes */\(size)")]
            return r
        }
        var r = Site.Response(status: status, type: h.type, body: Data(), csp: h.csp)
        r.extra = extra
        r.length = max(0, end - start + 1)
        r.stream = ChatFileStream.make(port: port, source: source, from: start, through: end)
        return r
    }
}

enum ChatFileStream {
    /// The bytes `from`…`through` (inclusive), 512 KiB per read, read only as the response is written.
    static func make(port: ChatPort, source: FileSource, from: Int64, through: Int64) -> @Sendable () -> AsyncThrowingStream<Data, Error> {
        { () -> AsyncThrowingStream<Data, Error> in
            let offset = Box(from)
            return AsyncThrowingStream(unfolding: {
                let at = offset.value
                guard at <= through else { return nil }
                let want = Int(min(Int64(FileMethod.maxChunk), through - at + 1))
                let c = try await port.fileChunk(source, offset: at, length: want)
                guard !c.data.isEmpty else { throw RPCError(code: "file_changed", message: "The file ended early.") }
                let d = c.data.prefix(want)
                offset.value = at + Int64(d.count)
                return Data(d)
            })
        }
    }

    final class Box: @unchecked Sendable { var value: Int64; init(_ v: Int64) { value = v } }
}
