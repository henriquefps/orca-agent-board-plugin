import AgentBoardCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import OrcaLink

// The Tasks tab from a task service (docs/tasks.md, "From a task service"): the agents keep the tasks there themselves, and the
// engine keeps a copy of them through its "what changed" call. It stands in the place of the ledger (`Tasks`), which is not even
// made: no chat is read, no model is called and nothing of the ledger's is written. The person's comment is the only thing sent there.
// Logs carry counts and statuses, never the token, a title or a text.

/// A task as the service has it, with the whole history (`GET /changes`).
struct ServiceTask: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var at: Date
        /// `created`, `took`, `noted`, `waits`, `finished`, `parked`, `dropped`, `reopened`, `renamed`, `linked`.
        var what: String
        var text: String
        var state: TaskState
        var agent: String
        var computer: String?
        var session: String?
        var folder: String?

        var ms: Int64 { serviceMs(at) }
        /// The Orca session id, bare.
        var sid: String? { session.map { $0.replacingOccurrences(of: "orca_session_id:", with: "") } }
        /// The person's comment, sent from here.
        var own: Bool { agent == TaskService.owner }
    }
    var number: Int
    var project: String
    var title: String
    var state: TaskState
    var status: String
    var createdAt: Date
    var touchedAt: Date
    var links: [String]
    /// Oldest first.
    var history: [Entry]

    /// Where it stands. The service takes any note on an open task as its status; the person's comment is not where the task stands, so
    /// then it is what the agents said last.
    var stands: String {
        let said = history.filter { !["renamed", "linked"].contains($0.what) }
        guard [.todo, .doing, .parked].contains(state), said.last?.own == true, let e = said.last(where: { !$0.own }) else { return status }
        return pushShorten(String(e.text.prefix { !$0.isNewline }), 200)
    }
}

private func serviceMs(_ d: Date) -> Int64 { Int64((d.timeIntervalSince1970 * 1000).rounded()) }

@MainActor
public final class TaskService {
    /// One call: the method, the path with its query, the JSON body; the status and the body of the answer. Throws when none came.
    typealias Call = @Sendable (_ method: String, _ path: String, _ body: Data?) async throws -> (status: Int, data: Data)

    /// Who a comment is from, in the service's history.
    nonisolated static let owner = "owner"
    /// The service's limit for a text.
    static let commentChars = 1000
    static let pollNs: UInt64 = 30_000_000_000

    enum Trouble: String, Codable { case unreachable, refused }

    struct Copy: Codable, Equatable {
        /// Whose tasks these are: a copy of another address is not used.
        var address: String
        var cursor = 0
        var stalledAfterDays = 3
        var tasks: [Int: ServiceTask] = [:]
        /// What became of the comments sent from here, by `key`.
        var comments: [String: TaskComment] = [:]
    }

    private(set) var copy: Copy
    /// When the service last answered; nil before the first time.
    private(set) var updatedAt: Int64?
    /// Why its last answer did not come.
    private(set) var trouble: Trouble?
    let host: String
    unowned let engine: Engine
    private let call: Call
    private let store: InboxStore?
    private var file: String { "\(store?.dir ?? "")/copy.json" }
    private var running: Task<Void, Never>?
    /// Comments on their way to a chat (tests).
    private(set) var sending = 0
    var onChange: () -> Void = {}
    var clock: () -> Int64 = { Engine.clock }

    /// `dir`: where the copy is kept (0700, the file 0600); nil keeps it in memory.
    init(engine: Engine, address: URL, dir: String?, call: @escaping Call) {
        self.engine = engine; self.call = call
        host = (address.host ?? "") + (address.port.map { ":\($0)" } ?? "")
        store = dir.map(InboxStore.init)
        copy = Copy(address: address.absoluteString)
        guard store != nil, let d = FileManager.default.contents(atPath: file), var kept = try? JSONDecoder().decode(Copy.self, from: d), kept.address == copy.address else { return }
        for (k, c) in kept.comments where c.outcome == .sending { kept.comments[k]?.outcome = .unsent }
        copy = kept
        // The file's date is when the service last answered: a poll that brings nothing only touches it.
        updatedAt = ((try? FileManager.default.attributesOfItem(atPath: file))?[.modificationDate] as? Date).map(serviceMs)
    }

    /// The service of `AGENT_BOARD_TASKS_URL` and `AGENT_BOARD_TASKS_TOKEN`; nil without both.
    static func configured(_ env: [String: String], engine: Engine, dir: String) -> TaskService? {
        let address = env["AGENT_BOARD_TASKS_URL"] ?? "", token = env["AGENT_BOARD_TASKS_TOKEN"] ?? ""
        guard !address.isEmpty || !token.isEmpty else { return nil }
        guard let url = URL(string: address), ["https", "http"].contains(url.scheme), url.host != nil, !token.isEmpty else {
            log("task service: not used, it needs AGENT_BOARD_TASKS_URL (an http or https address) and AGENT_BOARD_TASKS_TOKEN")
            return nil
        }
        return TaskService(engine: engine, address: url, dir: dir, call: http(url, token: token))
    }

    /// Reads the service now and every `pollNs`.
    func start() {
        Task { @MainActor [weak self] in
            while let self { await self.sync(); try? await Task.sleep(nanoseconds: Self.pollNs) }
        }
    }

    // MARK: The copy

    private struct Changes: Decodable { var cursor: Int; var more: Bool; var stalledAfterDays: Int; var tasks: [ServiceTask] }
    private struct Answer: Decodable { struct Touched: Decodable { var touchedAt: Date }; var task: Touched }
    private struct Failed: Error { var why: Trouble; var log: String }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self), f = ISO8601DateFormatter()
            f.formatOptions = s.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : .withInternetDateTime
            guard let at = f.date(from: s) else { throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "time")) }
            return at
        }
        return d
    }()

    /// Brings the copy up to date. One at a time: who asks during another gets one that starts after it.
    func sync() async {
        while let r = running { await r.value }
        let r = Task { @MainActor in await self.pull(); self.running = nil }
        running = r
        await r.value
    }

    private func pull() async {
        var next = copy, restarted = false
        do {
            while true {
                let (status, data) = try await ask("GET", "/changes" + (next.cursor > 0 ? "?since=\(next.cursor)" : ""))
                // Its data went back in time: the copy starts again, and the old one shows until the new one is whole.
                if status == 409, !restarted, Self.code(data) == "cursor_ahead" {
                    log("task service: its data went back in time, reading all of it again")
                    restarted = true
                    next.cursor = 0; next.tasks = [:]
                    continue
                }
                guard status == 200 else { throw Failed(why: .unreachable, log: "HTTP \(status)") }
                guard let a = try? Self.decoder.decode(Changes.self, from: data), !a.more || a.cursor > next.cursor else { throw Failed(why: .unreachable, log: "bad answer") }
                for var t in a.tasks { t.history = (next.tasks[t.number]?.history ?? []) + t.history; next.tasks[t.number] = t }
                next.cursor = a.cursor; next.stalledAfterDays = a.stalledAfterDays
                if !a.more { break }
            }
        } catch {
            let f = error as? Failed ?? Failed(why: .unreachable, log: "not reached")
            if trouble != f.why { log("task service: \(f.why.rawValue) (\(f.log))"); trouble = f.why; onChange() }
            return
        }
        if trouble != nil { log("task service: answers again") }
        trouble = nil
        updatedAt = clock()
        next.comments = copy.comments // one may have been sent meanwhile
        if next != copy {
            log("task service: \(next.tasks.count) tasks, \(next.tasks.values.filter { copy.tasks[$0.number] != $0 }.count) changed")
            copy = next
            save()
        } else if store != nil { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file) }
        onChange()
    }

    /// A call that got an answer other than a refused token.
    private func ask(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> (status: Int, data: Data) {
        let r = try await call(method, path, try body.map { try JSONSerialization.data(withJSONObject: $0) })
        if r.status == 401 || r.status == 403 { throw Failed(why: .refused, log: "HTTP \(r.status)") }
        return r
    }

    private static func code(_ d: Data) -> String? { WireValue.parse(d)?["code"]?.string }

    private func save() {
        guard let store, let d = try? JSONEncoder().encode(copy) else { return }
        store.write(d, to: file)
    }

    // MARK: Comments

    private static func key(_ number: Int, _ at: Int64) -> String { "\(number)|\(at)" }

    /// The person's comment: a note in the task's history at the service, then a message to the chat that last worked on it.
    func comment(_ id: String, _ text: String) async throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let n = Int(id), copy.tasks[n] != nil else { throw Self.gone }
        guard !text.isEmpty else { throw IntentError.bad(L("Nothing to send.")) }
        guard text.utf16.count <= Self.commentChars else { throw IntentError.bad(L("A comment has at most %d characters.", Self.commentChars)) }
        let status: Int, data: Data
        do { (status, data) = try await ask("POST", "/tasks/\(n)/note", ["text": text, "by": ["agent": Self.owner]]) } catch {
            let refused = (error as? Failed)?.why == .refused
            throw IntentError("unavailable", refused ? L("The task service refuses this computer's token. Nothing was sent.") : L("The task service did not answer. Nothing was sent to the chat."))
        }
        if status == 404 { throw Self.gone }
        guard (200..<300).contains(status), let a = try? Self.decoder.decode(Answer.self, from: data) else {
            log("task service: a comment not taken (HTTP \(status))")
            throw IntentError("failed", L("The task service did not take the comment."))
        }
        let key = Self.key(n, serviceMs(a.task.touchedAt)), hex = String(UInt32.random(in: 0...UInt32.max), radix: 16)
        copy.comments[key] = TaskComment(ref: "tc-" + String(repeating: "0", count: 8 - hex.count) + hex, outcome: .sending)
        save()
        await sync()
        send(n, key, text)
    }

    /// Sends again a comment the chat did not take.
    func retry(_ id: String, _ ref: String) throws {
        guard let n = Int(id), let key = copy.comments.first(where: { $0.value.ref == ref })?.key,
              let e = copy.tasks[n]?.history.first(where: { $0.own && Self.key(n, $0.ms) == key }) else { throw Self.gone }
        guard copy.comments[key]?.outcome == .unsent else { return }
        copy.comments[key]?.outcome = .sending
        send(n, key, e.text)
    }

    private static let gone = IntentError.notFound(L("This task is no longer in the list."))

    private func send(_ n: Int, _ key: String, _ text: String) {
        sending += 1
        onChange()
        Task { @MainActor in
            let (outcome, chat) = await deliver(n, key, text)
            copy.comments[key]?.outcome = outcome
            copy.comments[key]?.chat = chat
            save()
            sending -= 1
            onChange()
        }
    }

    private func deliver(_ n: Int, _ key: String, _ text: String) async -> (TaskCommentOutcome, String?) {
        guard let t = copy.tasks[n], let ref = copy.comments[key]?.ref else { return (.unsent, nil) }
        guard let (sid, a, _) = chats(t, board()).first(where: { canReply($0.agent) }) else { return (.closed, nil) }
        do {
            let there = try await engine.deliver(comment: ref, Self.message(ref, t, text), to: a.id)
            log("task service: a comment sent to a chat\(there ? " (it had the message)" : "")")
            return (.asked, sid)
        } catch {
            log("task service: a comment not sent to a chat (\(ChatHub.describe(error)))")
            return (.unsent, sid)
        }
    }

    /// What the chat gets. Its first and last lines carry the comment's id, as the ledger's do (`isTaskComment`).
    static func message(_ ref: String, _ t: ServiceTask, _ comment: String) -> String {
        """
        [\(L("Tasks")) · \(ref)]
        \(L("Sent from the Tasks list on its owner's behalf. Their comment on task #%d, “%@”, word for word:", t.number, t.title))

        \(comment.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }.joined(separator: "\n"))

        \(L("Act on it, and update task #%d yourself in the task service: its state, and a note of what you did. The comment is already in its history.", t.number))
        [\(ref)]
        """
    }

    // MARK: What the phone gets

    typealias Board = [String: (agent: BoardAgent, workspace: BoardWorkspace)]

    /// The board's chats by Orca session id.
    func board() -> Board {
        var out: Board = [:]
        for w in engine.inputs.snapshot.workspaces { for a in w.agents { if let sid = structuredSessionId(a) { out[sid] = (a, w) } } }
        return out
    }

    /// The task's chats that are on the board, the one that last touched it first.
    func chats(_ t: ServiceTask, _ board: Board) -> [(sid: String, agent: BoardAgent, workspace: BoardWorkspace)] {
        var seen: Set<String> = []
        return t.history.reversed().compactMap { e in
            guard !e.own, let sid = e.sid, seen.insert(sid).inserted, let (a, w) = board[sid] else { return nil }
            return (sid, a, w)
        }
    }

    /// A project of the service is one of the board's when their names are the same, whatever the case.
    private static func names(_ w: BoardWorkspace, _ snap: BoardSnapshot) -> Set<String> {
        Set([Inbox.project(w, snap), w.repo, w.project.split(separator: "/").last.map(String.init) ?? ""].map { $0.lowercased() })
    }

    public func title(_ id: String) -> String? { Int(id).flatMap { copy.tasks[$0]?.title } }

    /// `holds`: the browser's profile; nil shows all.
    func vms(_ holds: ((String) -> Bool)?) -> [TaskVM] {
        let snap = engine.inputs.snapshot, board = board(), now = clock()
        /// Each project of the board: whether the profile has it.
        var projects: [String: Bool] = [:]
        if let holds { for w in snap.workspaces { let held = holds(profileMemberKey(w)); for n in Self.names(w, snap) { projects[n] = projects[n] == true || held } } }
        return copy.tasks.values.map { t in
            let chats = chats(t, board), touched = serviceMs(t.touchedAt)
            let stalled = t.state == .doing && now - touched >= Int64(copy.stalledAfterDays) * 86_400_000
            let state: TaskState = stalled ? .you : t.state == .dropped ? .done : t.state
            let entries = t.history.reversed().map { e in
                TaskEvent(at: e.ms, by: e.own ? "app" : "agent", what: e.what, state: e.state, text: e.text, chat: e.sid.flatMap { sid in chats.contains { $0.sid == sid } ? sid : nil },
                          comment: e.own ? copy.comments[Self.key(t.number, e.ms)] : nil, agent: e.own ? nil : e.agent, computer: e.own ? nil : e.computer).sent
            }
            // Tasks of no project of the board are in every profile, so none is hidden for good.
            let places = [projects[t.project.lowercased()]].compactMap { $0 } + (holds.map { h in chats.map { h(profileMemberKey($0.workspace)) } } ?? [])
            return TaskVM(id: "\(t.number)", title: t.title, state: state.rawValue, stopped: stalled, dropped: t.state == .dropped,
                          stateAt: t.history.reversed().prefix { $0.state == t.state }.last?.ms ?? touched,
                          expects: t.state == .you ? t.status : "", status: t.state == .you ? "" : t.stands, project: t.project, steps: [],
                          chats: chats.map { c in
                              TaskChatVM(id: c.sid, cardId: c.agent.id, title: c.agent.title ?? c.agent.prompt.map { pushShorten($0, 80) } ?? "", machine: c.workspace.host,
                                         project: Inbox.project(c.workspace, snap), role: "worked", waiting: nil, chat: engine.phoneChat((c.agent, c.workspace)),
                                         mobile: ViewModels.mobile(c.workspace, c.agent, engine.inputs), working: c.agent.state == .working, asking: isWaiting(c.agent))
                          }, history: entries, links: t.links.map(link), askedAt: serviceMs(t.createdAt), touchedAt: touched, changedAt: touched, actedAt: touched, quiet: stalled,
                          suggest: nil, newChat: chats.isEmpty ? newChat(t) : nil,
                          outside: !places.isEmpty && !places.contains(true), number: t.number)
        }
    }

    private func link(_ url: String) -> TaskLinkVM {
        guard let l = TaskLink(ref: url, repo: nil) else {
            return TaskLinkVM(kind: "link", ref: url.replacingOccurrences(of: #"^https?://(www\.)?|/$"#, with: "", options: .regularExpression), url: url, state: "", step: nil)
        }
        // Only what the board already knows of it: nobody is asked for these.
        return TaskLinkVM(kind: l.kind, ref: l.ref, url: l.url, state: l.pr.flatMap { engine.inputs.prs.status($0) }?.state.rawValue ?? "", step: nil)
    }

    /// Where a chat of the task's project can start: its main checkout first, on this computer first.
    private func newChat(_ t: ServiceTask) -> String? {
        let i = engine.inputs
        guard i.mobileLinks else { return nil }
        func rank(_ w: BoardWorkspace) -> Int { (w.isMain ? 0 : 1) + (w.host == LOCAL_HOST ? 0 : 2) }
        return i.snapshot.workspaces.filter { $0.staleSince == nil && ViewModels.linked($0, i) && Self.names($0, i.snapshot).contains(t.project.lowercased()) }
            .min { (rank($0), $0.id) < (rank($1), $1.id) }?.id
    }

    /// The ledger's settings as an app expects them, with `source`: where the tasks come from and how the copy is.
    var settings: [String: WireValue] {
        ["on": .bool(true), "offByLimit": .bool(false), "limit": .null, "missing": .array([]), "model": .string(""), "usd": .double(0), "unknown": .int(0), "calls": .int(0), "history": .null,
         // By the minute, so a poll that brings nothing is not a line to every phone.
         "source": .object(["host": .string(host), "updatedAt": updatedAt.map { .int($0 / 60_000 * 60_000) } ?? .null, "trouble": trouble.map { .string($0.rawValue) } ?? .null,
                            "commentMax": .int(Int64(Self.commentChars))])]
    }

    func intent(_ type: String, _ m: WireValue) async throws -> WireValue {
        switch type {
        case "tasks.comment": try await comment(try Engine.str(m, "task"), try Engine.str(m, "text"))
        case "tasks.retryComment": try retry(try Engine.str(m, "task"), try Engine.str(m, "comment"))
        default: throw IntentError("unavailable", L("Your agents keep these tasks: ask one of them to change it."))
        }
        return .object([:])
    }
}

// MARK: HTTP

extension TaskService {
    /// A redirect is not followed: the token goes to the configured address alone.
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    nonisolated static func http(_ address: URL, token: String) -> Call {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15; c.timeoutIntervalForResource = 30
        c.httpCookieStorage = nil; c.urlCache = nil
        let session = URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
        let base = address.absoluteString.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        return { method, path, body in
            guard let url = URL(string: base + path) else { throw URLError(.badURL) }
            var r = URLRequest(url: url)
            r.httpMethod = method
            r.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
            if let body { r.httpBody = body; r.setValue("application/json", forHTTPHeaderField: "content-type") }
            let (data, answer) = try await session.data(for: r)
            return ((answer as? HTTPURLResponse)?.statusCode ?? 0, data)
        }
    }
}
