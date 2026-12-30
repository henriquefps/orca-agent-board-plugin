import AgentBoardCore
import Crypto
import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix
import NIOWebSocket
import OrcaLink

// `agent-board-engine --serve <port>`: the board for a phone. The engine serves the PWA (`web/`) and a
// WebSocket at `/ws` that carries the stdio protocol's messages and a subset of its intents, on 127.0.0.1 only;
// `tailscale serve` puts it on the tailnet and adds `Tailscale-User-Login`, which must be the owner's login.
// Each browser has its own view (view, pills, search, machine, profile, open groups); of the settings file only the
// profiles are written (a project or bot filed from a phone), the rest is the computer's own app's. See docs/phone.md.

// MARK: Each browser's view

/// What one browser looks at. The browser keeps it (localStorage) and sends it back when it connects.
public struct ClientView: Codable, Equatable, Sendable {
    public var view: ViewName = .list
    public var search = ""
    public var host = ""
    public var filters = Filters()
    public var profile = ""
    public var closedGroups: [String] = []
    public var expandedBots: [String] = []
    public var expandedRuns: [String] = []
    public var showOlderRuns = false
    public init() {}

    enum CodingKeys: String, CodingKey { case view, search, host, filters, profile, closedGroups, expandedBots, expandedRuns, showOlderRuns }
    /// Missing or unreadable keys take their defaults; lists are capped (it comes from a browser).
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func list(_ k: CodingKeys) -> [String] { Array(((try? c.decodeIfPresent([String].self, forKey: k)) ?? nil ?? []).prefix(2000)) }
        view = (try? c.decodeIfPresent(ViewName.self, forKey: .view)) ?? nil ?? .list
        search = String(((try? c.decodeIfPresent(String.self, forKey: .search)) ?? nil ?? "").prefix(500))
        host = (try? c.decodeIfPresent(String.self, forKey: .host)) ?? nil ?? ""
        filters = (try? c.decodeIfPresent(Filters.self, forKey: .filters)) ?? nil ?? Filters()
        profile = (try? c.decodeIfPresent(String.self, forKey: .profile)) ?? nil ?? ""
        closedGroups = list(.closedGroups)
        expandedBots = list(.expandedBots)
        expandedRuns = list(.expandedRuns)
        showOlderRuns = (try? c.decodeIfPresent(Bool.self, forKey: .showOlderRuns)) ?? nil ?? false
    }
}

extension Engine {
    /// The view the engine computes now.
    public func currentView() -> ClientView {
        var v = ClientView()
        v.view = inputs.view; v.search = inputs.search; v.host = prefs.host; v.filters = prefs.filters
        v.profile = prefs.activeProfile; v.closedGroups = prefs.closedGroups.sorted(); v.expandedBots = prefs.expandedBots.sorted()
        v.expandedRuns = inputs.expandedRuns.sorted(); v.showOlderRuns = inputs.showOlderRuns
        return v
    }

    /// Computes from now on with `v` (nothing is saved).
    public func applyView(_ v: ClientView) {
        inputs.view = v.view; inputs.search = v.search; inputs.expandedRuns = Set(v.expandedRuns); inputs.showOlderRuns = v.showOlderRuns
        prefs.host = v.host
        prefs.filters = v.filters
        prefs.activeProfile = prefs.hasProfile(v.profile) ? v.profile : ""
        prefs.closedGroups = Set(v.closedGroups)
        prefs.expandedBots = Set(v.expandedBots)
        inputs.prefs = prefs
    }

    /// The settings changed (this computer's app saved): its settings, with the view as it is.
    public func reloadShared(_ fresh: BoardPrefs) {
        let v = currentView()
        prefs = fresh
        applyView(v)
        changed()
        syncSuggestions()
    }
}

// MARK: Access

public enum ServeAccess {
    public static let loginHeader = "Tailscale-User-Login"

    /// Why a request is refused, or nil to serve it. Only the owner's own Tailscale login passes; a WebSocket must
    /// also come from this site's own page (a page elsewhere in the owner's browser would carry the same login).
    public static func refusal(_ headers: HTTPHeaders, owner: String, websocket: Bool) -> String? {
        if owner.isEmpty { return "no owner configured" }
        let logins = headers[canonicalForm: loginHeader]
        guard logins.count == 1, String(logins[0]) == owner else { return logins.isEmpty ? "no Tailscale login" : "another login" }
        if websocket {
            guard let origin = headers.first(name: "Origin"), let host = headers.first(name: "Host"), origin == "https://\(host)" else {
                return "foreign origin"
            }
        }
        return nil
    }
}

// MARK: Files

/// The PWA's files, bot pictures and the strings, for GET and HEAD.
public struct Site: Sendable {
    public var owner: String
    public var webDir: String
    public var avatarDir: String
    /// `{"locale": …, "strings": {English: translation}}` for the engine's language.
    public var strings: Data
    /// The `/push/…` routes (`PushCenter.handle`): any method, a JSON body, the owner's own page only.
    public var api: (@Sendable (_ method: String, _ path: String, _ body: Data) async -> Response?)?

    /// The Android app's `POST /android/…` routes (`AndroidCenter.handle`): signed by the phone, the same access as above.
    public var android: (@Sendable (_ path: String, _ headers: HTTPHeaders, _ body: Data) async -> Response)?
    /// The Android app itself (`android/scripts/build.sh` makes both files): `/android/app.json` says its version.
    public var androidDir = ""

    /// What each of the app's files says of the whole set, so a page knows whether it runs today's (web/update.js).
    let mark = WebMark()
    /// The hash of the app's files as they are now.
    public func webHash() -> String { mark.hash(webDir, strings) }

    public init(owner: String, webDir: String, avatarDir: String, strings: Data) {
        self.owner = owner; self.webDir = webDir; self.avatarDir = avatarDir; self.strings = strings
    }

    public struct Response: Sendable {
        public var status: HTTPResponseStatus; public var type: String; public var body: Data
        /// Replaces the page's Content-Security-Policy (a chat visual's own).
        public var csp: String? = nil
        /// More headers, replacing the defaults of the same name (a file's `Cache-Control`, `Content-Range`…).
        public var extra: [(String, String)] = []
        /// A body written as it is read (a chat's file): `length` bytes in all, `body` unused.
        public var stream: (@Sendable () -> AsyncThrowingStream<Data, Error>)? = nil
        public var length: Int64 = 0
        public init(status: HTTPResponseStatus, type: String, body: Data, csp: String? = nil) { self.status = status; self.type = type; self.body = body; self.csp = csp }
    }

    static func forbidden() -> Response { Response(status: .forbidden, type: "text/plain; charset=utf-8", body: Data("Forbidden\n".utf8)) }

    static let types = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8", "css": "text/css; charset=utf-8",
                        "json": "application/json", "webmanifest": "application/manifest+json", "svg": "image/svg+xml",
                        "png": "image/png", "webp": "image/webp", "ico": "image/x-icon", "ttf": "font/ttf", "woff2": "font/woff2", "txt": "text/plain; charset=utf-8"]

    public func respond(method: HTTPMethod, uri: String, headers: HTTPHeaders) -> Response {
        if let why = ServeAccess.refusal(headers, owner: owner, websocket: false) {
            log("serve: 403 \(uri.prefix(80)) (\(why))")
            return Response(status: .forbidden, type: "text/plain; charset=utf-8", body: Data("Forbidden\n".utf8))
        }
        guard method == .GET || method == .HEAD else { return Response(status: .methodNotAllowed, type: "text/plain; charset=utf-8", body: Data()) }
        let path = String(uri.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        // The WebSocket comes here only when its upgrade was refused (another origin).
        if path == "/ws" { return Response(status: .forbidden, type: "text/plain; charset=utf-8", body: Data("Forbidden\n".utf8)) }
        if path == "/strings.json" { return Response(status: .ok, type: "application/json", body: strings) }
        if path.hasPrefix("/avatars/") {
            let name = String(path.dropFirst("/avatars/".count))
            guard name.range(of: #"^[0-9a-f]{16}\.png$"#, options: .regularExpression) != nil,
                  let d = FileManager.default.contents(atPath: "\(avatarDir)/\(name)") else { return notFound }
            return Response(status: .ok, type: "image/png", body: d)
        }
        if let type = Self.androidFiles[path] {
            guard !androidDir.isEmpty, let d = FileManager.default.contents(atPath: androidDir + path.dropFirst("/android".count)) else { return notFound }
            return Response(status: .ok, type: type, body: d)
        }
        guard let file = Self.file(path, in: webDir), let d = FileManager.default.contents(atPath: file) else { return notFound }
        let ext = (file as NSString).pathExtension.lowercased()
        return Response(status: .ok, type: Self.types[ext] ?? "application/octet-stream", body: WebMark.marks(file, in: webDir) ? WebMark.marked(d, ext, webHash()) : d)
    }

    static let androidFiles = ["/android/app.json": "application/json", "/android/orca-agents.apk": "application/vnd.android.package-archive"]

    var notFound: Response { Response(status: .notFound, type: "text/plain; charset=utf-8", body: Data("Not found\n".utf8)) }

    /// The file a URL path names inside `dir`: plain names only (letters, digits, `-`, `_`, `.`, one folder deep),
    /// never `..` or anything encoded.
    public static func file(_ path: String, in dir: String) -> String? {
        let rel = path == "/" ? "index.html" : String(path.dropFirst())
        guard path.hasPrefix("/"), rel.range(of: #"^([A-Za-z0-9_-]+/)?[A-Za-z0-9_-][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil,
              !rel.contains("..") else { return nil }
        let full = "\(dir)/\(rel)"
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue else { return nil }
        return full
    }

    /// The PWA's folder: `$AGENT_BOARD_WEB`, `<prefix>/share/agent-board/web` beside the executable, or the repo's
    /// `web/` above it (a development build).
    public static func webDirectory(env: [String: String] = ProcessInfo.processInfo.environment,
                                    executable: String = CommandLine.arguments.first ?? "") -> String? {
        let fm = FileManager.default
        func has(_ d: String) -> Bool { fm.fileExists(atPath: "\(d)/index.html") }
        if let d = env["AGENT_BOARD_WEB"], has(d) { return d }
        let exe = URL(fileURLWithPath: executable).resolvingSymlinksInPath().deletingLastPathComponent()
        for prefix in [exe.deletingLastPathComponent(), exe.deletingLastPathComponent().deletingLastPathComponent()] {
            let share = prefix.appendingPathComponent("share/agent-board/web").path
            if has(share) { return share }
        }
        var dir = exe
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("web").path
            // Beside `engine/`: an installed engine must not pick up someone's own `web` folder higher up.
            if has(candidate), fm.fileExists(atPath: dir.appendingPathComponent("engine/Package.swift").path) { return candidate }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }
}

/// One hash of the app's scripts, style, page and strings, read again only when one of them changed, and put in each as it is served.
final class WebMark: @unchecked Sendable {
    private let lock = NSLock()
    private var last = (stamp: "", hash: "")

    /// The files of the page itself; the service workers' have a life of their own.
    static func marks(_ file: String, in dir: String) -> Bool {
        let name = (file as NSString).lastPathComponent
        return (file as NSString).deletingLastPathComponent == dir && ["js", "css", "html"].contains((name as NSString).pathExtension) && !name.hasSuffix("sw.js") && !name.contains(".test.")
    }

    static func marked(_ d: Data, _ ext: String, _ hash: String) -> Data {
        switch ext {
        case "js": d + Data("\n;(globalThis.webFiles ??= new Set()).add('\(hash)')\n".utf8)
        case "css": d + Data("\n:root{--web:\"\(hash)\"}\n".utf8)
        default: Data(String(decoding: d, as: UTF8.self).replacingOccurrences(of: "<html ", with: "<html data-web=\"\(hash)\" ").utf8)
        }
    }

    func hash(_ dir: String, _ strings: Data) -> String {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted().map { "\(dir)/\($0)" }.filter { Self.marks($0, in: dir) }
        let stamp = files.map { f in
            let a = try? fm.attributesOfItem(atPath: f)
            return "\(f) \(a?[.size] ?? 0) \((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        }.joined(separator: "\n")
        lock.lock()
        defer { lock.unlock() }
        if last.stamp == stamp { return last.hash }
        var h = SHA256()
        for f in files { h.update(data: Data((f as NSString).lastPathComponent.utf8)); h.update(data: fm.contents(atPath: f) ?? Data()) }
        h.update(data: strings)
        last = (stamp, h.finalize().prefix(8).map { String(format: "%02x", $0) }.joined())
        return last.hash
    }
}

// MARK: The browsers

/// The connected browsers: each gets `hello` and its own `state` lines, sends intents, and gets the `reply` to its own.
@MainActor
public final class Server {
    final class Client {
        let channel: Channel
        var view = ClientView()
        var ready = false
        var last: [String: Data] = [:]
        var seq = 0
        var sentView: ClientView?
        /// The Inbox rows last sent (each row's encoding) and its settings (`allBranches`, `ai`), nil before the first.
        var inbox: [String: Data]?
        var inboxSettings: WireValue?
        /// The ledger's tasks last sent (each one's encoding) and its settings, nil before the first.
        var tasks: [String: Data]?
        var tasksSettings: [String: WireValue]?
        /// The silence last sent (Silence.swift), nil before the first.
        var silence: WireValue?
        /// The bot whose app is open (BotApps.swift), and its line last sent.
        var app: String?
        var appSent: [String: WireValue]?
        init(channel: Channel) { self.channel = channel }
    }

    /// What a browser may ask: the board, replies, renaming a chat, closing merged worktrees, the accounts' usage, adding or removing one
    /// project or bot in a profile. Never pairing, settings, the profiles themselves or opening on this computer.
    public static let allowed: Set<String> = [
        "board.setView", "board.togglePill", "board.setRecentDays", "board.search", "board.setHost", "board.setGroup",
        "board.toggleGroup", "board.toggleAll", "board.toggleBot", "runs.toggleTasks", "runs.showOlder", "board.refresh",
        "profiles.set", "profiles.toggleMember", "agent.markRead", "agent.rename", "reply.open", "reply.setText", "reply.acceptGhost", "reply.cancel", "reply.send",
        "close.open", "close.confirm", "close.dismiss", "usage.accounts",
    ]

    let engine: Engine
    /// The phone's Inbox (`inbox` lines, `inbox.*` intents); nil sends none.
    public var inbox: Inbox?
    /// The tasks' ledger (`tasks` lines, `tasks.*` intents: TasksServe.swift); nil sends none.
    public var tasks: Tasks? { didSet { engine.ledger = tasks } }
    /// The tasks' source instead of the ledger, when one is configured (TaskService.swift).
    public var taskService: TaskService?
    /// The phones' notifications (`silence` lines, `silence.*` intents: Silence.swift); nil sends none.
    public var push: PushCenter?
    /// The bots' apps (`app` lines, `app.*` intents: BotApps.swift); nil sends none.
    public var apps: BotApps? { didSet { engine.botApps = apps; apps?.watched = { [weak self] in Set((self?.clients.values).map { $0.compactMap(\.app) } ?? []) } } }
    /// `Site.webHash`, said in `hello`.
    public var webHash: (@Sendable () -> String)?
    var clients: [Int: Client] = [:]
    /// The browsers' open chats (`chat.*`).
    public private(set) lazy var chats = ChatHub(engine: engine) { [weak self] id, line in
        guard let self, let c = self.clients[id], c.ready else { return }
        self.send(c, line)
    }
    var nextId = 1
    /// A new browser's view: the settings' view, pills and machine, never another browser's.
    let firstView: ClientView

    public init(engine: Engine) { self.engine = engine; firstView = engine.currentView() }

    public var count: Int { clients.count }

    func open(_ channel: Channel) -> Int {
        let id = nextId
        nextId += 1
        clients[id] = Client(channel: channel)
        log("serve: browser \(id) connected (\(clients.count) open)")
        return id
    }

    func closed(_ id: Int) {
        guard clients.removeValue(forKey: id) != nil else { return }
        chats.closeAll(id)
        apps?.release(client: id)
        log("serve: browser \(id) left (\(clients.count) open)")
    }

    /// One line from browser `id`.
    public func receive(_ id: Int, _ line: String) {
        guard let c = clients[id] else { return }
        guard let msg = WireValue.parse(Data(line.utf8)), let type = msg["type"]?.string else { return }
        if type == "client.hello" {
            // Its saved view, or the board's settings for a new browser.
            if let v = msg["view"], v != .null, let saved = try? JSONDecoder().decode(ClientView.self, from: v.encoded()) {
                c.view = saved
            } else {
                c.view = firstView
            }
            c.ready = true
            c.last = [:]
            c.sentView = nil
            c.inbox = nil
            c.tasks = nil
            c.silence = nil
            c.app = nil
            send(c, Wire.line(["type": WireValue.string("hello"), "protocol": .int(Int64(PROTOCOL_VERSION)), "engine": .string(ENGINE_VERSION),
                               "locale": .string(StringsFile.language()), "web": webHash.map { .string($0()) } ?? .null]))
            engine.prepareInputs()
            push(c, full: true)
            return
        }
        let rid = msg["id"].flatMap { $0.string ?? $0.int.map(String.init) }
        if c.ready, type.hasPrefix("chat.") { chats.handle(id, msg); return }
        if c.ready, type.hasPrefix("tasks."), tasks != nil || taskService != nil { tasksIntent(id, rid, type, msg); return }
        if c.ready, type.hasPrefix("app."), let apps {
            if let ask = appRequest(apps, type, msg) {
                Task { @MainActor in
                    do { chats.reply(id, rid, .success(try await ask())) } catch { chats.reply(id, rid, .failure(error as? IntentError ?? IntentError("failed", "\(error)"))) }
                }
                return
            }
            do { try appIntent(apps, id, c, type, msg); chats.reply(id, rid, .success(.object([:]))) } catch {
                chats.reply(id, rid, .failure(error as? IntentError ?? IntentError("failed", "\(error)")))
            }
            return
        }
        if c.ready, type.hasPrefix("silence."), let push {
            var reply: [String: WireValue] = ["type": .string("reply"), "id": .string(rid ?? ""), "ok": .bool(true)]
            if let wrong = silenceIntent(push, type, msg) {
                reply["ok"] = .bool(false)
                reply["error"] = .object(["code": .string("bad_request"), "message": .string(wrong)])
            }
            if rid != nil { send(c, Wire.line(reply)) }
            return
        }
        if c.ready, type.hasPrefix("inbox."), let inbox {
            var reply: [String: WireValue] = ["type": .string("reply"), "id": .string(rid ?? "")]
            if let r = inboxIntent(inbox, type, msg) { reply["ok"] = .bool(true); reply["result"] = r } else {
                reply["ok"] = .bool(false)
                reply["error"] = .object(["code": .string("not_found"), "message": .string(L("This row is no longer in the inbox."))])
            }
            if rid != nil { send(c, Wire.line(reply)) }
            engine.changed()
            return
        }
        guard c.ready, Self.allowed.contains(type), var o = msg.object else {
            if let rid { send(c, Wire.line(["type": WireValue.string("reply"), "id": .string(rid), "ok": .bool(false),
                                            "error": .object(["code": .string("unknown_intent"), "message": .string("Not available here.")])])) }
            return
        }
        if let rid { o["id"] = .string("\(id):\(rid)") }
        engine.applyView(c.view)
        engine.handle(String(decoding: WireValue.object(o).encoded(), as: UTF8.self))
        c.view = engine.currentView()
    }

    /// The engine's own lines (`reply`, `toast`, `notify`): a reply goes to the browser that asked, the rest to all.
    public func route(_ line: String) {
        if let msg = WireValue.parse(Data(line.utf8)), msg["type"]?.string == "reply",
           var o = msg.object, let rid = msg["id"]?.string, let colon = rid.firstIndex(of: ":"), let id = Int(rid[..<colon]) {
            o["id"] = .string(String(rid[rid.index(after: colon)...]))
            if let c = clients[id], c.ready { send(c, String(decoding: WireValue.object(o).encoded(), as: UTF8.self)) }
            return
        }
        for c in clients.values where c.ready { send(c, line) }
    }

    /// The engine changed: each browser gets the sections that changed in its own view.
    public func fanout(full: Bool) {
        let base = engine.currentView()
        for c in clients.values where c.ready { push(c, full: full) }
        engine.applyView(base)
    }

    /// `inbox.setOn {on}` (the whole Inbox), `inbox.archive {row}`, `inbox.unarchive {row}`, `inbox.setAllBranches {on}`, `inbox.setAI {on}`, `inbox.costs {period}` (the AI costs page's totals, computed
    /// here: `7d`, `month` or `lastMonth`), `inbox.setLimit {usd}` (null: none) and `inbox.setModel {part, model}` (`brief`
    /// or `plan`; `claude-haiku-5-5` or `claude-sonnet-5-5`); nil when the row is gone.
    func inboxIntent(_ inbox: Inbox, _ type: String, _ m: WireValue) -> WireValue? {
        let key = m["row"]?.string ?? ""
        switch type {
        case "inbox.archive", "inbox.unarchive":
            return inbox.archive(key, on: type == "inbox.archive", now: Engine.clock) ? .object([:]) : nil
        case "inbox.setOn":
            let on = m["on"]?.bool ?? true
            inbox.setOn(on)
            if on { Task { await engine.refresh() } } // what happened while it was off
            return .object([:])
        case "inbox.setAllBranches":
            inbox.setAllBranches(m["on"]?.bool ?? false)
            return .object([:])
        case "inbox.setAI":
            inbox.setAI(m["on"]?.bool ?? false)
            return .object([:])
        case "inbox.costs":
            var r = wire(inbox.costs.summary(period: m["period"]?.string ?? "month", now: inbox.clock()))
            if case .object(var o) = r { o["limit"] = inbox.monthlyLimit.map(WireValue.double) ?? .null; r = .object(o) }
            return r
        case "inbox.setLimit":
            inbox.setLimit(m["usd"]?.double)
            return .object([:])
        case "inbox.setModel":
            inbox.setModel(part: m["part"]?.string ?? "", model: m["model"]?.string ?? "")
            return .object([:])
        default: return nil
        }
    }

    /// The browser's Inbox (none of its rows while it is off): every row (its profile's) when `full` or first, else the rows that changed and those gone.
    func pushInbox(_ c: Client, full: Bool) {
        guard let inbox else { return }
        let holds = profileFilter(engine.prefs.profiles, active: engine.prefs.activeProfile)
        var now: [String: Data] = [:]
        var vms: [String: InboxRowVM] = [:]
        for r in inbox.rows.values where inbox.on && (holds?(r.member) ?? true) && !inbox.outOfScope.contains(r.key) {
            guard let vm = engine.inboxRowVM(r), let d = try? Wire.encoder.encode(vm) else { continue }
            now[r.key] = d; vms[r.key] = vm
        }
        let first = full || c.inbox == nil
        let changed = now.keys.filter { first || c.inbox?[$0] != now[$0] }.sorted()
        let removed = first ? [] : (c.inbox ?? [:]).keys.filter { now[$0] == nil }.sorted()
        // The AI analysis: the switch, the keys missing (none: it can't run), today's analyses, failed calls and spend
        // (and calls of unknown cost), and the monthly limit (whether it turned the switch off).
        let today = inbox.todayCounts, spent = inbox.costs.total(from: InboxCosts.dayStart(inbox.clock(), back: 0), feature: "inbox")
        let ai = WireValue.object(["on": .bool(inbox.aiSetting), "missing": .array(inbox.missingKeys.map(WireValue.string)),
                                   "analysed": .int(Int64(today.analysed)), "failed": .int(Int64(today.failed)),
                                   "usd": .double(spent.usd), "unknown": .int(Int64(spent.unknown)),
                                   "limit": inbox.monthlyLimit.map(WireValue.double) ?? .null, "offByLimit": .bool(inbox.offByLimit),
                                   "models": .object(["brief": .string(inbox.models.brief), "plan": .string(inbox.models.plan)])])
        // The plan (the order of the rows that wait), on the rows this browser gets.
        let plan: WireValue = (inbox.on ? inbox.plan : nil).map { p in
            .object(["at": .int(p.at), "model": .string(p.model), "order": .array(p.order.filter { now[$0.row] != nil }.map {
                .object(["row": .string($0.row), "group": .string($0.group.rawValue), "reason": .string($0.reason)])
            })])
        } ?? .null
        let settings = WireValue.object(["on": .bool(inbox.on), "allBranches": .bool(inbox.allBranches), "ai": ai, "plan": plan])
        guard first || !changed.isEmpty || !removed.isEmpty || c.inboxSettings != settings else { return }
        c.inbox = now
        c.inboxSettings = settings
        send(c, Wire.line(["type": WireValue.string("inbox"), "full": .bool(first), "on": .bool(inbox.on), "allBranches": .bool(inbox.allBranches), "ai": ai, "plan": plan,
                           "rows": .array(changed.compactMap { vms[$0].map(wire) }), "removed": .array(removed.map(WireValue.string))]))
    }

    func push(_ c: Client, full: Bool) {
        engine.applyView(c.view)
        if let line = engine.stateLine(full: full, last: &c.last, seq: &c.seq) { send(c, line) }
        pushInbox(c, full: full)
        pushTasks(c, full: full)
        pushSilence(c)
        pushApp(c)
        if c.sentView != c.view {
            c.sentView = c.view
            if let d = try? Wire.encoder.encode(c.view), let v = WireValue.parse(d) {
                send(c, Wire.line(["type": WireValue.string("client.view"), "view": v]))
            }
        }
    }

    func send(_ c: Client, _ line: String) {
        let ch = c.channel
        let buf = ch.allocator.buffer(string: line)
        ch.writeAndFlush(WebSocketFrame(fin: true, opcode: .text, data: buf), promise: nil)
    }

    // MARK: Listening

    /// Serves on `host:port` until the process ends.
    public func listen(host: String, port: Int, site: Site) async throws -> Channel {
        let group = MultiThreadedEventLoopGroup.singleton
        let server = self
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 64)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                let upgrader = NIOWebSocketServerUpgrader(
                    maxFrameSize: 1 << 20,
                    shouldUpgrade: { ch, head in
                        guard head.uri == "/ws" else { return ch.eventLoop.makeSucceededFuture(nil) }
                        if let why = ServeAccess.refusal(head.headers, owner: site.owner, websocket: true) {
                            log("serve: 403 websocket (\(why))")
                            return ch.eventLoop.makeSucceededFuture(nil)
                        }
                        return ch.eventLoop.makeSucceededFuture(HTTPHeaders())
                    },
                    upgradePipelineHandler: { ch, _ in ch.pipeline.addHandler(SocketHandler(server: server)) })
                let page = PageHandler(site: site, server: server)
                // After an upgrade the page handler would get WebSocket bytes: it leaves the pipeline.
                return channel.pipeline.configureHTTPServerPipeline(
                    withServerUpgrade: (upgraders: [upgrader], completionHandler: { ctx in ctx.pipeline.removeHandler(page, promise: nil) })
                ).flatMap { channel.pipeline.addHandler(page) }
            }
            .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
        return try await bootstrap.bind(host: host, port: port).get()
    }
}

/// Plain HTTP: the files, the chat's routes, or 403.
final class PageHandler: ChannelInboundHandler, RemovableChannelHandler {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart
    let site: Site
    let server: Server
    var head: HTTPRequestHead?
    var body = ByteBuffer()
    var tooLarge = false
    init(site: Site, server: Server) { self.site = site; self.server = server }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        switch unwrapInboundIn(data) {
        case .head(let h): head = h; body.clear(); tooLarge = false
        case .body(var b):
            // A chat upload may be large; every other body is small.
            let limit = head.map { ChatRoutes.handles($0.uri) } == true ? ChatRoutes.maxUpload : 64 * 1024
            if body.readableBytes + b.readableBytes > limit { tooLarge = true } else if !tooLarge { body.writeBuffer(&b) }
        case .end:
            guard let h = head else { return }
            head = nil
            let path = String(h.uri.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
            if path.hasPrefix("/push/"), let api = site.api {
                // A page elsewhere in the owner's browser carries the same login: only this site's own page.
                if let why = ServeAccess.refusal(h.headers, owner: site.owner, websocket: h.method != .GET) {
                    log("serve: 403 \(path.prefix(40)) (\(why))")
                    return write(context, h, Site.forbidden())
                }
                let data = Data(body.readableBytesView)
                let method = h.method.rawValue
                let loop = context.eventLoop
                Task {
                    let r = await api(method, path, data) ?? site.notFound
                    loop.execute { self.write(context, h, r) }
                }
                return
            }
            if path.hasPrefix("/android/"), h.method == .POST, let android = site.android {
                if let why = ServeAccess.refusal(h.headers, owner: site.owner, websocket: true) {
                    log("serve: 403 \(path.prefix(40)) (\(why))")
                    return write(context, h, Site.forbidden())
                }
                guard !tooLarge else { return write(context, h, Site.Response(status: .payloadTooLarge, type: "text/plain; charset=utf-8", body: Data("Too large\n".utf8))) }
                let data = Data(body.readableBytesView)
                let headers = h.headers
                let loop = context.eventLoop
                Task {
                    let r = await android(path, headers, data)
                    loop.execute { self.write(context, h, r) }
                }
                return
            }
            if ChatRoutes.handles(h.uri) {
                let bytes = Data(body.readableBytesView)
                body.clear()
                let too = tooLarge
                let site = self.site, server = self.server
                let loop = context.eventLoop
                Task { @MainActor in
                    let r = too ? Site.Response(status: .payloadTooLarge, type: "text/plain; charset=utf-8", body: Data("Too large\n".utf8))
                        : await server.chatHTTP(method: h.method, uri: h.uri, headers: h.headers, body: bytes, owner: site.owner)
                    loop.execute { self.write(context, h, r) }
                }
                return
            }
            write(context, h, site.respond(method: h.method, uri: h.uri, headers: h.headers))
        }
    }

    func write(_ context: ChannelHandlerContext, _ h: HTTPRequestHead, _ r: Site.Response) {
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: r.type)
        headers.add(name: "Content-Length", value: "\(r.stream == nil ? Int64(r.body.count) : r.length)")
        headers.add(name: "Cache-Control", value: "no-cache")
        headers.add(name: "X-Content-Type-Options", value: "nosniff")
        headers.add(name: "Referrer-Policy", value: "no-referrer")
        headers.add(name: "Content-Security-Policy", value: r.csp ?? "default-src 'self'; img-src 'self' data: blob:; style-src 'self'; script-src 'self'; connect-src 'self'; frame-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
        for (k, v) in r.extra { headers.replaceOrAdd(name: k, value: v) }
        if !h.isKeepAlive { headers.add(name: "Connection", value: "close") }
        context.write(wrapOutboundOut(.head(HTTPResponseHead(version: h.version, status: r.status, headers: headers))), promise: nil)
        if let stream = r.stream, h.method != .HEAD, r.length > 0 { return writeStream(context, h, stream) }
        if h.method != .HEAD && !r.body.isEmpty {
            context.write(wrapOutboundOut(.body(.byteBuffer(context.channel.allocator.buffer(bytes: r.body)))), promise: nil)
        }
        let keep = h.isKeepAlive
        context.writeAndFlush(wrapOutboundOut(.end(nil))).whenComplete { _ in if !keep { context.close(promise: nil) } }
    }
}

extension PageHandler {
    /// The body as the stream gives it, each part written before the next is read; an error or a browser that left
    /// (a video seeking elsewhere) closes the connection, which ends the reads.
    func writeStream(_ context: ChannelHandlerContext, _ h: HTTPRequestHead, _ stream: @escaping @Sendable () -> AsyncThrowingStream<Data, Error>) {
        let loop = context.eventLoop
        let keep = h.isKeepAlive
        Task {
            do {
                for try await part in stream() {
                    try await loop.flatSubmit { context.writeAndFlush(self.wrapOutboundOut(.body(.byteBuffer(context.channel.allocator.buffer(bytes: part))))) }.get()
                }
                loop.execute { context.writeAndFlush(self.wrapOutboundOut(.end(nil))).whenComplete { _ in if !keep { context.close(promise: nil) } } }
            } catch {
                if let e = error as? RPCError { log("serve: chat file stopped (\(e.code))") }
                loop.execute { context.close(promise: nil) }
            }
        }
    }
}

/// One browser's WebSocket: text lines in order to the `Server`, pings answered.
final class SocketHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = WebSocketFrame
    typealias OutboundOut = WebSocketFrame
    let server: Server
    var lines: AsyncStream<String>.Continuation?
    var pending = ByteBuffer()
    init(server: Server) { self.server = server }

    func handlerAdded(context: ChannelHandlerContext) {
        let channel = context.channel
        let (stream, cont) = AsyncStream.makeStream(of: String.self)
        lines = cont
        let server = self.server
        Task { @MainActor in
            let id = server.open(channel)
            for await line in stream { server.receive(id, line) }
            server.closed(id)
        }
    }

    func handlerRemoved(context: ChannelHandlerContext) { lines?.finish() }
    func channelInactive(context: ChannelHandlerContext) { lines?.finish(); context.fireChannelInactive() }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var frame = unwrapInboundIn(data)
        switch frame.opcode {
        case .text, .continuation:
            var d = frame.unmaskedData
            pending.writeBuffer(&d)
            if frame.fin {
                lines?.yield(String(buffer: pending))
                pending.clear()
            }
        case .ping:
            context.writeAndFlush(wrapOutboundOut(WebSocketFrame(fin: true, opcode: .pong, data: frame.unmaskedData)), promise: nil)
        case .connectionClose:
            lines?.finish()
            context.close(promise: nil)
        default:
            _ = frame
        }
    }
}
