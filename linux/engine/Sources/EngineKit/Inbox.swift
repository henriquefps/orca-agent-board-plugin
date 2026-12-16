import AgentBoardCore
import Foundation
import OrcaLink

// `--serve`: the phone's Inbox (docs/inbox.md). One row per conversation (machine + session) holding its turn ends,
// newest first. Turn ends come from the board's snapshots (every machine, every read); the message's whole text is
// read from the chat over OrcaLink when the machine is connected (else the board's preview stays). A row is kept in
// `~/.config/agent-board/inbox/` (0700), one 0600 file per row, written atomically. Logs never carry message text.

/// What a turn end asks of the person. Without AI only `question`, `blocked` and `finished`; `decision`, `plan` and
/// `action` (the person has to do something themselves) come from the AI analysis (InboxAI.swift).
public enum InboxState: String, Codable, Sendable { case decision, plan, question, action, blocked, finished }

public struct InboxTurn: Codable, Equatable, Sendable {
    /// Unique in its row (a hash of what the board showed).
    public var id: String
    public var text: String
    /// When the turn ended (the host's clock, ms).
    public var at: Int64
    public var state: InboxState
    public var answeredAt: Int64?
    /// The chat item of the message, once read from the chat (the phone opens the chat at it).
    public var itemId: String?
    /// The text is the whole message read from the chat, not the board's preview.
    public var whole = false
    /// The turn ended on a prompt (an approval or a question): leaving it answers it.
    public var onPrompt = false
    /// A short hash of the conversation's last prompt and of the board's preview when the turn ended.
    public var prompt: String?
    public var preview: String?
    /// The AI analysis's summary of a long message: what the conversation is about and what it needs now.
    public var summary: String?
    /// The AI analysis says a plain "go ahead" answers it (the phone offers that button while it waits).
    public var goAhead: Bool?
    /// It waits on the person: every state but finished, with or without AI (one rule decides the group).
    public var waiting: Bool { state != .finished }
}

public struct InboxRow: Codable, Equatable, Sendable {
    /// `<machine>|<session>`.
    public var key: String
    /// The board's card (`#chat=<cardId>`).
    public var cardId: String
    public var title: String
    public var project: String
    public var workspace: String
    public var branch: String
    public var machine: String
    /// The profile member key (`profileMemberKey`): the profile picker filters on it.
    public var member: String
    public var archivedAt: Int64?
    /// Last change (ms): a row untouched for 30 days is dropped.
    public var touchedAt: Int64
    /// Newest first, at most `Inbox.maxTurns`.
    public var turns: [InboxTurn]
    /// What the board last showed of the conversation (its turn end's time and state): a change is a new turn end.
    public var seen = ""
}

/// Without AI: the state from what Orca says. A prompt (approval or question) is a question; a failed, interrupted or
/// blocked turn is blocked; both wait on the person. The AI analysis refines it later (`decideTurn`).
public func classifyTurn(_ a: BoardAgent) -> InboxState {
    if a.state == .waiting { return .question }
    if a.state == .blocked || isFailed(a) { return .blocked }
    return .finished
}

/// The conversations the inbox follows: the default branch's (main checkouts, `main`/`master`), the floating
/// workspace's and the bots'; every workspace with All branches.
public func inboxScope(_ w: BoardWorkspace, allBranches: Bool) -> Bool {
    allBranches || w.isMain || w.floating || w.isBot || ["main", "master"].contains(w.branch)
}

/// Orca's mail as the agent reads it: a prompt that starts with it was sent by another agent, not the person.
func isAgentMail(_ s: String?) -> Bool { s?.hasPrefix("──── From: ") == true }

/// FNV-1a, hex: a short stable name (file names, prompt and preview signatures). Not a secret.
func inboxHash(_ s: String) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return String(h, radix: 16)
}

/// The rows on disk: one file per row, the settings beside them.
public struct InboxStore: Sendable {
    public var dir: String
    public init(dir: String) { self.dir = dir }

    func file(_ key: String) -> String { "\(dir)/\(inboxHash(key)).json" }

    public func load() -> (rows: [InboxRow], settings: [String: Any]) {
        let fm = FileManager.default
        var rows: [InboxRow] = []
        for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".json") && name != "settings.json" {
            if let d = fm.contents(atPath: "\(dir)/\(name)"), let r = try? JSONDecoder().decode(InboxRow.self, from: d) { rows.append(r) }
        }
        let s = fm.contents(atPath: "\(dir)/settings.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return (rows, s ?? [:])
    }

    public func save(_ row: InboxRow) {
        guard let d = try? JSONEncoder().encode(row) else { return }
        write(d, to: file(row.key))
    }

    public func remove(_ key: String) { unlink(file(key)) }

    /// `allBranches`, `ai` (the AI analysis switch), today's counts (`day`, `analysed`, `failed`) and the monthly limit
    /// (`limit` in USD; `limitOff`, the month it turned AI off; `limitOverride`, the month it was turned back on past it).
    public func saveSettings(_ s: [String: Any]) {
        write((try? JSONSerialization.data(withJSONObject: s, options: [.sortedKeys])) ?? Data(), to: "\(dir)/settings.json")
    }

    /// Atomically, mode 0600, in a 0700 folder.
    func write(_ data: Data, to path: String) {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(dir, 0o700)
        let tmp = "\(dir)/.inbox.\(getpid()).\(UInt32.random(in: 0...UInt32.max)).tmp"
        guard fm.createFile(atPath: tmp, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        chmod(tmp, 0o600)
        if rename(tmp, path) != 0 { unlink(tmp) }
    }
}

/// What one snapshot gave the notifications: a note per row that entered Waiting on you.
public struct InboxObservation: Sendable {
    public var notes: [PushNote] = []
}

/// The inbox: the rows, what changes them, and the turn ends' notes.
@MainActor
public final class Inbox {
    public static let maxTurns = 20
    static let maxText = 32_000
    static let keepMs: Int64 = 30 * 86_400_000
    /// A turn end older than this when first seen (a machine coming back, the first read) does not notify.
    static let notifyWithinMs: Int64 = 10 * 60_000

    public private(set) var rows: [String: InboxRow] = [:]
    public private(set) var allBranches = false
    let store: InboxStore?
    var baseline = false
    /// A row changed (the phones get it).
    public var onChange: () -> Void = {}
    /// Reads the whole message of the conversation's newest reply from its chat: its text and item id, or nil.
    public var readWhole: ((_ machine: String, _ sessionId: String) async -> (text: String, itemId: String)?)?

    /// The AI analysis (InboxAI.swift): the models its keys allow (nil without a key), the keys missing, the switch
    /// (Settings › Inbox › AI analysis, on by default) and today's analyses and failed calls.
    public var classifier: InboxClassifier?
    public var summarizer: InboxSummarizer?
    public var missingKeys: [String] = []
    public private(set) var aiSetting = true
    var today = (day: "", analysed: 0, failed: 0)
    /// Off, or no key at all: nothing is sent to either model.
    public var aiOn: Bool { aiSetting && (classifier != nil || summarizer != nil) }
    /// What each call spent (InboxCosts.swift), and the optional monthly limit in USD: reached, AI analysis turns off.
    public var costs: InboxCosts
    public private(set) var monthlyLimit: Double?
    /// The month (`yyyy-MM`) the limit turned AI analysis off, and the one it was turned back on by hand past it.
    var limitOff: String?
    var limitOverride: String?
    var aiQueue: [@MainActor () async -> Void] = []
    /// Analyses running (tests wait on it with the queue).
    public private(set) var aiRunning = 0
    /// A turn end the analysis moved into Waiting on you (the notifications send it).
    public var onNote: (PushNote) -> Void = { _ in }
    /// Each row's chats group (`pushGroup`), from the last snapshot, for those notes.
    var groups: [String: PushGroup] = [:]
    /// The time (tests set it).
    var clock: () -> Int64 = { Engine.clock }

    /// `store` nil keeps the rows in memory only (demo data).
    public init(store: InboxStore?, rows: [InboxRow] = []) {
        self.store = store
        costs = InboxCosts(dir: store.map { "\($0.dir)/costs" }, now: Engine.clock)
        if let store {
            let l = store.load()
            self.rows = Dictionary(l.rows.map { ($0.key, $0) }) { a, _ in a }
            allBranches = l.settings["allBranches"] as? Bool ?? false
            aiSetting = l.settings["ai"] as? Bool ?? true
            today = (l.settings["day"] as? String ?? "", l.settings["analysed"] as? Int ?? 0, l.settings["failed"] as? Int ?? 0)
            monthlyLimit = (l.settings["limit"] as? NSNumber)?.doubleValue
            limitOff = l.settings["limitOff"] as? String
            limitOverride = l.settings["limitOverride"] as? String
        }
        for r in rows { self.rows[r.key] = r }
    }

    static func key(_ w: BoardWorkspace, _ a: BoardAgent) -> String { "\(w.host)|\(a.orcaSessionId ?? a.paneKey ?? a.id)" }
    /// The project's name; a bot's name for its home chats.
    static func project(_ w: BoardWorkspace, _ snap: BoardSnapshot) -> String {
        w.bot ?? (w.floating ? L("Floating workspace") : snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo)
    }

    /// A new snapshot: answered turns, new turn ends (the notes for those that wait on the person), old rows dropped.
    @discardableResult
    public func observe(_ snap: BoardSnapshot, now: Int64) -> InboxObservation {
        var out = InboxObservation()
        var changed: Set<String> = []
        for w in snap.workspaces where w.staleSince == nil && inboxScope(w, allBranches: allBranches) {
            for a in w.agents {
                let key = Self.key(w, a)
                groups[key] = pushGroup(w)
                let had = rows[key]
                var row = had ?? InboxRow(key: key, cardId: a.id, title: "", project: "", workspace: "", branch: "", machine: w.host,
                                          member: "", touchedAt: now, turns: [])
                row.cardId = a.id
                row.title = a.title ?? a.prompt.map { pushShorten($0, 80) } ?? L("(untitled)")
                row.project = Self.project(w, snap)
                row.workspace = w.name; row.branch = w.branch; row.member = profileMemberKey(w)
                if answer(&row, a, now: now) { row.touchedAt = now }
                if a.state != .working, let turn = turnEnd(&row, a, now: now) {
                    row.turns.insert(turn, at: 0)
                    if row.turns.count > Self.maxTurns { row.turns.removeLast(row.turns.count - Self.maxTurns) }
                    row.archivedAt = nil
                    row.touchedAt = now
                    if baseline, turn.waiting, now - turn.at < Self.notifyWithinMs { out.notes.append(note(row, turn, group: pushGroup(w))) }
                    // Analysed once the whole text is known: only turn ends seen after the first read, while it's on. The
                    // person's last prompt goes along in memory only (Haiku's context), never into the store.
                    let ask = baseline && aiOn ? String((a.prompt ?? "").prefix(InboxAI.promptChars)) : nil
                    if readWhole != nil, let sid = structuredSessionId(a) { fetchWhole(key, turnId: turn.id, machine: w.host, sessionId: sid, analyse: ask) }
                    else if let ask { analyse(key, turnId: turn.id, prompt: ask) }
                }
                guard had != nil || !row.turns.isEmpty, had != row else { continue }
                rows[key] = row
                changed.insert(key)
            }
        }
        for (k, r) in rows where now - r.touchedAt > Self.keepMs { rows[k] = nil; store?.remove(k); changed.insert(k) }
        baseline = true
        checkLimit()
        save(changed)
        return out
    }

    /// The conversation's turn end now, when the board shows a new one (its time or state changed, and its text or
    /// state differ from the newest kept).
    func turnEnd(_ row: inout InboxRow, _ a: BoardAgent, now: Int64) -> InboxTurn? {
        let seen = "\(a.updatedAt)|\(a.state.rawValue)|\(a.outcome ?? "")|\(a.interrupted)"
        guard row.seen != seen else { return nil }
        row.seen = seen
        let text = a.last ?? ""
        guard now - a.updatedAt < Self.keepMs, !text.isEmpty || isWaiting(a) else { return nil }
        let state = classifyTurn(a)
        let preview = inboxHash(text)
        if let top = row.turns.first, top.preview == preview, top.state == state { return nil }
        return InboxTurn(id: inboxHash(seen), text: text, at: a.updatedAt, state: state,
                         onPrompt: isWaiting(a), prompt: a.prompt.map(inboxHash), preview: preview)
    }

    /// Marks the turns a newer message of the person's answers: leaving a prompt answers it; else a new prompt that is
    /// not another agent's mail (or, without prompts on the board, a new turn). True when something changed.
    func answer(_ row: inout InboxRow, _ a: BoardAgent, now: Int64) -> Bool {
        guard let top = row.turns.first, top.answeredAt == nil else { return false }
        guard a.state == .working || a.updatedAt > top.at else { return false }
        let p = a.prompt.map(inboxHash)
        let answered: Bool
        if top.onPrompt { answered = !isWaiting(a) }
        else if p == nil && top.prompt == nil { answered = a.state == .working }
        else { answered = p != top.prompt && !isAgentMail(a.prompt) }
        guard answered else { return false }
        markAnswered(&row, now: now)
        return true
    }

    func markAnswered(_ row: inout InboxRow, now: Int64) {
        for i in row.turns.indices where row.turns[i].answeredAt == nil { row.turns[i].answeredAt = now }
    }

    /// The person sent the conversation a message from the phone or the board.
    public func sent(cardId: String, now: Int64) {
        guard var row = rows.values.first(where: { $0.cardId == cardId }), row.turns.contains(where: { $0.answeredAt == nil }) else { return }
        markAnswered(&row, now: now)
        row.touchedAt = now
        rows[row.key] = row
        save([row.key])
    }

    public func archive(_ key: String, on: Bool, now: Int64) -> Bool {
        guard var row = rows[key] else { return false }
        row.archivedAt = on ? now : nil
        row.touchedAt = now
        rows[key] = row
        save([key])
        return true
    }

    public func setAllBranches(_ on: Bool) {
        guard on != allBranches else { return }
        allBranches = on
        saveSettings()
        log("inbox: \(on ? "every branch" : "the default branch only")")
        onChange()
    }

    /// Settings › Inbox › AI analysis. Off: nothing more is sent, not even what is queued. On: the next turn ends; past
    /// the monthly limit, it stays on until the next month or a new limit.
    public func setAI(_ on: Bool) {
        guard on != aiSetting else { return }
        aiSetting = on
        limitOff = nil
        let month = InboxCosts.month(clock())
        if on, let limit = monthlyLimit, monthSpend >= limit { limitOverride = month }
        saveSettings()
        log("inbox: AI analysis \(on ? "on" : "off")")
        onChange()
    }

    /// AI costs › Monthly limit (USD; nil: none). A new limit ends a turn-on past the old one, and lifts an off it no
    /// longer reaches.
    public func setLimit(_ usd: Double?) {
        let usd = usd.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        guard usd != monthlyLimit else { return }
        monthlyLimit = usd
        limitOverride = nil
        if limitOff != nil, usd.map({ monthSpend < $0 }) ?? true { limitOff = nil; aiSetting = true }
        saveSettings()
        log("inbox: monthly limit " + (usd.map { String(format: "US$%.2f", $0) } ?? "none"))
        checkLimit()
        onChange()
    }

    /// This month's known spend.
    public var monthSpend: Double { costs.total(from: InboxCosts.monthStart(clock(), back: 0)).usd }

    /// Turns AI analysis off when this month's spend reaches the limit (unless it was turned back on past it this
    /// month), and back on when a new month starts after the limit turned it off.
    func checkLimit() {
        let month = InboxCosts.month(clock())
        if let off = limitOff, off != month {
            limitOff = nil; aiSetting = true
            saveSettings(); log("inbox: AI analysis on, a new month"); onChange()
        }
        guard let limit = monthlyLimit, aiSetting, limitOverride != month, monthSpend >= limit else { return }
        aiSetting = false
        limitOff = month
        saveSettings()
        log("inbox: AI analysis off, monthly limit reached")
        onChange()
    }

    /// The AI analysis was turned off by the monthly limit (Settings says so on the switch).
    public var offByLimit: Bool { !aiSetting && limitOff != nil }

    func saveSettings() {
        var s: [String: Any] = ["allBranches": allBranches, "ai": aiSetting, "day": today.day, "analysed": today.analysed, "failed": today.failed]
        s["limit"] = monthlyLimit; s["limitOff"] = limitOff; s["limitOverride"] = limitOverride
        store?.saveSettings(s)
    }

    func save(_ keys: Set<String>) {
        guard !keys.isEmpty else { return }
        for k in keys { if let r = rows[k] { store?.save(r) } }
        onChange()
    }

    func note(_ row: InboxRow, _ turn: InboxTurn, group: PushGroup) -> PushNote {
        let what = turn.state == .blocked ? L("blocked: needs you") : L("needs you")
        var body = "\(what) · \(row.project) · \(row.machine)"
        let m = pushShorten(turn.text)
        if !m.isEmpty { body += "\n" + m }
        return PushNote(cardId: row.cardId, kind: .needsYou, title: pushShorten(row.title, 80), body: body, group: group,
                        member: row.member, inbox: row.key)
    }

    /// The message's whole text from the chat, in place of the board's preview (when the machine is on OrcaLink); then
    /// the analysis (`analyse`: the person's prompt), on the whole text or on the preview when none came.
    func fetchWhole(_ key: String, turnId: String, machine: String, sessionId: String, analyse: String? = nil) {
        guard let readWhole else { return }
        Task { @MainActor [weak self] in
            let got = await readWhole(machine, sessionId)
            guard let self else { return }
            if let got, !got.text.isEmpty, var row = self.rows[key], let i = row.turns.firstIndex(where: { $0.id == turnId }) {
                row.turns[i].text = String(got.text.prefix(Self.maxText))
                row.turns[i].itemId = got.itemId
                row.turns[i].whole = true
                self.rows[key] = row
                self.save([key])
            }
            if let analyse { self.analyse(key, turnId: turnId, prompt: analyse) }
        }
    }

    // MARK: The AI analysis

    /// Queues one analysis of a turn end; at most `InboxAI.maxRunning` run at once.
    func analyse(_ key: String, turnId: String, prompt: String = "") {
        aiQueue.append { [weak self] in await self?.runAnalysis(key, turnId: turnId, prompt: prompt) }
        pump()
    }

    func pump() {
        while aiRunning < InboxAI.maxRunning, !aiQueue.isEmpty {
            let job = aiQueue.removeFirst()
            aiRunning += 1
            Task { @MainActor [weak self] in
                await job()
                self?.aiRunning -= 1
                self?.pump()
            }
        }
    }

    /// Jev's state (any message) and Haiku's summary (a long one), side by side; a failed call leaves what was there.
    func runAnalysis(_ key: String, turnId: String, prompt: String = "") async {
        guard aiOn, let row = rows[key], let at = row.turns.firstIndex(where: { $0.id == turnId }) else { return }
        let turn = row.turns[at]
        let input = InboxAIInput(message: turn.text, earlier: row.turns[(at + 1)...].prefix(InboxAI.earlierTurns).map { String($0.text.prefix(InboxAI.earlierChars)) },
                                 project: row.project, title: row.title, prompt: prompt)
        let classifier = self.classifier, summarizer = turn.text.count > InboxAI.summarizeOver ? self.summarizer : nil
        guard classifier != nil || summarizer != nil else { return } // only Haiku's key, and a short message
        async let jev = Self.timed(classifier.map { c in { @Sendable in try await c.classify(input) } })
        async let haiku = Self.timed(summarizer.map { s in { @Sendable in try await s.summarize(input) } })
        let (j, h) = await (jev, haiku)
        countToday(failed: [j.error, h.error].compactMap { $0 }.count)
        // One cost record per call the API answered with usage; never any text.
        let run = String(UInt32.random(in: 0...UInt32.max), radix: 16), now = clock()
        for t in [j.usage.map { ($0, j.error == nil) }, h.usage.map { ($0, h.error == nil) }].compactMap({ $0 }) {
            costs.add(InboxCostRecord(at: now, usage: t.0, project: row.project, ok: t.1, run: run))
        }
        checkLimit()
        log("inbox: analysed 1 (" + [j.report("Jev"), h.report("Haiku")].compactMap { $0 }.joined(separator: ", ") + ")")
        guard var row = rows[key], let i = row.turns.firstIndex(where: { $0.id == turnId }) else { return }
        if let judgment = j.value {
            let was = row.turns[i].waiting
            row.turns[i].state = decideTurn(row.turns[i], judgment)
            // A pending approval or question has its own buttons in the chat: no Go ahead there.
            row.turns[i].goAhead = row.turns[i].waiting && !row.turns[i].onPrompt && judgment.goAhead >= InboxAI.goAheadFrom ? true : nil
            let t = row.turns[i]
            if !was, t.waiting, t.answeredAt == nil, i == 0, clock() - t.at < Self.notifyWithinMs {
                onNote(note(row, t, group: groups[key] ?? .topLevel))
            }
        }
        if let s = h.value { row.turns[i].summary = s.summary }
        rows[key] = row
        save([key])
    }

    /// One call's answer, failure and time.
    struct Timed<T> {
        var value: T?
        var error: String?
        var secs: Double
        /// What the call used, when the API answered.
        var usage: InboxUsage?
        func report(_ name: String) -> String? {
            error.map { "\(name) failed: \($0)" } ?? value.map { _ in "\(name) " + String(format: "%.1f s", secs) }
        }
    }

    nonisolated static func timed<T>(_ f: (@Sendable () async throws -> T)?) async -> Timed<T> {
        guard let f else { return Timed(value: nil, error: nil, secs: 0) }
        let t0 = Date()
        do {
            let v = try await f()
            return Timed(value: v, error: nil, secs: Date().timeIntervalSince(t0), usage: (v as? InboxJudgment)?.usage ?? (v as? InboxSummary)?.usage)
        } catch {
            let e = error as? InboxAIError
            return Timed(value: nil, error: e?.description ?? "error", secs: Date().timeIntervalSince(t0), usage: e?.usage)
        }
    }

    func countToday(failed: Int) {
        let day = Self.day(clock())
        if today.day != day { today = (day, 0, 0) }
        today.analysed += 1
        today.failed += failed
        saveSettings()
    }

    /// Today's counts (zero on a new day) for Settings.
    public var todayCounts: (analysed: Int, failed: Int) { today.day == Self.day(clock()) ? (today.analysed, today.failed) : (0, 0) }

    static func day(_ ms: Int64) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }
}

extension Engine {
    /// The chat's newest reply, whole (`agentSession.history` from the tail; `agentSession.item` when the page cut it):
    /// nil while a turn runs, without OrcaLink, or for a chat that has none.
    func wholeReply(machine: String, sessionId: String) async -> (text: String, itemId: String)? {
        guard let port = await chatPort(host: machine), port.supports(ChatCapability.structured),
              let page = try? await port.chatTail(sessionId, limit: 30), !page.working,
              let last = page.items.last(where: { $0.kind == "message" && $0.role == "assistant" && !$0.sub && !($0.text ?? "").isEmpty }) else { return nil }
        if last.truncated == true, let full = try? await port.chatItem(sessionId, itemId: last.id), let text = full.text { return (text, last.id) }
        return (last.text ?? "", last.id)
    }
}

// MARK: The phones' view

public struct InboxTurnVM: Encodable, Equatable {
    var id: String
    var text: String
    var at: Int64
    var state: String
    var waiting: Bool
    var answeredAt: Int64?
    var itemId: String?
    var summary: String?
    var goAhead: Bool?
    init(_ t: InboxTurn) {
        id = t.id; text = t.text; at = t.at; state = t.state.rawValue; waiting = t.waiting; answeredAt = t.answeredAt; itemId = t.itemId
        summary = t.summary; goAhead = t.goAhead
    }
}

public struct InboxRowVM: Encodable, Equatable {
    var key: String
    var cardId: String
    var title: String
    var project: String
    var workspace: String
    var branch: String
    var machine: String
    var archived: Bool
    /// The card opens in the phone's chat (`chat.open`, `chat.send`); else `mobile` opens it in Orca mobile.
    var chat: Bool
    var mobile: MobileVM?
    /// The board shows the conversation working right now (an answered row then says "Working").
    var working: Bool
    /// The newest.
    var turn: InboxTurnVM
}

extension Engine {
    /// A row as the phones get it: what the board knows now (whether its chat opens here, Orca mobile's link).
    func inboxRowVM(_ r: InboxRow) -> InboxRowVM? {
        guard let top = r.turns.first else { return nil }
        let found = findAgent(id: r.cardId, in: inputs.snapshot)
        return InboxRowVM(key: r.key, cardId: r.cardId, title: r.title, project: r.project, workspace: r.workspace, branch: r.branch,
                          machine: r.machine, archived: r.archivedAt != nil, chat: phoneChat(found),
                          mobile: found.flatMap { ViewModels.mobile($0.1, $0.0, inputs) },
                          working: found?.0.state == .working, turn: InboxTurnVM(top))
    }

    /// The card's chat opens in the phone's chat (a structured chat on a linked machine; every demo card).
    func phoneChat(_ found: (BoardAgent, BoardWorkspace)?) -> Bool {
        guard let (a, w) = found else { return false }
        return opts.demo || (inputs.mobileLinks && structuredSessionId(a) != nil && ViewModels.linked(w, inputs))
    }
    func phoneChat(cardId: String) -> Bool { phoneChat(findAgent(id: cardId, in: inputs.snapshot)) }
}

// MARK: Demo data

extension Inbox {
    /// `--demo`: rows on the demo board's chats covering every state, answered and archived ones included, with the AI
    /// analysis's summaries (a long one), a go-ahead, and a row whose agent is gone (no chat: it opens in place).
    static func demoRows(_ snap: BoardSnapshot, now: Int64) -> [InboxRow] {
        let m: Int64 = 60_000
        typealias T = (ago: Int64, state: InboxState, answered: Int64?, text: String)
        let specs: [(session: String, archived: Bool, item: String?, turns: [T])] = [
            ("c-keys", false, nil, [
                (2, .decision, nil, "I moved signing to the new keys behind a flag; nothing uses them yet. Before I wire the rotation, the keys need a home, and the two stores we have pull in different directions:\n\n- **Shared vault**: one rotation job and one audit log, but every service can read every key.\n- **Per-service stores**: a leaked key only exposes its own service, but that is five rotation jobs to keep alive.\n\nWhich one should the new keys go to?"),
                (95, .finished, 80, "I listed every service that signs with the old key: `payments`, `refunds`, `webhooks`, `ledger` and `exports`."),
            ]),
            ("c-hooks", false, nil, [
                (8, .action, nil, "Retries are in: a failed delivery is tried again after 1, 5 and 30 minutes, then lands in the dead-letter list with its last error.\n\nI can't check the signature end to end from here. In the payment provider's dashboard, add the endpoint `https://shop.example.com/hooks/payments` with the new signing secret, then send a test event. Tell me when it's done and I'll read the logs."),
            ]),
            ("c-legacy", false, nil, [
                (15, .question, nil, "The CSV importer is ported and its 42 tests pass. PR #71 is ready: should I merge it?"),
            ]),
            ("b-res-limits", false, nil, [
                (12, .blocked, nil, "Interrupted: the rate-limit endpoint answered **429** three times in a row, so I stopped before the limits table was complete.\n\nRetry in an hour, or should I use the documented limits instead?"),
            ]),
            ("c-main-new", false, "a1", [
                (4, .finished, nil, DemoChat.reply),
                (60, .finished, 45, "I split the checkout into three steps: **cart**, **shipping** and **payment**. The payment step goes to a worker on the build server."),
                (130, .question, 125, "Should the order summary stay visible on every step, or only on the last one?"),
            ]),
            ("b-res-plans", false, nil, [
                (35, .decision, 20, "The middle plan wins on egress; the cheapest one has no backups below the paid tier.\n\n| Plan | Egress | Backups |\n|---|---|---|\n| Small | 1 TB | paid |\n| Medium | 5 TB | daily |\n| Large | 20 TB | hourly |\n\nWhich plan should I set up?"),
            ]),
            ("b-res-survey", false, nil, [
                (6, .plan, nil, "Here is how I would run the survey from here:\n\n1. Send the five product questions to the 40 customers who opted in, this Thursday.\n2. Close it after a week and send one reminder on Monday.\n3. Group the open answers by theme and write a one-page summary with quotes.\n\nThe company-size question stays out, as you said. Should I start with step 1, or run a pilot with five customers first?"),
                (90, .question, 70, "Draft ready. Should the survey ask for the company size, or keep it to the five product questions?"),
            ]),
            ("c-main-old", true, nil, [
                (300, .finished, nil, "Removed the unused feature flags and their dead branches; the build is 4% smaller."),
            ]),
        ]
        // What the AI analysis wrote (the text's first words name the turn), and the turns a plain yes answers.
        let ai: [String: String] = [
            "I moved signing": "You asked to rotate the signing keys: the new keys work behind a flag, and it needs you to pick where they live, a shared vault or one store per service.",
            "Retries are in": "You asked for webhook retries: they are in, and a failed delivery now ends in a dead-letter list. To finish, the agent needs you to add the new endpoint in the payment provider's dashboard with the new signing secret, send a test event and tell it, so it can check the signature end to end in the logs.",
            "Here is how I": "The onboarding survey's plan is ready: five questions on Thursday, a reminder on Monday. Start now, or a pilot with five customers first?",
            "The middle plan": "You asked which hosting plan to pick: Medium wins on egress and Small has no backups. It needs your choice.",
            "Fixed. `ProfileList`": "Finished fixing the crash on an empty profile list; three new tests pass. Details in the chat.",
            "Every product image": "Finished moving the product images to the new CDN: pages load faster and the old bucket can go next week.",
        ]
        let goAhead = ["The CSV importer"]
        func turns(_ ts: [T], item: String?) -> [InboxTurn] {
            ts.enumerated().map { i, t in
                InboxTurn(id: "\(now - t.ago * m)", text: t.text, at: now - t.ago * m, state: t.state, answeredAt: t.answered.map { now - $0 * m },
                          itemId: i == 0 ? item : nil, whole: true, summary: ai.first { t.text.hasPrefix($0.key) }?.value,
                          goAhead: goAhead.contains { t.text.hasPrefix($0) } ? true : nil)
            }
        }
        var out: [InboxRow] = []
        for s in specs {
            guard let w = snap.workspaces.first(where: { $0.agents.contains { $0.orcaSessionId == s.session } }),
                  let a = w.agents.first(where: { $0.orcaSessionId == s.session }) else { continue }
            out.append(InboxRow(key: key(w, a), cardId: a.id, title: a.title ?? "", project: project(w, snap), workspace: w.name,
                                branch: w.branch, machine: w.host, member: profileMemberKey(w), archivedAt: s.archived ? now - 200 * m : nil,
                                touchedAt: now, turns: turns(s.turns, item: s.item), seen: "demo"))
        }
        // A conversation whose agent is gone from the board: no chat to open, the row shows the message in place.
        if let w = snap.workspaces.first(where: { $0.agents.contains { $0.orcaSessionId == "c-main-new" } }) {
            out.append(InboxRow(key: "\(w.host)|c-gone", cardId: "demo-gone", title: "Move images to the new CDN", project: project(w, snap),
                                workspace: w.name, branch: w.branch, machine: w.host, member: profileMemberKey(w), touchedAt: now,
                                turns: turns([(50, .finished, nil, "Every product image now loads from the new CDN:\n\n- **Product pages** load about 40% faster on a phone.\n- **Thumbnails** are resized at the edge, so the build no longer makes them.\n- The **old bucket** stays read-only for a week, then it can go.\n\nNothing else to do on your side.")], item: nil), seen: "demo"))
        }
        return out
    }
}
