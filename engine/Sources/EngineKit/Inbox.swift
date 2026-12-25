import AgentBoardCore
import Foundation
import OrcaLink

// `--serve`: the phone's Inbox (docs/inbox.md). One row per conversation (machine + session) holding its turn ends,
// newest first. Turn ends come from the board's snapshots (every machine, every read); the message's whole text is
// read from the chat over OrcaLink when the machine is connected (else the board's preview stays). A row is kept in
// `inbox/` in the config folder (`EnginePaths`) (0700), one 0600 file per row, written atomically. Logs never carry message text.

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
    /// v3's AI summary of a long message, read from rows stored before briefs (the phone shows it when a row has no
    /// brief); never written now.
    public var summary: String?
    /// The AI analysis says a plain "go ahead" answers it (the phone offers that button while it waits).
    public var goAhead: Bool?
    /// A comment on a task opened the turn: a notification leaves its words out.
    public var taskComment: Bool?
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
    /// The conversation's brief (InboxAI.swift), written by the AI analysis; `brief.at` names the turn end it reflects.
    public var brief: InboxBrief?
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
        for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".json") && name != "settings.json" && name != "plan.json" {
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

    /// The plan (`plan.json`), or nil.
    public func loadPlan() -> InboxPlan? {
        FileManager.default.contents(atPath: "\(dir)/plan.json").flatMap { try? JSONDecoder().decode(InboxPlan.self, from: $0) }
    }

    public func savePlan(_ p: InboxPlan) {
        guard let d = try? JSONEncoder().encode(p) else { return }
        write(d, to: "\(dir)/plan.json")
    }

    /// `on` (the inbox itself), `allBranches`, `ai` (the AI analysis switch), `models` (`{brief, plan}`), today's counts (`day`, `analysed`,
    /// `failed`) and the monthly limit (`limit` in USD; `limitOff`, the month it turned AI off; `limitOverride`, the month
    /// it was turned back on past it).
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

    /// One more line of a JSON-lines file, mode 0600, in a 0700 folder.
    func append(_ line: Data, to path: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(dir, 0o700)
        let fd = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard fd >= 0 else { return }
        _ = (line + Data("\n".utf8)).withUnsafeBytes { Foundation.write(fd, $0.baseAddress, $0.count) }
        close(fd)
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
    /// The backfill: briefs for rows that wait without one, newer than 7 days, at most 30 at a time.
    static let backfillMax = 30
    static let backfillWithinMs: Int64 = 7 * 86_400_000
    /// The plan: 60 s after the waiting rows change, at most once every 5 minutes, over the newest 40.
    static let planDebounceMs: Int64 = 60_000
    static let planEveryMs: Int64 = 5 * 60_000
    static let maxPlanRows = 40

    public private(set) var rows: [String: InboxRow] = [:]
    public private(set) var allBranches = false
    /// Settings › Inbox, on by default. Off, the inbox does nothing: no turn end is followed, no chat read, nothing sent to a
    /// model, no note; the rows and the other settings stay as they were.
    public private(set) var on = true
    let store: InboxStore?
    var baseline = false
    /// A row changed (the phones get it).
    public var onChange: () -> Void = {}
    /// Reads the whole message of the conversation's newest reply from its chat: its text and item id, or nil.
    public var readWhole: ((_ machine: String, _ sessionId: String) async -> (text: String, itemId: String)?)?
    /// Reads the conversation's newest messages from its chat history, oldest first (the first brief), or nil.
    public var readTranscript: ((_ machine: String, _ sessionId: String) async -> [InboxLine]?)?
    /// Each row's structured chat (machine, session), from the last snapshot.
    var sessions: [String: (machine: String, sid: String)] = [:]
    /// Rows whose workspace the last snapshot showed outside the inbox's scope (All branches turned off): not sent to
    /// the phones, not briefed, not planned.
    var outOfScope: Set<String> = []

    /// The AI analysis (InboxAI.swift): the models its keys allow (nil without a key), the keys missing, the switch
    /// (Settings › Inbox › AI analysis, on by default), the brief's and the plan's models, and today's analyses and
    /// failed calls.
    public var classifier: InboxClassifier?
    public var writer: InboxWriter?
    public var missingKeys: [String] = []
    public private(set) var aiSetting = true
    public private(set) var models = (brief: InboxAI.models[0], plan: InboxAI.models[0])
    var today = (day: "", analysed: 0, failed: 0)
    /// Off (it or the inbox), or no key at all: nothing is sent to any model.
    public var aiOn: Bool { on && aiSetting && (classifier != nil || writer != nil) }
    /// The order of the rows that wait (`plan.json`), and what decides when it is computed again.
    public internal(set) var plan: InboxPlan?
    var planRunning = false
    var lastPlanCall: Int64 = 0
    /// The rows the plan lacks or saw differently, and since when they are so (the debounce).
    var planSig = ""
    var planChangedAt: Int64 = 0
    /// Briefs queued or running, per row (the plan waits for them), and the rows the backfill already took.
    var briefing: [String: Int] = [:]
    var backfilled: Set<String> = []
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
    /// The analysis finished for a row that already waited (its brief, Go ahead): the Android app's notification follows.
    public var onBriefed: (PushNote) -> Void = { _ in }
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
            on = l.settings["on"] as? Bool ?? true
            aiSetting = l.settings["ai"] as? Bool ?? true
            today = (l.settings["day"] as? String ?? "", l.settings["analysed"] as? Int ?? 0, l.settings["failed"] as? Int ?? 0)
            monthlyLimit = (l.settings["limit"] as? NSNumber)?.doubleValue
            limitOff = l.settings["limitOff"] as? String
            limitOverride = l.settings["limitOverride"] as? String
            let m = l.settings["models"] as? [String: Any]
            for part in ["brief", "plan"] {
                guard let v = m?[part] as? String, InboxAI.models.contains(v) else { continue }
                if part == "brief" { models.brief = v } else { models.plan = v }
            }
            plan = store.loadPlan()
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
        guard on else { return out }
        var changed: Set<String> = []
        for w in snap.workspaces where w.staleSince == nil {
            let inScope = inboxScope(w, allBranches: allBranches)
            for a in w.agents {
                let key = Self.key(w, a)
                guard inScope else { if outOfScope.insert(key).inserted, rows[key] != nil { changed.insert(key) }; continue }
                if outOfScope.remove(key) != nil, rows[key] != nil { changed.insert(key) }
                groups[key] = pushGroup(w)
                sessions[key] = structuredSessionId(a).map { (w.host, $0) }
                let had = rows[key]
                var row = had ?? InboxRow(key: key, cardId: a.id, title: "", project: "", workspace: "", branch: "", machine: w.host,
                                          member: "", touchedAt: now, turns: [])
                row.cardId = a.id
                row.title = a.title ?? pushShorten(a.noteTitle, 80)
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
                    // person's last prompt goes along in memory only (the brief's context), never into the store.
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
        let first = !baseline
        baseline = true
        checkLimit()
        save(changed)
        if first { backfill() } // the engine started with AI on
        planCheck()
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
                         onPrompt: isWaiting(a), prompt: a.promptSent.map(inboxHash), preview: preview, taskComment: isTaskComment(a.prompt) ? true : nil)
    }

    /// Marks the turns a newer message of the person's answers: leaving a prompt answers it; else a new prompt that is
    /// not another agent's mail (or, without prompts on the board, a new turn). True when something changed.
    func answer(_ row: inout InboxRow, _ a: BoardAgent, now: Int64) -> Bool {
        guard let top = row.turns.first, top.answeredAt == nil else { return false }
        guard a.state == .working || a.updatedAt > top.at else { return false }
        let p = a.promptSent.map(inboxHash)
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
        guard on, var row = rows.values.first(where: { $0.cardId == cardId }), row.turns.contains(where: { $0.answeredAt == nil }) else { return }
        markAnswered(&row, now: now)
        row.touchedAt = now
        rows[row.key] = row
        save([row.key])
        planCheck()
    }

    public func archive(_ key: String, on: Bool, now: Int64) -> Bool {
        guard var row = rows[key] else { return false }
        row.archivedAt = on ? now : nil
        row.touchedAt = now
        rows[key] = row
        save([key])
        planCheck()
        return true
    }

    /// Settings › Inbox. On again: the next read is like the engine's first one, so the turn ends that came meanwhile fill
    /// the rows without notes, and what waits gets its brief (the backfill).
    public func setOn(_ on: Bool) {
        guard on != self.on else { return }
        self.on = on
        baseline = false
        saveSettings()
        log("inbox: \(on ? "on" : "off")")
        onChange()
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
        if on { backfill(); planCheck() }
    }

    /// Settings › Inbox: the model of the brief or the plan (`part`), one of `InboxAI.models`.
    public func setModel(part: String, model: String) {
        guard InboxAI.models.contains(model) else { return }
        switch part {
        case "brief" where models.brief != model: models.brief = model
        case "plan" where models.plan != model: models.plan = model
        default: return
        }
        saveSettings()
        log("inbox: \(part) model \(InboxAI.name(model))")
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
        var s: [String: Any] = ["on": on, "allBranches": allBranches, "ai": aiSetting, "day": today.day, "analysed": today.analysed, "failed": today.failed]
        s["limit"] = monthlyLimit; s["limitOff"] = limitOff; s["limitOverride"] = limitOverride
        s["models"] = ["brief": models.brief, "plan": models.plan]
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
        let m = pushShorten(row.brief.flatMap { $0.at == turn.at && !$0.ask.isEmpty ? $0.ask : nil } ?? turn.text)
        if !m.isEmpty, turn.taskComment != true { body += "\n" + m }
        return PushNote(cardId: row.cardId, kind: .needsYou, title: pushShorten(row.title, 80), body: body, group: group,
                        member: row.member, inbox: row.key, turn: turn.id, goAhead: turn.goAhead == true)
    }

    /// The message's whole text from the chat, in place of the board's preview (when the machine is on OrcaLink); then
    /// the analysis (`analyse`: the person's prompt), on the whole text or on the preview when none came.
    func fetchWhole(_ key: String, turnId: String, machine: String, sessionId: String, analyse: String? = nil) {
        guard let readWhole else { return }
        if analyse != nil { briefing[key, default: 0] += 1 }
        Task { @MainActor [weak self] in
            let got = await readWhole(machine, sessionId)
            guard let self else { return }
            if analyse != nil { self.doneBriefing(key) }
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

    /// Queues one analysis of a turn end (`judge`: Jev's state too; the backfill only briefs); at most
    /// `InboxAI.maxRunning` run at once.
    func analyse(_ key: String, turnId: String, prompt: String = "", judge: Bool = true, retry: Bool = true, counted: Bool = false) {
        if !counted { briefing[key, default: 0] += 1 }
        aiQueue.append { [weak self] in
            guard let self else { return }
            if await self.runAnalysis(key, turnId: turnId, prompt: prompt, judge: judge, retry: retry), retry {
                self.retryBrief(key, turnId: turnId, prompt: prompt)
            } else {
                self.doneBriefing(key)
            }
        }
        pump()
    }

    /// How long a failed brief waits before its one retry.
    var retryDelay: () async -> Void = { try? await Task.sleep(nanoseconds: InboxAI.retryAfterNs) }

    /// The brief's one retry, after the delay and outside the queue's slots; the row stays "briefing" meanwhile (the plan
    /// waits). Skipped when the switch is off, the row was answered or archived, or a newer turn end replaced this one.
    func retryBrief(_ key: String, turnId: String, prompt: String) {
        Task { @MainActor [weak self] in
            await self?.retryDelay()
            guard let self else { return }
            guard self.aiOn, self.writer != nil, let row = self.rows[key], row.archivedAt == nil,
                  let top = row.turns.first, top.id == turnId, top.answeredAt == nil else { return self.doneBriefing(key) }
            self.analyse(key, turnId: turnId, prompt: prompt, judge: false, retry: false, counted: true)
        }
    }

    func doneBriefing(_ key: String) {
        briefing[key] = (briefing[key] ?? 1) > 1 ? briefing[key]! - 1 : nil
        planCheck()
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

    /// Jev's state and the brief, side by side; a failed call leaves what was there. A row without a brief gets its
    /// first one from the conversation's transcript (its chat history, else its stored turn ends); one with a brief gets
    /// it updated from the previous brief, the person's last prompt, the earlier turn ends and the new message.
    /// Returns true when the brief failed in a way worth one more try.
    @discardableResult
    func runAnalysis(_ key: String, turnId: String, prompt: String = "", judge: Bool = true, retry: Bool = true) async -> Bool {
        guard aiOn, let row = rows[key], let at = row.turns.firstIndex(where: { $0.id == turnId }) else { return false }
        let turn = row.turns[at]
        let earlier = row.turns[(at + 1)...].prefix(InboxAI.earlierTurns).map { InboxAI.clip($0.text, InboxAI.earlierChars) }
        let classifier = judge ? self.classifier : nil, writer = self.writer, model = models.brief
        guard classifier != nil || writer != nil else { return false }
        var toBrief: InboxBriefInput?
        if writer != nil {
            var i = InboxBriefInput(project: row.project, title: row.title, message: InboxAI.clip(turn.text, InboxAI.messageChars))
            if let prev = row.brief {
                i.previous = prev; i.prompt = InboxAI.clip(prompt, InboxAI.promptChars); i.earlier = earlier
            } else {
                var history: [InboxLine]?
                if let s = sessions[key], let read = readTranscript { history = await read(s.machine, s.sid) }
                i.transcript = InboxAI.transcript(history: history.flatMap { $0.isEmpty ? nil : $0 },
                                                  earlier: row.turns[(at + 1)...].map { $0.text }, prompt: prompt)
            }
            toBrief = i
        }
        guard aiOn else { return false } // turned off while the history was read
        let input = InboxAIInput(message: turn.text, earlier: earlier, project: row.project), briefIn = toBrief
        async let jev = Self.timed(classifier.map { c in { @Sendable in try await c.classify(input) } })
        async let brief = Self.timed(writer.flatMap { w in briefIn.map { i in { @Sendable in try await w.brief(i, model: model) } } })
        let (j, b) = await (jev, brief)
        countToday(analysed: 1, failed: [j.error, b.error].compactMap { $0 }.count)
        // One cost record per call the API answered with usage; never any text.
        let run = String(UInt32.random(in: 0...UInt32.max), radix: 16), now = clock()
        for t in [j.usage.map { ($0, j.error == nil) }, b.usage.map { ($0, b.error == nil) }].compactMap({ $0 }) {
            costs.add(InboxCostRecord(at: now, usage: t.0, project: row.project, ok: t.1, run: run))
        }
        checkLimit()
        let retrying = retry && (b.error.map(InboxAI.retryable) ?? false)
        let briefReport = b.report(InboxAI.name(model)).map { retrying && aiOn ? $0 + ", retrying" : $0 }
        log(judge ? "inbox: analysed 1 (" + [j.report("Jev"), briefReport.map { "brief " + $0 }].compactMap { $0 }.joined(separator: ", ") + ")"
            : "inbox: brief 1 (\(briefReport ?? "none"))")
        guard var row = rows[key], let i = row.turns.firstIndex(where: { $0.id == turnId }) else { return false }
        let wasWaiting = row.turns[i].waiting
        // A brief for an older turn end than the row's never replaces a newer one.
        if var nb = b.value?.brief, (row.brief?.at ?? .min) <= turn.at { nb.at = turn.at; row.brief = nb }
        if let judgment = j.value {
            row.turns[i].state = decideTurn(row.turns[i], judgment)
            // A pending approval or question has its own buttons in the chat: no Go ahead there.
            row.turns[i].goAhead = row.turns[i].waiting && !row.turns[i].onPrompt && judgment.goAhead >= InboxAI.goAheadFrom ? true : nil
        }
        let t = row.turns[i]
        if on, t.waiting, t.answeredAt == nil, i == 0 {
            let n = note(row, t, group: groups[key] ?? .topLevel)
            if wasWaiting { onBriefed(n) } else if clock() - t.at < Self.notifyWithinMs { onNote(n) }
        }
        rows[key] = row
        save([key])
        return retrying
    }

    /// Briefs for the rows that wait without one (in scope, not archived, unanswered, newer than 7 days), newest first,
    /// at most 30, through the same queue; a row is taken once in the engine's life. When the engine starts with AI on
    /// and when AI is turned on.
    func backfill() {
        guard aiOn, writer != nil, baseline else { return }
        let now = clock()
        let due = rows.values.filter { r in
            guard r.brief == nil, r.archivedAt == nil, !outOfScope.contains(r.key), !backfilled.contains(r.key), briefing[r.key] == nil,
                  let top = r.turns.first else { return false }
            return top.waiting && top.answeredAt == nil && now - top.at < Self.backfillWithinMs
        }.sorted { $0.turns[0].at > $1.turns[0].at }.prefix(Self.backfillMax)
        guard !due.isEmpty else { return }
        log("inbox: backfilling \(due.count) briefs")
        for r in due { backfilled.insert(r.key); analyse(r.key, turnId: r.turns[0].id, judge: false) }
    }

    // MARK: The plan

    /// The rows the plan orders: waiting on the person (not finished, not answered), not archived, in scope; the newest
    /// `maxPlanRows`.
    func planRows() -> [InboxRow] {
        Array(rows.values.filter { r in
            r.archivedAt == nil && !outOfScope.contains(r.key) && r.turns.first.map { $0.waiting && $0.answeredAt == nil } == true
        }.sorted { $0.turns[0].at > $1.turns[0].at }.prefix(Self.maxPlanRows))
    }

    /// What the plan read of a row: its brief's turn end, or (no brief) its newest turn end.
    static func planBasis(_ r: InboxRow) -> String { r.brief.map { "b\($0.at)" } ?? "t\(r.turns.first?.at ?? 0)" }

    /// Drops the rows that no longer wait from the plan at once (no call), and computes a new plan when a waiting row is
    /// missing from it or changed since: 60 s after the last such change, at most once every 5 minutes, never while one
    /// of those rows' briefs is in flight.
    func planCheck() {
        let waiting = planRows(), keys = Set(waiting.map(\.key))
        if var p = plan, p.order.contains(where: { !keys.contains($0.row) }) || p.seen.keys.contains(where: { !keys.contains($0) }) {
            p.order.removeAll { !keys.contains($0.row) }
            p.seen = p.seen.filter { keys.contains($0.key) }
            plan = p
            store?.savePlan(p)
            onChange()
        }
        guard aiOn, writer != nil, baseline, !planRunning else { return }
        let sig = waiting.filter { plan?.seen[$0.key] != Self.planBasis($0) }.map { "\($0.key)=\(Self.planBasis($0))" }.sorted().joined(separator: ",")
        let now = clock()
        if sig != planSig { planSig = sig; planChangedAt = now }
        guard !sig.isEmpty, now - planChangedAt >= Self.planDebounceMs, now - lastPlanCall >= Self.planEveryMs,
              !waiting.contains(where: { briefing[$0.key] != nil }) else { return }
        planRunning = true
        lastPlanCall = now
        Task { @MainActor [weak self] in
            await self?.runPlan(waiting)
            self?.planRunning = false
            self?.planCheck() // rows answered meanwhile
        }
    }

    /// One plan call over `waiting`; a failed one keeps the previous plan.
    func runPlan(_ waiting: [InboxRow]) async {
        guard aiOn, let writer else { return }
        let now = clock(), model = models.plan
        let ids = waiting.indices.map { "r\($0 + 1)" }
        let items = zip(ids, waiting).map { id, r in
            InboxPlanItem(id: id, project: r.project, hours: Double(max(0, now - r.turns[0].at)) / 3_600_000, brief: r.brief,
                          title: r.brief == nil ? r.title : "", message: r.brief == nil ? InboxAI.clip(r.turns[0].text, 1000) : "")
        }
        let t = await Self.timed { @Sendable in try await writer.plan(items, model: model) }
        if t.error != nil { countToday(analysed: 0, failed: 1) }
        if let u = t.usage { costs.add(InboxCostRecord(at: clock(), usage: u, project: "", ok: t.error == nil, run: String(UInt32.random(in: 0...UInt32.max), radix: 16))) }
        checkLimit()
        log("inbox: plan \(items.count) rows (\(t.report(InboxAI.name(model)) ?? "none"))")
        guard let v = t.value else { return }
        let byId = Dictionary(uniqueKeysWithValues: zip(ids, waiting.map(\.key)))
        let p = InboxPlan(at: now, model: model, order: v.order.compactMap { e in byId[e.row].map { InboxPlanEntry(row: $0, group: e.group, reason: e.reason) } },
                          seen: Dictionary(uniqueKeysWithValues: waiting.map { ($0.key, Self.planBasis($0)) }))
        plan = p
        store?.savePlan(p)
        onChange()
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
            return Timed(value: v, error: nil, secs: Date().timeIntervalSince(t0), usage: (v as? InboxUsed)?.usage)
        } catch {
            let e = error as? InboxAIError
            return Timed(value: nil, error: e?.description ?? "error", secs: Date().timeIntervalSince(t0), usage: e?.usage)
        }
    }

    func countToday(analysed: Int, failed: Int) {
        let day = Self.day(clock())
        if today.day != day { today = (day, 0, 0) }
        today.analysed += analysed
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

    /// The chat's newest messages, the person's and the agent's, oldest first (the first brief): history pages from the
    /// tail back to about 100 items, a few pages at most. Tool calls and other items are left out; nil without OrcaLink.
    func chatTranscript(machine: String, sessionId: String) async -> [InboxLine]? {
        guard let port = await chatPort(host: machine), port.supports(ChatCapability.structured),
              var page = try? await port.chatTail(sessionId, limit: 50) else { return nil }
        var items = page.items, pages = 1
        while items.count < InboxAI.historyItems, pages < InboxAI.historyPages, page.hasOlder, let cursor = page.oldest,
              let older = try? await port.chatHistory(sessionId, before: cursor, limit: 50), !older.items.isEmpty {
            items = older.items + items; page = older; pages += 1
        }
        return items.suffix(InboxAI.historyItems).compactMap { i in
            guard i.kind == "message", !i.sub, i.role == "user" || i.role == "assistant", let t = i.text, !t.isEmpty else { return nil }
            return InboxLine(agent: i.role == "assistant", text: t)
        }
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
    /// The conversation's brief, when it reflects the newest turn end.
    var brief: InboxBrief?
}

extension Engine {
    /// A row as the phones get it: what the board knows now (whether its chat opens here, Orca mobile's link).
    func inboxRowVM(_ r: InboxRow) -> InboxRowVM? {
        guard let top = r.turns.first else { return nil }
        let found = findAgent(id: r.cardId, in: inputs.snapshot)
        var turn = InboxTurnVM(top)
        // No Go ahead where no message goes (the key ends in the session id).
        if isGroupMember(r.key.split(separator: "|").last.map(String.init)) { turn.goAhead = nil }
        return InboxRowVM(key: r.key, cardId: r.cardId, title: r.title, project: r.project, workspace: r.workspace, branch: r.branch,
                          machine: r.machine, archived: r.archivedAt != nil, chat: phoneChat(found),
                          mobile: found.flatMap { ViewModels.mobile($0.1, $0.0, inputs) },
                          working: found?.0.state == .working, turn: turn, brief: r.brief.flatMap { $0.at == top.at ? $0 : nil })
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
    /// analysis's briefs (an optional ask, a stale bot), a go-ahead, and a row whose agent is gone (no chat: it opens in
    /// place). `demoPlan` orders them.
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
            // A group member's seat: a row with a question, and no Go ahead though a plain yes would answer it.
            ("bot-group-member-demo", false, nil, [
                (20, .question, nil, "The launch checklist is drafted. Should I post it to the group?"),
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
            ("c-promo", false, nil, [
                (25, .question, nil, "The promo banner is live on staging and matches the design on every breakpoint.\n\nIf you like, I could also add a small countdown for the promo's last day. Want it?"),
            ]),
            ("b-rel-home", false, nil, [
                (2 * 1440, .question, nil, "Weekly release report: **3 releases** shipped, no rollbacks, the error rate is flat.\n\nAnything to add before I post it to the team?"),
            ]),
        ]
        // What the AI analysis wrote: each conversation's brief, and the turns a plain yes answers.
        typealias B = (about: String, status: String, ask: String, optional: Bool, effort: InboxEffort, minutes: Int, unblocks: String, stale: Bool)
        let briefs: [String: B] = [
            "c-keys": ("Rotate the payment signing keys.", "The new keys work behind a flag and nothing uses them yet; wiring the rotation is next.",
                       "Decide where the new keys live: one shared vault, or a store per service.", false, .decide, 5, "The agent wires the key rotation.", false),
            "c-hooks": ("Add retries to the payment webhooks.", "Retries are in: a failed delivery is tried after 1, 5 and 30 minutes, then lands in the dead-letter list.",
                        "In the payment provider's dashboard, add the new endpoint with the new signing secret, send a test event and tell the agent.",
                        false, .outside, 10, "The agent checks the signature end to end in the logs.", false),
            "bot-group-member-demo": ("Get the launch ready.", "The checklist is drafted and not posted yet.",
                                      "Say whether it posts the checklist to the group.", false, .quick, 1, "The bot posts it.", false),
            "c-legacy": ("Port the old CSV importer to the new stack.", "The importer is ported, its 42 tests pass and PR #71 is ready.",
                         "Answer whether it can merge PR #71.", false, .quick, 1, "The agent merges and moves on.", false),
            "b-res-limits": ("Collect the API rate limits into one table.", "Stopped halfway: the rate-limit endpoint answered 429 three times in a row.",
                             "Decide whether to retry in an hour or use the documented limits.", false, .decide, 2, "The bot finishes the limits table.", false),
            "b-res-survey": ("Draft and run the onboarding survey.", "Five product questions are drafted; the plan sends them Thursday with a reminder on Monday.",
                             "Approve the plan and say whether to start now or run a pilot with five customers first.", false, .decide, 3, "The bot sends the survey.", false),
            "c-promo": ("Build the promo banner.", "The banner is live on staging and matches the design.",
                        "Say whether you want a countdown for the promo's last day; the banner is done either way.", true, .quick, 1, "", false),
            "b-rel-home": ("The weekly release report.", "Two days ago it reported 3 releases shipped and no rollbacks.",
                           "Say whether to add anything before it posts the report.", true, .quick, 1, "", true),
            "c-main-new": ("Redesign the checkout.", "Fixed the crash on an empty profile list; three new tests pass.", "Nothing: it finished.", true, .none, 0, "", false),
        ]
        let goAhead = ["The CSV importer", "The launch checklist"]
        func turns(_ ts: [T], item: String?) -> [InboxTurn] {
            ts.enumerated().map { i, t in
                InboxTurn(id: "\(now - t.ago * m)", text: t.text, at: now - t.ago * m, state: t.state, answeredAt: t.answered.map { now - $0 * m },
                          itemId: i == 0 ? item : nil, whole: true, goAhead: goAhead.contains { t.text.hasPrefix($0) } ? true : nil)
            }
        }
        var out: [InboxRow] = []
        for s in specs {
            guard let w = snap.workspaces.first(where: { $0.agents.contains { $0.orcaSessionId == s.session } }),
                  let a = w.agents.first(where: { $0.orcaSessionId == s.session }) else { continue }
            let b = briefs[s.session], top = now - (s.turns.first?.ago ?? 0) * m
            out.append(InboxRow(key: key(w, a), cardId: a.id, title: a.title ?? "", project: project(w, snap), workspace: w.name,
                                branch: w.branch, machine: w.host, member: profileMemberKey(w), archivedAt: s.archived ? now - 200 * m : nil,
                                touchedAt: now, turns: turns(s.turns, item: s.item), seen: "demo",
                                brief: b.map { InboxBrief(about: $0.about, status: $0.status, ask: $0.ask, optional: $0.optional, effort: $0.effort,
                                                          minutes: $0.minutes, unblocks: $0.unblocks, stale: $0.stale, at: top, model: InboxAI.models[0]) }))
        }
        // A conversation whose agent is gone from the board: no chat to open, the row shows the message in place.
        if let w = snap.workspaces.first(where: { $0.agents.contains { $0.orcaSessionId == "c-main-new" } }) {
            out.append(InboxRow(key: "\(w.host)|c-gone", cardId: "demo-gone", title: "Move images to the new CDN", project: project(w, snap),
                                workspace: w.name, branch: w.branch, machine: w.host, member: profileMemberKey(w), touchedAt: now,
                                turns: turns([(50, .finished, nil, "Every product image now loads from the new CDN:\n\n- **Product pages** load about 40% faster on a phone.\n- **Thumbnails** are resized at the edge, so the build no longer makes them.\n- The **old bucket** stays read-only for a week, then it can go.\n\nNothing else to do on your side.")], item: nil), seen: "demo"))
        }
        return out
    }

    /// `--demo`: a chat's row asks again, whatever was done to it (`Demo.live`); nil when it has none.
    func demoAsk(_ session: String) -> InboxRow? {
        guard let key = rows.keys.first(where: { $0.hasSuffix("|\(session)") }) else { return nil }
        rows[key]?.archivedAt = nil
        rows[key]?.turns[0].answeredAt = nil
        onChange()
        return rows[key]
    }

    /// `--demo`: the plan over the demo's waiting rows: now, later (an optional ask among them) and clear (a stale bot).
    static func demoPlan(_ rows: [InboxRow], now: Int64) -> InboxPlan {
        let order: [(String, InboxGroup, String)] = [
            ("c-legacy", .now, "A one-minute yes lets the agent merge PR #71 and move on."),
            ("c-keys", .now, "Picking the key store unblocks the rotation, and it takes about five minutes."),
            ("c-hooks", .now, "The webhook check can't finish until you add the endpoint and send a test event."),
            ("b-res-survey", .later, "The survey waits on your go, but nothing else depends on it today."),
            ("b-res-limits", .later, "A bot's research task: retrying or using the documented limits can wait for the next break."),
            ("c-promo", .later, "Optional: the banner is done; the countdown is only an idea."),
            ("b-rel-home", .clear, "A bot's report from two days ago that looks stale; nothing waits on it."),
        ]
        let keys = Dictionary(rows.map { ($0.key.split(separator: "|").last.map(String.init) ?? "", $0.key) }) { a, _ in a }
        let entries = order.compactMap { o in keys[o.0].map { InboxPlanEntry(row: $0, group: o.1, reason: o.2) } }
        return InboxPlan(at: now - 60_000, model: InboxAI.models[0], order: entries,
                         seen: Dictionary(uniqueKeysWithValues: entries.compactMap { e in rows.first { $0.key == e.row }.map { (e.row, planBasis($0)) } }))
    }
}
