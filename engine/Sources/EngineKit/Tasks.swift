import AgentBoardCore
import Foundation
import OrcaLink

// `--serve`: the tasks' ledger (docs/tasks.md): what the person asked their agents to do, across every chat they type
// in. When a followed chat ends a turn, the turn alone and the chat's listed tasks go to a text model (TasksAI.swift),
// which proposes changes; `apply` is the only thing that writes them, each tied to a line of the turn. Facts (a pull
// request merged, a release out) and other chats' answers move tasks without a model. Kept in
// `tasks/` in the config folder (`EnginePaths`) (0700), one 0600 file per task. Logs never carry titles, quotes or message text.

public struct TaskStep: Codable, Equatable, Sendable {
    public var title: String
    public var done = false
    /// What shows it is done: a quote, `PR #20`, `v1.2.0`; nil when the person marked it.
    public var proof: String?
    /// When it was last marked, and by the person's hand.
    public var at: Int64?
    var personAt: Int64?
}

public enum TaskRole: String, Codable, Sendable { case asked, works, consulted }

/// A chat a task lives in.
public struct TaskChat: Codable, Equatable, Sendable {
    /// Its Orca session id; until that is known, the Dispatch (`ctx_…`) or the message (`msg_…`) that went to it.
    public var id: String
    public var role: TaskRole
    public var title = ""
    public var cardId = ""
    public var machine = ""
    public var project = ""
    /// Its profile member key (`profileMemberKey`).
    public var member = ""
    var dispatch: String?
    /// The chat that started that Dispatch: the one Orca is asked about it.
    var asker: String?
    /// Since when its answer is awaited; nil when nothing is.
    public var waiting: Int64?
}

/// A pull request or a release that delivers a task or one of its steps.
public struct TaskLink: Codable, Equatable, Sendable {
    /// `pr` or `release`.
    public var kind: String
    /// `#20`, `v1.2.0`.
    public var ref: String
    public var url: String
    /// `open`, `draft`, `merged`, `closed`; `pending`, `published`; `unknown` until GitHub says.
    public var state: String
    /// The step it delivers, counting from 1.
    public var step: Int?
    /// Its checks were running when GitHub was last asked.
    var running: Bool?

    static let tag = #"^v?\d+\.\d+[\w.+-]*$"#

    /// `#12` and a release's tag need `repo` (`owner/name`); nil for anything else.
    init?(ref: String, repo: String?, state: String? = nil) {
        let r = ref.trimmingCharacters(in: CharacterSet(charactersIn: " .,;()\"'"))
        if let p = PrRef(url: r) ?? (r.hasPrefix("#") ? repo.flatMap { PrRef(url: "https://github.com/\($0)/pull/\(r.dropFirst())") } : nil) {
            kind = "pr"; self.ref = "#\(p.number)"; url = "https://github.com/\(p.owner)/\(p.name)/pull/\(p.number)"; self.state = state ?? "unknown"
        } else if let m = TaskText.first(#"^https://github\.com/[\w.-]+/[\w.-]+/releases/tag/(\S+)$"#, r) {
            kind = "release"; self.ref = m; url = r; self.state = state ?? "pending"
        } else if let repo, r.range(of: Self.tag, options: .regularExpression) != nil {
            kind = "release"; self.ref = r; url = "https://github.com/\(repo)/releases/tag/\(r)"; self.state = state ?? "pending"
        } else { return nil }
    }

    var pr: PrRef? { kind == "pr" ? PrRef(url: url) : nil }
    var repo: String { url.split(separator: "/").dropFirst(2).prefix(2).joined(separator: "/") }
    /// It will not change any more.
    var final: Bool { ["merged", "closed", "published"].contains(state) }
    var landed: Bool { state == "merged" || state == "published" }
    var proof: String { kind == "pr" ? "PR \(ref)" : ref }
}

/// One line of a task's history: who or what, and where in which chat.
public struct TaskEvent: Codable, Equatable, Sendable {
    public var at: Int64
    /// `person` (in a chat), `agent`, `mail` (another agent), `fact` (a step's output, GitHub), `app` (corrected by hand), `import`.
    public var by: String
    /// `state`, `step`, `handoff`, `answered`, `failed` and `stopped` (a worker), `merged` (a pull request), `released`,
    /// `renamed`, `joined` (another task),
    /// `imported`, `note` (an imported line that changed nothing), `comment` (the person's, on the task) and `reply` (the
    /// agent's answer to one).
    public var what: String
    public var state: TaskState?
    public var step: String?
    /// The quote, the pull request or release, the other chat's or task's title.
    public var text = ""
    /// The chat (`TaskChat.id`) and its item.
    public var chat: String?
    public var item: String?
    /// What became of a `comment` (TasksComment.swift).
    public var comment: TaskComment?
    /// `TaskEvent.sent`.
    var dropped: Bool?
    /// Who wrote it at a task service (TaskService.swift), and on which computer.
    var agent: String?
    var computer: String?
}

public struct LedgerTask: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var state: TaskState
    /// When the evidence of its state is from; the person's last correction of it.
    public var stateAt: Int64
    var personAt: Int64?
    public var expects = ""
    public var status = ""
    public var steps: [TaskStep] = []
    public var chats: [TaskChat] = []
    /// Oldest first.
    public var history: [TaskEvent] = []
    public var links: [TaskLink] = []
    public var askedAt: Int64
    public var touchedAt: Int64
    /// The person said it is not a task: kept only so it does not come back.
    var discarded = false
    /// A task of another chat that looks like the same one, and those the person said are not.
    public var suggest: String?
    var distinct: [String] = []
    var imported: TaskImportMark?
    /// When the person last acted on it: their message moved or mentioned it, or they corrected it (TasksShown.swift).
    var actedAt: Int64?
    /// The last prompt Jev tied it to (TasksPrompt.swift).
    var promptAt: Int64?
    /// When its checks last started or ended.
    var factAt: Int64?
    /// The newest line a change of the model was applied from.
    var engineAt: Int64?
}

/// What the ledger knows of one chat, by session id.
struct TaskChatRecord: Codable, Equatable {
    /// The turn end read last (the board's time): another one is read.
    var seen: Int64 = 0
    /// Everything up to here was read.
    var mark = TaskMark()
    /// The history before this place was not read (nil: nothing was read turn by turn yet).
    var from: TaskMark?
    /// How far reading the history got, when it was stopped; `built` once it reached `from`.
    var back: TaskMark?
    var built = false
    /// The person types in it; nil until its messages were looked at.
    var followed: Bool?
    var offers: [String] = []
    /// It was read up to here outside, and imported.
    var imported: Int64?
}

/// A message between chats: who sent it, who got it, and the task it is about.
struct TaskMail: Codable, Equatable { var from: String?; var to: String?; var task: String?; var at: Int64 = 0 }

/// A history reading: what it covers and how far it got.
public struct TaskHistory: Codable, Equatable, Sendable {
    public var running = true
    public var chats: Int
    public var pieces: Int
    public var done = 0
    /// Why it stopped before the end: `stopped`, `limit`, `failed`.
    public var ended: String?
}

/// How much there is to read of one chat's history.
public struct TaskHistoryPlan: Encodable, Equatable, Sendable {
    public var chat: String
    public var title: String
    public var messages: Int
    public var pieces: Int
    public var usd: Double
}

@MainActor
public final class Tasks {
    /// Open and not mentioned for this long: quiet.
    static let quietMs: Int64 = 5 * 86_400_000
    /// A finished task untouched for this long is dropped.
    static let keepMs: Int64 = 180 * 86_400_000
    static let maxMail = 1000
    /// Finished tasks the model still sees, so a follow-up lands on them.
    static let recentDone = 8

    public internal(set) var tasks: [String: LedgerTask] = [:]
    var chats: [String: TaskChatRecord] = [:]
    var mail: [String: TaskMail] = [:]
    /// Settings › Tasks, off by default: off, no chat is read and nothing is sent to a model.
    public private(set) var on = false
    /// The Inbox's models and Sonnet 5.6, the default first.
    public static let models = InboxAI.models + ["claude-sonnet-5-6"]
    public private(set) var model = models[0]
    /// The limit the person turned the ledger back on past, with its month.
    var limitOverride: String?
    public var reader: TaskReader?
    /// Which task a prompt is about (TasksPrompt.swift); nil without its key.
    var judge: PromptJudge?
    var turns: [String: TaskTurn] = [:]
    var asking: Set<String> = []
    /// The tasks with a comment being read or sent.
    var commenting: Set<String> = []
    /// The prompts asked about whose turn was not read yet.
    var awaited: Set<String> = []
    /// The costs and the monthly limit are the Inbox's: one budget for both.
    let inbox: Inbox
    unowned let engine: Engine
    let store: InboxStore?
    public var onChange: () -> Void = {}
    public private(set) var history: TaskHistory?
    var historyRun: Task<Void, Never>?

    /// When it was turned on: a chat that was quiet since before it keeps its past unread until the person asks.
    var onSince: Int64 = 0
    /// What the board last showed of each chat.
    struct Place { var title: String, cardId: String, machine: String, project: String, member: String, repo: String?, seen: Int64, folders: [String] = [], working = false, waiting = false, prompt = "", record = false }
    var places: [String: Place] = [:]
    var queue: [String] = []
    var busy: Set<String> = []
    /// Turn ends whose reading failed: tried again on the next one, or when the engine starts.
    var failed: [String: Int64] = [:]
    /// Imported chats the board does not show yet.
    var imports: [String: TaskImportChat] = [:]
    /// Tasks joined into others: an answer on its way lands on the one that stayed, and an import does not bring them back.
    var joined: [String: String] = [:]
    var releasesAt: [String: Int64] = [:]
    /// When each chat's workers were read last.
    var workersAt: [String: Int64] = [:]
    /// TasksShown.swift: the tasks answered while going through the old ones, as they were before and when that was.
    var sorted: [String: (was: LedgerTask, at: Int64)] = [:]
    var retryDelay: () async -> Void = { try? await Task.sleep(nanoseconds: InboxAI.retryAfterNs) }
    var clock: () -> Int64 = { Engine.clock }

    /// `dir` nil keeps everything in memory (demo data, the dry run).
    public init(engine: Engine, inbox: Inbox, dir: String?, tasks: [LedgerTask] = []) {
        self.engine = engine; self.inbox = inbox
        store = dir.map(InboxStore.init)
        defer { for id in self.tasks.keys { self.tasks[id]?.fillActed() } }
        for t in tasks { self.tasks[t.id] = t }
        guard let dir else { return }
        let fm = FileManager.default, dec = JSONDecoder()
        for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where name.hasPrefix("t") && name.hasSuffix(".json") {
            if let d = fm.contents(atPath: "\(dir)/\(name)"), let t = try? dec.decode(LedgerTask.self, from: d) { self.tasks[t.id] = t }
        }
        if let d = fm.contents(atPath: "\(dir)/chats.json"), let c = try? dec.decode(Kept.self, from: d) { chats = c.chats; mail = c.mail; joined = c.joined; imports = c.imports }
        if let s = fm.contents(atPath: "\(dir)/settings.json").flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) {
            on = s["on"] as? Bool ?? false
            onSince = (s["since"] as? NSNumber)?.int64Value ?? 0
            limitOverride = s["limitOverride"] as? String
            if let m = s["model"] as? String, Self.models.contains(m) { model = m }
        }
        loadPrompts()
        loadComments()
    }

    /// The title the board shows for a task whose record a message carries.
    public func title(_ id: String) -> String? { resumed(id).flatMap { tasks[$0]?.title } }

    struct Kept: Codable { var chats: [String: TaskChatRecord]; var mail: [String: TaskMail]; var joined: [String: String]; var imports: [String: TaskImportChat] }

    // MARK: Settings

    var limitKey: String { "\(InboxCosts.month(clock()))|\(inbox.monthlyLimit ?? 0)" }
    /// This month's spend, the Inbox's and this, reached the limit, and the person did not turn the ledger back on past it.
    public var offByLimit: Bool { inbox.monthlyLimit.map { inbox.monthSpend >= $0 } == true && limitOverride != limitKey }
    /// A model may be called now.
    var allowed: Bool { on && reader != nil && !offByLimit }

    /// Turned on again, each chat goes on from where its reading stopped.
    public func setOn(_ on: Bool) {
        let was = self.on && !offByLimit
        guard on != was else { return }
        self.on = on
        if on, offByLimit { limitOverride = limitKey }
        failed = [:]
        if on { onSince = clock() } else { queue = []; stopHistory() }
        saveSettings()
        log("tasks: \(on ? "on" : "off")")
        onChange()
    }

    public func setModel(_ m: String) {
        guard Self.models.contains(m), m != model else { return }
        model = m
        saveSettings()
        log("tasks: model \(InboxAI.name(m))")
        onChange()
    }

    func saveSettings() {
        var s: [String: Any] = ["on": on, "model": model, "since": onSince]
        s["limitOverride"] = limitOverride
        guard let store else { return }
        store.write((try? JSONSerialization.data(withJSONObject: s, options: [.sortedKeys])) ?? Data(), to: "\(store.dir)/settings.json")
    }

    func save(_ ids: some Sequence<String> = [String]()) {
        for id in ids { if let store, let t = tasks[id], let d = try? JSONEncoder().encode(t) { store.write(d, to: "\(store.dir)/\(id).json") } }
        onChange()
    }

    func saveChats() {
        if mail.count > Self.maxMail { for m in mail.sorted(by: { $0.value.at < $1.value.at }).prefix(mail.count - Self.maxMail) { mail[m.key] = nil } }
        if let store, let d = try? JSONEncoder().encode(Kept(chats: chats, mail: mail, joined: joined, imports: imports)) { store.write(d, to: "\(store.dir)/chats.json") }
    }

    func drop(_ id: String) {
        tasks[id] = nil
        if let store { unlink("\(store.dir)/\(id).json") }
    }

    // MARK: Turn ends

    /// A new snapshot: chats that ended a turn since they were last read are read, one turn at a time per chat.
    public func observe(_ snap: BoardSnapshot) {
        place(snap)
        takeImports()
        promptsChanged()
        guard allowed else { return }
        var changed = false
        for (sid, p) in places where p.seen > 0 {
            if let r = chats[sid] { if r.seen == p.seen { continue } } else if p.seen <= onSince {
                // The chat's past: read only when the person asks for it (`startHistory`).
                chats[sid] = TaskChatRecord(seen: p.seen, mark: TaskMark(at: p.seen))
                changed = true
                continue
            }
            if failed[sid] != p.seen, !queue.contains(sid), !busy.contains(sid) { queue.append(sid) }
        }
        factsChanged()
        let now = clock()
        for t in tasks.values where t.state.ended && !t.discarded && now - t.touchedAt > Self.keepMs { drop(t.id); changed = true }
        if changed { saveChats() }
        pump()
        checkWorkers()
    }

    /// Where every structured chat is now (`seen` 0 while its turn runs; background work alone does not count), and
    /// its title on the tasks it is part of.
    func place(_ snap: BoardSnapshot) {
        places = [:]
        for w in snap.workspaces where w.staleSince == nil {
            for a in w.agents {
                guard let sid = structuredSessionId(a) else { continue }
                let working = a.state == .working && a.turnEndedAt == nil
                places[sid] = Place(title: a.title ?? a.prompt.map { pushShorten($0, 80) } ?? "", cardId: a.id, machine: w.host, project: Inbox.project(w, snap),
                                    member: profileMemberKey(w), repo: w.project.hasPrefix("github.com/") ? String(w.project.dropFirst("github.com/".count)) : nil,
                                    seen: working ? 0 : a.turnEndedAt ?? a.updatedAt,
                                    folders: [w.path.split(separator: "/").last.map(String.init) ?? "", w.repo, w.name, Inbox.project(w, snap)],
                                    working: working, waiting: isWaiting(a), prompt: inboxHash(a.promptSent ?? ""), record: mayCarryTasks(a.promptSent))
            }
        }
        if !imports.isEmpty { matchImports() }
        for t in tasks.values where !t.discarded {
            var n = t
            for i in n.chats.indices { fill(&n.chats[i]) }
            if n != t { tasks[t.id] = n; save([t.id]) }
        }
    }

    func fill(_ c: inout TaskChat) {
        guard let p = places[c.id] else { return }
        c.title = p.title; c.cardId = p.cardId; c.machine = p.machine; c.project = p.project; c.member = p.member
    }

    func pump() {
        while busy.count < InboxAI.maxRunning, let i = queue.firstIndex(where: { !busy.contains($0) }) {
            let sid = queue.remove(at: i)
            busy.insert(sid)
            Task { @MainActor [weak self] in
                await self?.readTurn(sid)
                self?.busy.remove(sid)
                self?.pump()
                self?.promptsChanged()
                self?.onChange()
            }
        }
    }

    /// Nothing queued or running (tests).
    var idle: Bool { queue.isEmpty && busy.isEmpty && asking.isEmpty && commenting.isEmpty && history?.running != true }

    /// What a chat did since it was last read.
    func readTurn(_ sid: String) async {
        guard allowed, let p = places[sid], p.seen > 0, let port = await engine.chatPort(host: p.machine), port.supports(ChatCapability.structured) else { return }
        var rec = chats[sid]
        guard let got = await Self.fetch(port, sid, after: rec?.mark), !got.working else { return }
        // Seen for the first time after the ledger was turned on: its last turn, and all of it since then.
        let mark = rec?.mark
        let start = got.items.firstIndex { i in mark.map { $0.isBefore(i, epoch: got.epoch) } ?? (i.at >= onSince) } ?? got.items.count
        let from = mark == nil ? min(start, Self.lastTurn(got.items)) : start
        let new = Array(got.items[from...])
        var r = rec ?? TaskChatRecord()
        if r.followed != true {
            r.followed = new.contains(where: TaskText.typed) ? true : r.followed
            // Never typed in, as far as is known: its older messages say, once.
            if r.followed == nil { r.followed = await Self.typedIn(port, sid, got) }
        }
        rec = r
        guard !new.isEmpty else { r.seen = p.seen; chats[sid] = r; saveChats(); return }
        if r.from == nil, r.followed == true { r.from = TaskMark(new[0], epoch: got.epoch) }
        // A question still open is read again with its answer.
        let past = from + (new.firstIndex(where: TaskText.waitsForPerson) ?? new.count) - 1
        let end = past >= 0 ? TaskMark(got.items[past], epoch: got.epoch) : TaskMark(at: new[0].at - 1)
        let lines = TaskText.lines(await Self.whole(port, sid, new), epoch: got.epoch, repo: p.repo)
        let before = TaskText.lines(Array(got.items[..<from]), epoch: got.epoch, repo: p.repo).last { $0.who == .agent }
        let pieces = TaskText.pieces(lines, before: before, end: end)
        answers(lines, sid)
        chats[sid] = r
        if r.followed != true { noteMail(lines, sid) } // a worker's chat: only its place in its coordinator's task, and the answers to comments
        for piece in pieces where r.followed == true || piece.comment.flatMap(commented) != nil {
            guard await read(piece, sid) == nil else {
                failed[sid] = p.seen
                return saveChats()
            }
            if r.followed == true { chats[sid]?.mark = piece.end }
        }
        foldAnswers(lines)
        chats[sid]?.mark = end
        chats[sid]?.seen = p.seen
        saveChats()
        await readWorkers(sid, p.machine)
        onChange()
    }

    struct Fetched { var items: [ChatItem]; var epoch: String?; var working: Bool; var hasOlder: Bool; var oldest: ChatCursor? }

    /// The chat's items from the newest back to `after` and the agent's message before it (nil: the newest pages alone);
    /// `all`: to its start.
    static func fetch(_ port: ChatPort, _ sid: String, after: TaskMark?, all: Bool = false) async -> Fetched? {
        guard var page = try? await port.chatTail(sid, limit: 50) else { return nil }
        var f = Fetched(items: page.items, epoch: page.epoch, working: page.working, hasOlder: page.hasOlder, oldest: page.oldest)
        func enough() -> Bool {
            if all { return false }
            guard let after else { return lastTurn(f.items) > 0 }
            return f.items.contains { !after.isBefore($0, epoch: f.epoch) && $0.kind == "message" && $0.role == "assistant" && !$0.sub }
        }
        while !enough(), page.hasOlder, let cursor = page.oldest {
            guard !Task.isCancelled, let older = try? await port.chatHistory(sid, before: cursor, limit: 100) else { return nil }
            if older.items.isEmpty { break }
            f.items = older.items + f.items
            f.hasOlder = older.hasOlder; f.oldest = older.oldest
            page = older
        }
        return f
    }

    /// Where the newest turn starts: the messages that opened the last row that belongs to a turn.
    static func lastTurn(_ items: [ChatItem]) -> Int {
        func opens(_ i: ChatItem) -> Bool { i.kind == "message" && i.role == "user" && !i.sub }
        guard let last = items.lastIndex(where: { !opens($0) }) else { return 0 }
        var i = last
        if let t = items[last].turn ?? (items[last].kind == "turn" ? items[last].id : nil), let first = items.firstIndex(where: { $0.turn == t || $0.id == t }) { i = first } else {
            while i > 0, !opens(items[i]) { i -= 1 }
        }
        while i > 0, opens(items[i - 1]) || items[i - 1].kind == "turn" { i -= 1 }
        return i
    }

    /// Whether the person ever typed in the chat, from up to 10 older pages.
    static func typedIn(_ port: ChatPort, _ sid: String, _ f: Fetched) async -> Bool {
        if f.items.contains(where: TaskText.typed) { return true }
        var cursor = f.oldest, more = f.hasOlder
        for _ in 0..<10 {
            guard more, let c = cursor, let page = try? await port.chatHistory(sid, before: c, limit: 100) else { break }
            if page.items.contains(where: TaskText.typed) { return true }
            cursor = page.oldest; more = page.hasOlder && !page.items.isEmpty
        }
        return false
    }

    /// The messages the page cut, whole.
    static func whole(_ port: ChatPort, _ sid: String, _ items: [ChatItem]) async -> [ChatItem] {
        var out = items
        for (n, i) in items.enumerated() where i.kind == "message" && i.truncated == true && !i.sub && i.role != "reasoning" {
            if let full = try? await port.chatItem(sid, itemId: i.id), full.text?.isEmpty == false { out[n].text = full.text }
        }
        return out
    }

    // MARK: One piece

    /// Reads one piece into the ledger: the ids first, then the model's changes. Returns why it could not (`limit`,
    /// `failed`); nothing changed then but what the ids and facts already prove.
    func read(_ piece: TaskPiece, _ sid: String) async -> String? {
        var piece = piece
        // Each comment as the ledger has it, without the words around it.
        for i in piece.lines.indices { if let c = piece.lines[i].comment, let f = find(c) { piece.lines[i].text = f.event.text + "\n\n" + f.comment.ask } }
        // A record's words are the ledger's own, old ones among them: only that the person went back to the task is new.
        for i in piece.lines.indices { if let r = piece.lines[i].record, let id = resumed(r), let t = tasks[id] {
            piece.lines[i].text = L("Let's go back to the task “%@”.", t.title)
            resume(id, in: sid)
        } }
        if piece.comment.map({ find($0) != nil }) ?? piece.records.contains(where: { tasks[joined[$0] ?? $0] != nil }) {
            // A task he said is not one takes nothing, and neither does any other.
            piece.only = piece.comment.map { [$0].compactMap(commented) } ?? piece.records.compactMap(resumed)
            guard !piece.only.isEmpty else { return nil }
        }
        settle(&piece, sid)
        let listed = listed(sid, piece)
        // Without the person's words nothing opens, and without a task nothing moves.
        guard piece.lines.contains(where: { $0.who == .person }) || listed.contains(where: { !$0.state.ended }) else { return nil }
        guard allowed, let reader else { return on && offByLimit ? "limit" : "failed" }
        var labels: [String: String] = [:]
        let briefs = listed.enumerated().map { n, t in
            labels["t\(n + 1)"] = t.id
            return TaskBrief(id: "t\(n + 1)", title: t.title, state: t.state, expects: t.expects, status: t.status,
                             steps: t.steps.map { ($0.title, $0.done) }, setByPerson: t.personAt != nil && t.personAt == t.stateAt)
        }
        var shown = piece.lines
        for i in shown.indices { if let t = shown[i].task ?? its(shown[i]) { shown[i].task = labels.first { $0.value == t }?.key } }
        let input = TaskInput(project: places[sid]?.project ?? "", chat: places[sid]?.title ?? "", tasks: briefs,
                              discarded: tasks.values.filter { t in t.discarded && t.chats.contains { $0.id == sid } }.sorted { $0.askedAt < $1.askedAt }.suffix(30).map(\.title),
                              offers: chats[sid]?.offers ?? [], before: piece.before, lines: shown,
                              commented: piece.lines.filter { $0.comment.flatMap(find) != nil }.map(\.id))
        let model = self.model
        var answer: TaskAnswer?
        for attempt in 0..<2 {
            if attempt > 0 { await retryDelay() }
            guard allowed, !Task.isCancelled else { return on && offByLimit ? "limit" : "failed" }
            let t = await Inbox.timed { @Sendable in try await reader.read(input, model: model) }
            if let u = t.usage { spend(u, project: input.project, ok: t.error == nil) }
            answer = t.value
            log("tasks: read \(piece.lines.count) lines (\(t.report(InboxAI.name(model)) ?? "none")\(t.value.map { ", \($0.changes.count) changes" } ?? ""))")
            // Twice an answer that can't be read: this piece is left out, so it does not hold up all that follows.
            if attempt == 1, t.error?.hasPrefix("bad answer") == true { return nil }
            if answer != nil || !(t.error.map(InboxAI.retryable) ?? false) { break }
        }
        // Turned off meanwhile: this piece is read again when it is back on.
        guard on, let answer else { return "failed" }
        apply(answer, piece, sid, labels)
        settle(&piece, sid)
        save(waits(piece, sid) + (piece.only.isEmpty ? once(sid) + divert(piece, sid) : []))
        return nil
    }

    /// Records a call's cost, under the limit the Inbox shares.
    func spend(_ u: InboxUsage, project: String, ok: Bool) {
        inbox.costs.add(InboxCostRecord(at: clock(), usage: u, project: project, ok: ok, run: String(UInt32.random(in: 0...UInt32.max), radix: 16), feature: "tasks"))
        inbox.checkLimit()
    }

    /// The tasks a piece may move: those of the comment or the records that opened its turn, else the chat's.
    func listed(_ sid: String, _ piece: TaskPiece) -> [LedgerTask] {
        piece.only.isEmpty ? listed(sid) : Set(piece.only).compactMap { tasks[$0] }.sorted { ($0.askedAt, $0.id) < ($1.askedAt, $1.id) }
    }

    /// The chat's tasks as the model sees them: the open ones and the last finished, oldest first.
    func listed(_ sid: String) -> [LedgerTask] {
        let here = tasks.values.filter { t in !t.discarded && t.chats.contains { $0.id == sid } }
        let done = here.filter(\.state.ended).sorted { $0.stateAt > $1.stateAt }.prefix(Self.recentDone)
        return (here.filter { !$0.state.ended } + done).sorted { ($0.askedAt, $0.id) < ($1.askedAt, $1.id) }
    }

    // MARK: What the ids and facts prove

    /// Remembers the messages a piece sent and got, puts this chat on the tasks they carry, closes what came back, and
    /// moves the tasks whose pull request or release a step finished. Twice for a piece (before and after the model): each
    /// part does nothing the second time.
    func settle(_ piece: inout TaskPiece, _ sid: String) {
        noteMail(piece.lines, sid)
        for n in piece.lines.indices {
            let l = piece.lines[n]
            if l.who == .mail { piece.lines[n].task = answered(l, sid) ?? l.refs.messages.lazy.compactMap { self.mail[$0]?.task }.first }
            if let link = l.link, link.final {
                for t in listed(sid) { if let i = t.links.firstIndex(where: { $0.url == link.url }) { land(t.id, i, link.state, at: l.at, chat: sid, item: l.item) } }
            }
        }
    }

    func noteMail(_ lines: [TaskLine], _ sid: String) {
        for l in lines {
            if let h = l.handoff, let m = h.message { mail[m, default: TaskMail(at: l.at)].from = sid }
            guard l.who == .mail else { continue }
            for m in l.refs.messages {
                mail[m, default: TaskMail(at: l.at)].to = sid
                if let from = l.refs.sids.first, mail[m]?.from == nil { mail[m]?.from = from }
                guard let t = mail[m]?.task, var task = tasks[t], !task.chats.contains(where: { $0.id == sid }) else { continue }
                // The message reached this chat: it takes the message's place on the task.
                if let i = task.chats.firstIndex(where: { $0.id == m }) { task.chats[i].id = sid; fill(&task.chats[i]) }
                else { task.chats.append(chat(sid, .consulted)) }
                tasks[t] = task
                save([t])
            }
        }
    }

    /// The task this mail answers for this chat: its sender (or its Dispatch) was asked something for it. A worker's own
    /// question or note leaves it waiting; its report closes it, and says when it failed.
    func answered(_ l: TaskLine, _ sid: String) -> String? {
        var hit: String?, sure = false
        let senders = l.refs.sids.union(l.refs.messages.compactMap { mail[$0]?.from }).subtracting([sid])
        for var t in tasks.values.sorted(by: { $0.askedAt < $1.askedAt }) where !t.discarded && t.chats.contains(where: { $0.id == sid }) {
            for i in t.chats.indices where t.chats[i].id != sid {
                let c = t.chats[i], byDispatch = c.dispatch.map(l.refs.dispatches.contains) ?? false
                guard byDispatch || senders.contains(c.id) else { continue }
                let awaited = byDispatch || c.waiting.map { l.at >= $0 } ?? false
                if hit == nil || (awaited && !sure) { hit = t.id; sure = awaited }
                // Now its chat is known, not only its Dispatch.
                if byDispatch, c.id == c.dispatch, let s = senders.first, !t.chats.contains(where: { $0.id == s }) { t.chats[i].id = s; fill(&t.chats[i]) }
                if let since = c.waiting, l.at >= since, c.dispatch == nil || l.mailType == "worker_done" {
                    t.chats[i].waiting = nil
                    t.touchedAt = max(t.touchedAt, l.at)
                    let what = c.dispatch.map(l.refs.failed.contains) == true ? "failed" : "answered"
                    t.history.append(TaskEvent(at: l.at, by: "mail", what: what, text: t.chats[i].title.isEmpty ? l.from : t.chats[i].title, chat: sid, item: l.item))
                }
                if t != tasks[t.id] { tasks[t.id] = t; save([t.id]) }
            }
        }
        return hit
    }

    func chat(_ sid: String, _ role: TaskRole) -> TaskChat {
        var c = TaskChat(id: sid, role: role)
        fill(&c)
        return c
    }

    /// The work of task `t` went to another chat.
    func hand(_ t: inout LedgerTask, _ h: TaskHandoff, _ l: TaskLine, _ sid: String) {
        let id = h.sid ?? h.message.flatMap { mail[$0]?.to } ?? h.dispatch ?? h.message ?? ""
        guard !id.isEmpty, id != sid else { return }
        if let m = h.message { mail[m, default: TaskMail(at: l.at)].task = t.id }
        guard let i = t.chats.firstIndex(where: { $0.id == id || (h.dispatch != nil && $0.dispatch == h.dispatch) }) else {
            var c = chat(id, h.role == "works" ? .works : .consulted)
            if c.title.isEmpty { c.title = h.name }
            c.dispatch = h.dispatch
            c.asker = h.dispatch == nil ? nil : sid
            c.waiting = h.asks ? l.at : nil
            t.chats.append(c)
            t.history.append(TaskEvent(at: l.at, by: "fact", what: "handoff", text: c.title, chat: sid, item: l.item))
            return
        }
        // Asked again: awaited again, unless its answer to this very message was already read.
        guard h.asks, !t.history.contains(where: { $0.item == l.item && $0.what == "handoff" }) else { return }
        t.chats[i].waiting = l.at
        if h.role == "works", t.chats[i].role == .consulted { t.chats[i].role = .works }
        t.history.append(TaskEvent(at: l.at, by: "fact", what: "handoff", text: t.chats[i].title, chat: sid, item: l.item))
    }

    /// Link `i` of a task was merged, closed or published at `at`: its step, then the task, are done by it, unless the
    /// person or a later message already said otherwise.
    func land(_ id: String, _ i: Int, _ state: String, at: Int64, chat: String? = nil, item: String? = nil) {
        guard var t = tasks[id], t.links.indices.contains(i), t.links[i].state != state else { return }
        t.links[i].state = state
        let l = t.links[i]
        guard l.landed else { tasks[id] = t; return save([id]) }
        t.history.append(TaskEvent(at: at, by: "fact", what: l.kind == "pr" ? "merged" : "released", text: l.proof, chat: chat, item: item))
        // He gave it up: the merge is on record, and moves nothing.
        guard t.state != .dropped else { t.touchedAt = max(t.touchedAt, at); tasks[id] = t; return save([id]) }
        // A merge proves a step better than the words that already marked it.
        if let s = l.step, t.steps.indices.contains(s - 1), t.steps[s - 1].done, t.steps[s - 1].personAt == nil { t.steps[s - 1].proof = l.proof }
        if let s = l.step, t.steps.indices.contains(s - 1), !t.steps[s - 1].done, at > t.steps[s - 1].personAt ?? .min {
            t.steps[s - 1].done = true; t.steps[s - 1].proof = l.proof; t.steps[s - 1].at = at
            t.history.append(TaskEvent(at: at, by: "fact", what: "step", step: t.steps[s - 1].title, text: l.proof, chat: chat, item: item))
        }
        // A release of the whole task, not of one step, carries what is left of it.
        if l.kind == "release", l.step == nil, at > t.stateAt, t.links.allSatisfy(\.final) {
            for n in t.steps.indices where !t.steps[n].done && at > t.steps[n].personAt ?? .min {
                t.steps[n].done = true; t.steps[n].proof = l.proof; t.steps[n].at = at
                t.history.append(TaskEvent(at: at, by: "fact", what: "step", step: t.steps[n].title, text: l.proof, chat: chat, item: item))
            }
        }
        if t.state != .done, at > t.stateAt, t.links.allSatisfy(\.final), t.steps.allSatisfy(\.done),
           t.links.allSatisfy({ $0.step ?? 0 <= t.steps.count }) { // a step the list lacks: more is left than it says
            t.status = "" // it said what was missing
            move(&t, .done, TaskEvent(at: at, by: "fact", what: "state", text: l.proof, chat: chat, item: item))
        }
        t.touchedAt = max(t.touchedAt, at)
        tasks[id] = t
        save([id])
    }

    func move(_ t: inout LedgerTask, _ s: TaskState, _ e: TaskEvent) {
        t.state = s
        t.stateAt = e.at
        if s != .you { t.expects = "" }
        var e = e
        e.state = s
        t.history.append(e)
    }

    /// What GitHub says now of the open tasks' links.
    func factsChanged() {
        guard on else { return }
        for t in tasks.values where !t.discarded && !t.state.ended {
            for (i, l) in t.links.enumerated() where !l.final {
                guard let s = l.pr.flatMap({ engine.inputs.prs.status($0) }) else { continue }
                // Checks that started or ended; a merge says so itself.
                let running = s.ci == .pending
                if running != (l.running ?? false), s.state.rawValue == "open" || s.state.rawValue == "draft" {
                    tasks[t.id]?.links[i].running = running
                    tasks[t.id]?.factAt = clock()
                    save([t.id])
                }
                if s.state.rawValue != l.state { land(t.id, i, s.state.rawValue, at: s.mergedAt ?? clock()) }
            }
        }
    }

    /// The pull requests the engine should ask GitHub about for the ledger.
    var prRefs: [PrRef] {
        guard on else { return [] }
        return tasks.values.filter { !$0.discarded && !$0.state.ended }.flatMap { $0.links.filter { !$0.final }.compactMap(\.pr) }
    }

    /// The repositories with an awaited release, each asked every 5 minutes.
    func releaseRepos() -> [String] {
        guard on else { return [] }
        let now = clock()
        let repos = Set(tasks.values.filter { !$0.discarded && !$0.state.ended }.flatMap { $0.links.filter { $0.state == "pending" }.map(\.repo) })
        let due = repos.filter { now - (releasesAt[$0] ?? 0) >= 5 * 60_000 }
        for r in due { releasesAt[r] = now }
        return due.sorted()
    }

    /// The releases of `repo`: `v1.2.0` is also out as `app-v1.2.0`.
    func released(_ repo: String, _ releases: [GitHubRelease]) {
        for t in tasks.values where !t.discarded && !t.state.ended {
            for (i, l) in t.links.enumerated() where l.state == "pending" && l.repo == repo {
                let v = l.ref.hasPrefix("v") ? String(l.ref.dropFirst()) : l.ref
                guard let r = releases.first(where: { $0.tag == l.ref || $0.tag == v || $0.tag == "v\(v)" || $0.tag.hasSuffix("-v\(v)") }) else { continue }
                tasks[t.id]?.links[i].url = r.url
                land(t.id, i, "published", at: r.at)
            }
        }
    }

    // MARK: The model's changes

    /// Applies the answer: each change names a line of the piece as its evidence, or it is dropped.
    func apply(_ a: TaskAnswer, _ piece: TaskPiece, _ sid: String, _ known: [String: String]) {
        var labels = known, part: [String: Int] = [:], dropped = 0, touched: [String] = [], handed: Set<String> = [], about: [String: Set<String>] = [:], given: [String: Int] = [:]
        let offers = chats[sid]?.offers ?? []
        let lines = Dictionary(piece.lines.map { ($0.id, $0) }) { a, _ in a }
        let words = piece.lines.map(\.text).joined(separator: "\n")
        for var c in a.changes.prefix(40) {
            // A comment was read when it was written: only what came after it moves the task.
            guard var l = lines[c.evidence], l.comment.flatMap(find) == nil else { dropped += 1; continue }
            // Work delivered that still needs something only the person can do is theirs, not finished.
            if c.state == .done, l.who != .person, !c.expects.isEmpty { c.state = .you }
            // A report of failure finishes nothing.
            if c.state == .done, !l.refs.failed.isEmpty { c.state = nil }
            let new = labels[c.task] == nil
            if labels[c.task] == nil {
                guard c.task.hasPrefix("new"), piece.only.isEmpty else { dropped += 1; continue }
                if let s = step(c, l, sid) { labels[c.task] = s.task; part[c.task] = s.n }
                else if let id = open(c, Self.asked(c, l, piece), sid, expects: a.changes.last { $0.task == c.task && $0.state == .you }?.expects ?? "") { labels[c.task] = id } else { dropped += 1; continue }
            }
            // A step the model took for a task: what finishes it finishes the step.
            if let n = part[c.task] {
                c.steps = c.state == .done ? [.init(n: n, done: true)] : []
                c.links = c.links.map { .init(ref: $0.ref, step: n) }
                if c.state != .you, c.state != .doing { c.state = nil } // one step put off does not park the plan
            }
            guard let id = labels[c.task].map({ joined[$0] ?? $0 }), var t = tasks[id], !t.discarded else { dropped += 1; continue }
            about[id, default: []].insert(l.id)
            if part[c.task] == nil {
                sequence(&c, l, t, piece, new: new, offers: offers)
                let line = c.plan && l.who == .person ? Self.answer(to: l, in: piece)?.id : l.id
                if t.steps.isEmpty, !c.steps.isEmpty { given[id] = piece.lines.firstIndex { $0.id == line } }
            }
            // A plan just written: its phases are still to do, and it waits for the person's word.
            if c.plan, c.steps.count > 1 {
                for i in c.steps.indices { c.steps[i].done = false }
                if c.state == .done { c.state = .you }
            }
            // The line that asked for it can't show it finished or waiting: the turn's answer does.
            if c.state == .done || c.state == .you, l.who != .fact, t.history.first?.item == l.item, let answer = Self.answer(to: l, in: piece) { l = answer }
            // Only he gives a task up, never in the line that asked for it, and only he takes it back.
            if c.state == .dropped, l.who != .person || t.history.first?.item == l.item { c.state = nil }
            guard t.state != .dropped || l.who == .person else { dropped += 1; continue }
            let quote = Self.quote(c.quote, l.text), by = l.who == .fact ? "fact" : l.who.rawValue
            // One step is the task itself.
            let lone = t.steps.isEmpty && c.steps.filter { $0.n == 0 }.count == 1
            for ref in c.links.prefix(6) {
                guard let written = TaskText.first(#"https://\S+|#\d+|\bv?\d+\.\d+[\w.+-]*"#, ref.ref), words.contains(written),
                      var link = TaskLink(ref: written, repo: places[sid]?.repo) else { continue }
                if let fact = piece.lines.last(where: { $0.link?.url == link.url })?.link, !fact.landed { link.state = fact.state }
                link.step = ref.step > 0 && !lone ? ref.step : nil
                // The part of the plan its sentence names, when the model does not say.
                if link.step == nil, !t.steps.isEmpty, let said = TaskSteps.clauses(l.text).first(where: { $0.contains(written) }) {
                    let s = TaskSteps.says(said, title: t.title, steps: t.steps.map(\.title)), named = s.over.union(s.ahead)
                    if !s.all, named.count < t.steps.count { link.step = named.max().map { $0 + 1 } }
                }
                if let i = t.links.firstIndex(where: { $0.url == link.url }) { t.links[i].step = t.links[i].step ?? link.step } else { t.links.append(link) }
            }
            // A request for a plan takes the name of the work once its phases are known, unless the person named it.
            let name = c.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.steps.isEmpty, c.steps.count > 1, !name.isEmpty, name != t.title, !t.history.contains(where: { $0.by == "app" && $0.what == "renamed" }) {
                t.history.append(TaskEvent(at: l.at, by: by, what: "renamed", text: t.title, chat: sid, item: l.item))
                t.title = name
            }
            for s in lone ? [] : c.steps.prefix(30) {
                let title = s.title.trimmingCharacters(in: .whitespaces)
                var n = s.n - 1
                if s.n == 0 {
                    guard !title.isEmpty else { continue }
                    n = t.steps.firstIndex { Self.words($0.title) == Self.words(title) } ?? t.steps.count
                    if n == t.steps.count { guard n < 30 else { continue }; t.steps.append(TaskStep(title: title)) }
                }
                guard s.done, t.steps.indices.contains(n), Self.ticks(n, c, l, t) else { continue }
                tick(&t, n, TaskSteps.landed(l)?.proof ?? quote, l, sid)
            }
            // Work the model says went to another chat is awaited, even sent as a plain note.
            for m in c.handoffs { if var h = lines[m]?.handoff, let line = lines[m], handed.insert(m).inserted { h.asks = !h.reply; hand(&t, h, line, sid) } }
            if c.state == .parked, l.who == .person, Self.turned(c, a.changes), t.state != .doing || Self.owed(t) { c.state = nil }
            // Proof of the whole ticks what the model left out.
            if c.state == .done, l.at >= t.stateAt, l.at > t.personAt ?? .min, l.who == .person || Self.covers(l, t) {
                for n in t.steps.indices { tick(&t, n, TaskSteps.landed(l)?.proof ?? quote, l, sid) }
            }
            // Said again: what happened before it does not end the wait.
            if c.state == .you, t.state == .you, l.at > t.personAt ?? .min { t.stateAt = max(t.stateAt, l.at) }
            if let s = c.state, s != t.state, s == .dropped ? Self.givesUp(&t, l.at) : l.at >= t.stateAt, l.at > t.personAt ?? .min, s != .done || Self.finishes(t, l) {
                move(&t, s, TaskEvent(at: l.at, by: by, what: "state", text: quote, chat: sid, item: l.item))
            }
            if l.at >= t.touchedAt {
                if t.state == .you, !c.expects.isEmpty { t.expects = c.expects }
                if !c.status.isEmpty, t.state != .dropped { t.status = c.status }
                if t.state == .you, t.expects.isEmpty { t.expects = t.status }
                t.touchedAt = l.at
            }
            // Why he gave it up, else his words.
            if c.state == .dropped, t.state == .dropped { t.status = c.status.isEmpty ? quote : c.status }
            if !t.chats.contains(where: { $0.id == sid }) { t.chats.append(chat(sid, .consulted)) }
            if let at = piece.asked(l) { t.act(at) }
            t.engineAt = max(t.engineAt ?? l.at, l.at)
            tasks[id] = t
            if !touched.contains(id) { touched.append(id) }
        }
        for id in shipped(piece, sid, about, given: given) where !touched.contains(id) { touched.append(id) }
        // Work handed over that the model left out: it is the piece's only task's, or the chat's only open one's.
        let open = listed(sid, piece).filter { !$0.state.ended }.map(\.id)
        if let only = touched.count == 1 ? touched[0] : touched.isEmpty && open.count == 1 ? open[0] : nil, var t = tasks[only] {
            // What is sent after a mail that belongs to no task here is that mail's business.
            var foreign = false
            for l in piece.lines {
                if l.who == .person || l.who == .mail { foreign = l.who == .mail && l.task == nil }
                if !foreign, let h = l.handoff, handed.insert(l.id).inserted { hand(&t, h, l, sid) }
            }
            if t != tasks[only] { tasks[only] = t; if touched.isEmpty { touched.append(only) } }
        }
        for id in touched { suggest(id) }
        if piece.only.isEmpty { chats[sid, default: TaskChatRecord()].offers = a.offers }
        compare(piece, sid, about)
        if dropped > 0 { log("tasks: \(dropped) changes left out (no evidence in the turn)") }
        save(touched)
    }

    /// The change parks a task on the very words that ask for another one: the person moved on, they did not put it aside.
    static func turned(_ c: TaskChange, _ all: [TaskChange]) -> Bool {
        let q = words(c.quote)
        return all.contains { o in
            guard o.task != c.task, o.evidence == c.evidence, o.state == .doing || o.state == .todo else { return false }
            let w = words(o.quote)
            return !q.isEmpty && !w.isEmpty && (q.isSubset(of: w) || w.isSubset(of: q))
        }
    }

    /// Whether his giving `t` up at `at` stands: unless he moved it since. What a merge or a release did meanwhile is taken back.
    static func givesUp(_ t: inout LedgerTask, _ at: Int64) -> Bool {
        guard at > t.personAt ?? .min, !t.history.contains(where: { $0.by == "person" && $0.what == "state" && $0.at > at }) else { return false }
        t.history.removeAll { $0.by == "fact" && $0.what == "state" && $0.at > at }
        return true
    }

    /// Another chat's answer or an open pull request is still due on it.
    static func owed(_ t: LedgerTask) -> Bool {
        t.chats.contains { $0.waiting != nil } || !t.links.allSatisfy { $0.final || $0.state == "pending" }
    }

    /// The chat ended its turn, so a plan it was doing and did not mention stands still: when the person sent it to another
    /// task meanwhile, steps are left and nothing is due from elsewhere, that parked it. Without steps nothing shows that
    /// work was left, so only the model's reading parks it.
    func divert(_ piece: TaskPiece, _ sid: String) -> [String] {
        let here = listed(sid)
        var out: [String] = []
        for var t in here where t.state == .doing && t.steps.contains(where: { !$0.done }) && !Self.owed(t) {
            let turned = here.filter { $0.id != t.id }.flatMap(\.history).filter { e in
                e.what == "state" && e.state == .doing && e.by == "person" && e.chat == sid && e.at > t.touchedAt && piece.lines.contains { $0.item == e.item }
            }.min { $0.at < $1.at }
            guard let turned, turned.at > t.personAt ?? .min else { continue }
            move(&t, .parked, TaskEvent(at: turned.at, by: "person", what: "state", text: turned.text, chat: sid, item: turned.item))
            t.act(turned.at)
            tasks[t.id] = t
            out.append(t.id)
        }
        return out
    }

    /// The open plan of this chat that already has this "new" task as a step.
    func step(_ c: TaskChange, _ l: TaskLine, _ sid: String) -> (task: String, n: Int)? {
        guard l.who == .person || l.who == .mail else { return nil }
        let named = TaskSteps.numbered(c.title) // "Phase 1", of the plan asked last
        if named.count == 1, let n = named.first, let t = listed(sid).last(where: { !$0.state.ended && $0.steps.indices.contains(n) && !$0.steps[n].done }) { return (t.id, n + 1) }
        for t in listed(sid) where !t.state.ended {
            if let i = t.steps.firstIndex(where: { !$0.done && Self.alike($0.title, c.title) >= 0.6 }) { return (t.id, i + 1) }
        }
        return nil
    }

    /// A new task, or the listed one it repeats; nil when the person's own line does not open it (another agent's mail never
    /// does), or the person already said it is not a task.
    func open(_ c: TaskChange, _ l: TaskLine, _ sid: String, expects: String) -> String? {
        if l.who == .mail, let t = l.task { return t }
        let title = c.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard l.who == .person || l.who == .mail, !title.isEmpty else { return nil }
        for t in tasks.values where t.chats.contains(where: { $0.id == sid }) {
            let same = t.history.first?.item == l.item, alike = Self.alike(t.title, title)
            if t.discarded { if alike >= 0.5 || (same && alike >= 0.3) { return nil } } else if alike >= 0.8 && (t.state != .done || same) { return t.id }
            else if t.state == .you, !expects.isEmpty, Self.same(t, c, expects: expects) { return t.id }
        }
        // Given up without ever being on the list: nothing to keep.
        guard l.who == .person, c.state != .dropped else { return nil }
        let s = c.state ?? .doing
        let id = "t" + String(UInt64.random(in: 0...UInt64.max), radix: 16)
        var t = LedgerTask(id: id, title: title, state: s == .done || s == .you ? .doing : s, stateAt: l.at, askedAt: l.at, touchedAt: l.at)
        t.history = [TaskEvent(at: l.at, by: l.who.rawValue, what: "state", state: t.state, text: Self.quote(c.quote, l.text), chat: sid, item: l.item)]
        t.chats = [chat(sid, .asked)]
        tasks[id] = t
        return id
    }

    /// An agent's word does not finish a task with a pull request GitHub shows open or a step left; the person's does.
    static func finishes(_ t: LedgerTask, _ l: TaskLine) -> Bool {
        l.who == .person || (t.steps.allSatisfy(\.done) && !t.links.contains { ["open", "draft"].contains($0.state) })
    }

    /// The line that opens the new task of `c`: the person's request before it, when `l` shows that work finished (or a step's
    /// pull request or release) and the model skipped the request itself. An offer is neither.
    static func asked(_ c: TaskChange, _ l: TaskLine, _ piece: TaskPiece) -> TaskLine {
        guard l.who == .agent || l.who == .fact, let i = piece.lines.firstIndex(where: { $0.id == l.id }),
              c.state == .done || c.links.contains(where: { r in piece.lines.contains { $0.link.map { $0.ref == r.ref || $0.url == r.ref } ?? false } }) else { return l }
        guard let from = piece.lines[..<i].last(where: { $0.who == .person || $0.who == .mail }) else { return l }
        if from.who == .person { return from }
        // The report of a worker started in this piece: what was asked before it started.
        guard let start = piece.lines[..<i].firstIndex(where: { $0.handoff?.dispatch.map(from.refs.dispatches.contains) ?? false }) else { return l }
        return piece.lines[..<start].last { $0.who == .person } ?? l
    }

    /// The agent's last line of the turn `l` opened.
    static func answer(to l: TaskLine, in piece: TaskPiece) -> TaskLine? {
        guard let i = piece.lines.firstIndex(where: { $0.id == l.id }) else { return nil }
        return piece.lines[(i + 1)...].prefix { $0.who == .agent || $0.who == .fact }.last { $0.who == .agent }
    }

    /// The model's quote when it is in the line, else the line's start.
    static func quote(_ q: String, _ text: String, max: Int = 160) -> String {
        let flat = { (s: String) in s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let q = flat(q).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”…. ")), t = flat(text)
        return !q.isEmpty && t.localizedCaseInsensitiveContains(q) ? q : InboxAI.clip(t, max)
    }

    nonisolated static func words(_ s: String) -> Set<String> {
        Set(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 2 || $0.first!.isNumber }.map(String.init))
    }

    /// How much two titles share, 0 to 1.
    static func alike(_ a: String, _ b: String) -> Double {
        let x = words(a), y = words(b)
        return x.isEmpty || y.isEmpty ? (a == b ? 1 : 0) : Double(x.intersection(y).count) / Double(x.union(y).count)
    }

    /// Another chat's open task of the same project with nearly the same title: maybe the same one. Never merged by itself.
    func suggest(_ id: String) {
        guard var t = tasks[id], t.suggest == nil else { return }
        let mine = Set(t.chats.map(\.id)), project = t.chats.first?.project
        t.suggest = tasks.values.filter { o in
            o.id != id && !o.discarded && !o.state.ended && !t.distinct.contains(o.id) && o.chats.first?.project == project
                && !o.chats.contains { mine.contains($0.id) } && Self.alike(o.title, t.title) >= 0.6
        }.min { $0.askedAt < $1.askedAt }?.id
        if t.suggest != nil { tasks[id] = t }
    }

    /// The workers `sid` started that still owe an answer, as the machine that runs `sid` has them: the chat of each,
    /// and the wait of one that is gone.
    func readWorkers(_ sid: String, _ machine: String) async {
        let open = tasks.values.flatMap { t in
            t.discarded || !t.chats.contains { $0.id == sid } ? [] : t.chats.compactMap { c in c.waiting == nil || c.id == sid ? nil : c.dispatch.map { (task: t.id, dispatch: $0) } }
        }
        guard !open.isEmpty, let port = await engine.chatPort(host: machine) else { return }
        workersAt[sid] = clock()
        let workers = (try? await port.chatWorkers(sid, started: open.map { ChatStart(dispatchId: $0.dispatch, runId: nil) })) ?? []
        for (task, d) in open {
            let w = workers.first { $0.dispatchId == d }
            if tasks[task]?.chats.contains(where: { $0.id == d }) == true { await name(task, d, w) }
            // The list leaves out a paired server's worker once it settled: this machine's record of it says how.
            var state = w?.state
            if w == nil { state = (try? await port.chatWorkerHome(d))??.state }
            // `completed` and `unverifiable` close nothing: the report may be on its way, or the host does not know.
            if let state, ["failed", "stopped", "abandoned"].contains(state) {
                gone(task, d, state == "failed" ? "failed" : "stopped", at: w?.settledAt, title: w.flatMap { $0.title == d ? nil : $0.title }, asked: sid)
            }
        }
    }

    /// A worker known only by its Dispatch gets its chat, and its title.
    func name(_ task: String, _ d: String, _ w: ChatWorker?) async {
        var session = w?.chatSessionId
        if session == nil {
            for host in Set(places.values.map(\.machine)).sorted() where session == nil {
                session = (try? await engine.chatPort(host: host)?.chatWorkerHome(d))??.chatSessionId
            }
        }
        guard var t = tasks[task], let i = t.chats.firstIndex(where: { $0.id == d }) else { return }
        if let session, !t.chats.contains(where: { $0.id == session }) { t.chats[i].id = session; fill(&t.chats[i]) }
        if t.chats[i].title.isEmpty, let w, w.title != d { t.chats[i].title = w.title }
        if t != tasks[task] { tasks[task] = t; save([task]) }
    }

    /// Orca says an awaited Dispatch failed or was stopped, and no report came: the wait closes. The task's state stays.
    func gone(_ id: String, _ d: String, _ what: String, at: Int64?, title: String?, asked sid: String) {
        guard var t = tasks[id], let i = t.chats.firstIndex(where: { $0.dispatch == d }), let since = t.chats[i].waiting else { return }
        let at = max(at ?? clock(), since)
        t.chats[i].waiting = nil
        t.touchedAt = max(t.touchedAt, at)
        t.history.append(TaskEvent(at: at, by: "fact", what: what, text: t.chats[i].title.isEmpty ? title ?? "" : t.chats[i].title, chat: sid))
        tasks[id] = t
        save([id])
        log("tasks: a worker \(what) with no report")
    }

    /// A worker that dies sends nothing: the chats whose Dispatches owe an answer asked for in the last 24 hours are
    /// read again, each at most once a minute (the board is read at least that often).
    func checkWorkers() {
        let now = clock()
        let due = Set(tasks.values.flatMap { t in
            t.discarded ? [] : t.chats.compactMap { c in c.dispatch != nil && c.waiting.map { now - $0 < Self.owedMs } == true ? c.asker ?? t.chats.first?.id : nil }
        })
        for sid in due.sorted() where !busy.contains(sid) && !queue.contains(sid) && now - (workersAt[sid] ?? 0) >= 55_000 {
            guard let machine = places[sid]?.machine else { continue }
            busy.insert(sid) // its turn ends wait, so a report is not read halfway through this
            Task { @MainActor [weak self] in
                await self?.readWorkers(sid, machine)
                self?.busy.remove(sid)
                self?.pump()
                self?.promptsChanged()
            }
        }
    }

    // MARK: The person's corrections

    func edit(_ id: String, _ change: (inout LedgerTask) throws -> Void) throws {
        guard var t = tasks[id], !t.discarded else { throw IntentError.notFound(L("This task is no longer in the list.")) }
        try change(&t)
        t.touchedAt = max(t.touchedAt, clock())
        t.act(t.touchedAt)
        tasks[id] = t
        save([id])
    }

    public func setState(_ id: String, _ s: TaskState, expects: String?) throws {
        try edit(id) { t in
            let now = clock()
            if s != t.state { move(&t, s, TaskEvent(at: now, by: "app", what: "state")) }
            t.stateAt = now; t.personAt = now
            if s == .you, let expects { t.expects = InboxAI.clip(expects, 400) }
        }
    }

    public func rename(_ id: String, _ title: String) throws {
        let title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !title.isEmpty else { throw IntentError.bad("title is empty.") }
        try edit(id) { t in
            guard t.title != title else { return }
            t.history.append(TaskEvent(at: clock(), by: "app", what: "renamed", text: t.title))
            t.title = InboxAI.clip(title, 200)
        }
    }

    public func setStep(_ id: String, _ n: Int, done: Bool) throws {
        try edit(id) { t in
            guard t.steps.indices.contains(n - 1) else { throw IntentError.bad("step is not in this task.") }
            let now = clock()
            t.steps[n - 1].done = done; t.steps[n - 1].proof = nil; t.steps[n - 1].at = now; t.steps[n - 1].personAt = now
            t.history.append(TaskEvent(at: now, by: "app", what: "step", state: done ? .done : .todo, step: t.steps[n - 1].title))
        }
    }

    /// "This is not a task": gone from the apps, and never opened again.
    public func discard(_ id: String) throws {
        try edit(id) { $0.discarded = true }
        for t in tasks.values where t.suggest == id { tasks[t.id]?.suggest = nil; save([t.id]) }
    }

    /// `other` joins `id`: its steps, chats, links and history; the state is that of the newest evidence.
    public func merge(_ other: String, into id: String) throws {
        guard other != id, let o = tasks[other], !o.discarded else { throw IntentError.notFound(L("This task is no longer in the list.")) }
        try edit(id) { t in
            let shift = t.steps.count
            t.steps += o.steps
            t.links += o.links.filter { l in !t.links.contains { $0.url == l.url } }.map { l in var l = l; l.step = l.step.map { $0 + shift }; return l }
            for c in o.chats {
                if let i = t.chats.firstIndex(where: { $0.id == c.id }) { t.chats[i].waiting = t.chats[i].waiting ?? c.waiting } else { t.chats.append(c) }
            }
            if o.stateAt > t.stateAt { t.state = o.state; t.stateAt = o.stateAt; t.expects = o.expects; t.status = o.status }
            t.personAt = [t.personAt, o.personAt].compactMap { $0 }.max()
            t.askedAt = min(t.askedAt, o.askedAt)
            t.touchedAt = max(t.touchedAt, o.touchedAt)
            t.history = (t.history + o.history).sorted { $0.at < $1.at } + [TaskEvent(at: clock(), by: "app", what: "joined", text: o.title)]
            t.suggest = nil
        }
        joined[other] = id
        for (k, v) in joined where v == other { joined[k] = id }
        for m in mail where m.value.task == other { mail[m.key]?.task = id }
        for t in tasks.values where t.suggest == other { tasks[t.id]?.suggest = nil; save([t.id]) }
        drop(other)
        saveChats()
        onChange()
    }

    /// The suggested merge is not one.
    public func keepApart(_ id: String) throws {
        guard let o = tasks[id]?.suggest else { return }
        try edit(id) { $0.distinct.append(o); $0.suggest = nil }
        tasks[o]?.distinct.append(id)
        save([o])
    }

    // MARK: The history

    /// The chats the person may start with: one, or those active in the last `days`.
    func historyChats(chat: String?, days: Int?) -> [String] {
        if let chat { return places.keys.filter { $0 == chat || places[$0]?.cardId == chat } }
        let since = clock() - Int64(min(max(days ?? 7, 1), 90)) * 86_400_000
        return places.filter { $0.value.seen >= since || $0.value.seen == 0 }.sorted { ($0.value.seen, $0.key) > ($1.value.seen, $1.key) }.map(\.key)
    }

    /// What of a chat's history is not read yet, in pieces; nil when it can't be read, or the person never typed in it.
    func unread(_ sid: String) async -> (messages: Int, pieces: [TaskPiece], first: TaskMark?, last: TaskMark?)? {
        guard let p = places[sid], let port = await engine.chatPort(host: p.machine), port.supports(ChatCapability.structured) else { return nil }
        let rec = chats[sid]
        if rec?.built == true { return (0, [], nil, nil) }
        guard let got = await Self.fetch(port, sid, after: nil, all: true), got.items.contains(where: TaskText.typed) else { return nil }
        // Up to what was read turn by turn, else to where the ledger found the chat, else to its last finished turn.
        var end = got.items.count
        if let f = rec?.from ?? nil { end = got.items.firstIndex { f.reachedBy($0, epoch: got.epoch) } ?? end }
        else if let m = rec?.mark { end = got.items.firstIndex { m.isBefore($0, epoch: got.epoch) } ?? end }
        else if got.working { end = Self.lastTurn(got.items) }
        let start = rec?.back.flatMap { b in got.items.firstIndex { b.isBefore($0, epoch: got.epoch) } ?? got.items.count } ?? 0
        guard start < end else { return (0, [], nil, nil) }
        let items = await Self.whole(port, sid, Array(got.items[start..<end]))
        let before = TaskText.lines(Array(got.items[..<start]), epoch: got.epoch, repo: p.repo).last { $0.who == .agent }
        let last = TaskMark(items[items.count - 1], epoch: got.epoch)
        return (items.filter { $0.kind == "message" && !$0.sub && $0.role != "reasoning" }.count,
                TaskText.pieces(TaskText.lines(items, epoch: got.epoch, repo: p.repo), before: before, end: last), TaskMark(items[0], epoch: got.epoch), last)
    }

    /// How much there is to read, before it starts. Asks no model.
    public func planHistory(chat: String?, days: Int?) async -> [TaskHistoryPlan] {
        var out: [TaskHistoryPlan] = []
        for sid in historyChats(chat: chat, days: days) {
            guard let u = await unread(sid), !u.pieces.isEmpty else { continue }
            out.append(TaskHistoryPlan(chat: sid, title: places[sid]?.title ?? "", messages: u.messages, pieces: u.pieces.count, usd: TaskText.estimate(u.pieces, model: model)))
        }
        return out
    }

    /// Reads the chats' histories in order, each from its start, in pieces that carry the list forward.
    public func startHistory(_ sids: [String]) throws {
        guard on else { throw IntentError("unavailable", L("Turn Tasks on first.")) }
        guard reader != nil else { throw IntentError("unavailable", L("Missing on the computer: %@", "ANTHROPIC_API_KEY")) }
        let limit = String(format: "US$%.2f", inbox.monthlyLimit ?? 0)
        guard !offByLimit else { throw IntentError("limit", L("Off: monthly limit of %@ reached", limit)) }
        guard history?.running != true else { throw IntentError("busy", L("A history is already being read.")) }
        let sids = sids.filter { places[$0] != nil }
        guard !sids.isEmpty else { throw IntentError.notFound(L("This chat is no longer on the board.")) }
        history = TaskHistory(chats: sids.count, pieces: 0)
        log("tasks: reading the history of \(sids.count) chats")
        onChange()
        historyRun = Task { @MainActor [weak self] in
            let why = await self?.readHistory(sids)
            self?.history?.running = false
            self?.history?.ended = why
            log("tasks: history \(why ?? "read")")
            self?.onChange()
            self?.pump()
        }
    }

    /// What was read stays; started again, it goes on from there.
    public func stopHistory() { historyRun?.cancel() }

    func readHistory(_ sids: [String]) async -> String? {
        for sid in sids {
            // One reader per chat: its turn ends wait meanwhile.
            while busy.contains(sid) { try? await Task.sleep(nanoseconds: 50_000_000); if Task.isCancelled { return "stopped" } }
            busy.insert(sid)
            let why = await readHistory(sid)
            busy.remove(sid)
            if let why { return why }
        }
        return nil
    }

    func readHistory(_ sid: String) async -> String? {
        guard let u = await unread(sid) else { return Task.isCancelled ? "stopped" : nil }
        history?.pieces += u.pieces.count
        onChange()
        // Never read turn by turn: what comes after this is.
        if chats[sid] == nil, let last = u.last { chats[sid] = TaskChatRecord(seen: places[sid]?.seen ?? 0, mark: last) }
        let offers = chats[sid]?.offers ?? [], live = chats[sid]?.from != nil
        if live { chats[sid]?.offers = [] }
        chats[sid]?.followed = true
        for piece in u.pieces {
            let why = Task.isCancelled ? "stopped" : await read(piece, sid)
            if let why { saveChats(); return Task.isCancelled || !on ? "stopped" : why }
            chats[sid]?.back = piece.end
            history?.done += 1
            saveChats()
            onChange()
        }
        // Turns read since know better what is still offered.
        if live { chats[sid]?.offers = offers }
        chats[sid]?.built = true
        saveChats()
        await readWorkers(sid, places[sid]?.machine ?? "")
        if engine.opts.pullRequests { await engine.refreshPullRequests() }
        factsChanged()
        return nil
    }
}

extension Engine {
    /// The releases the ledger waits for (with the pull requests' own check).
    func refreshReleases(_ gh: GitHubClient) async {
        for repo in ledger?.releaseRepos() ?? [] {
            let p = repo.split(separator: "/").map(String.init)
            guard p.count == 2, let r = await Task.detached(operation: { gh.releases(owner: p[0], name: p[1]) }).value else { continue }
            ledger?.released(repo, r)
        }
    }
}
