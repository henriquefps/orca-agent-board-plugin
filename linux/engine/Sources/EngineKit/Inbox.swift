import AgentBoardCore
import Foundation
import OrcaLink

// `--serve`: the phone's Inbox (docs/inbox.md). One row per conversation (machine + session) holding its turn ends,
// newest first. Turn ends come from the board's snapshots (every machine, every read); the message's whole text is
// read from the chat over OrcaLink when the machine is connected (else the board's preview stays). A row is kept in
// `~/.config/agent-board/inbox/` (0700), one 0600 file per row, written atomically. Logs never carry message text.

/// What a turn end asks of the person. Stage 1 sets `question`, `blocked` and `finished`; `decision` and `plan` come
/// with stage 2's classifier.
public enum InboxState: String, Codable, Sendable { case decision, plan, question, blocked, finished }

/// What the person answered to a turn end, and how long after it (for stage 3's suggestions; nothing reads it yet).
public struct InboxDecision: Codable, Equatable, Sendable {
    /// Their message (clipped); empty when the board's reply field sent it.
    public var answer: String
    public var delayMs: Int64
}

public struct InboxTurn: Codable, Equatable, Sendable {
    /// Unique in its row (a hash of what the board showed).
    public var id: String
    public var text: String
    /// When the turn ended (the host's clock, ms).
    public var at: Int64
    public var state: InboxState
    public var waiting: Bool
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
    public var decision: InboxDecision?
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

/// Stage 1 (no AI): the state from what Orca says. A prompt (approval or question) is a question; a failed,
/// interrupted or blocked turn is blocked; both wait on the person. Stage 2's classifier replaces this function.
public func classifyTurn(_ a: BoardAgent, text: String) -> (state: InboxState, waiting: Bool) {
    if a.state == .waiting { return (.question, true) }
    if a.state == .blocked || isFailed(a) { return (.blocked, true) }
    return (.finished, false)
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

    public func load() -> (rows: [InboxRow], allBranches: Bool) {
        let fm = FileManager.default
        var rows: [InboxRow] = []
        for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".json") && name != "settings.json" {
            if let d = fm.contents(atPath: "\(dir)/\(name)"), let r = try? JSONDecoder().decode(InboxRow.self, from: d) { rows.append(r) }
        }
        let s = fm.contents(atPath: "\(dir)/settings.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return (rows, s?["allBranches"] as? Bool ?? false)
    }

    public func save(_ row: InboxRow) {
        guard let d = try? JSONEncoder().encode(row) else { return }
        write(d, to: file(row.key))
    }

    public func remove(_ key: String) { unlink(file(key)) }

    public func saveSettings(allBranches: Bool) {
        write((try? JSONSerialization.data(withJSONObject: ["allBranches": allBranches])) ?? Data(), to: "\(dir)/settings.json")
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

    /// `store` nil keeps the rows in memory only (demo data).
    public init(store: InboxStore?, rows: [InboxRow] = []) {
        self.store = store
        if let store { let l = store.load(); self.rows = Dictionary(l.rows.map { ($0.key, $0) }) { a, _ in a }; allBranches = l.allBranches }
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
                    if baseline, turn.waiting, now - turn.at < Self.notifyWithinMs { out.notes.append(note(row, turn, w)) }
                    if let sid = structuredSessionId(a) { fetchWhole(key, turnId: turn.id, machine: w.host, sessionId: sid) }
                }
                guard had != nil || !row.turns.isEmpty, had != row else { continue }
                rows[key] = row
                changed.insert(key)
            }
        }
        for (k, r) in rows where now - r.touchedAt > Self.keepMs { rows[k] = nil; store?.remove(k); changed.insert(k) }
        baseline = true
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
        let (state, waiting) = classifyTurn(a, text: text)
        let preview = inboxHash(text)
        if let top = row.turns.first, top.preview == preview, top.state == state { return nil }
        return InboxTurn(id: inboxHash(seen), text: text, at: a.updatedAt, state: state, waiting: waiting,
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
        markAnswered(&row, answer: top.onPrompt || p == top.prompt ? "" : String((a.prompt ?? "").prefix(240)), now: now)
        return true
    }

    func markAnswered(_ row: inout InboxRow, answer: String, now: Int64) {
        for i in row.turns.indices where row.turns[i].answeredAt == nil {
            row.turns[i].answeredAt = now
            row.turns[i].decision = InboxDecision(answer: answer, delayMs: max(0, now - row.turns[i].at))
        }
    }

    /// The person sent the conversation a message from the phone or the board (`text` nil when the board's reply field did).
    public func sent(cardId: String, text: String?, now: Int64) {
        guard var row = rows.values.first(where: { $0.cardId == cardId }), row.turns.contains(where: { $0.answeredAt == nil }) else { return }
        markAnswered(&row, answer: String((text ?? "").prefix(240)), now: now)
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
        store?.saveSettings(allBranches: on)
        log("inbox: \(on ? "every branch" : "the default branch only")")
        onChange()
    }

    func save(_ keys: Set<String>) {
        guard !keys.isEmpty else { return }
        for k in keys { if let r = rows[k] { store?.save(r) } }
        onChange()
    }

    func note(_ row: InboxRow, _ turn: InboxTurn, _ w: BoardWorkspace) -> PushNote {
        let what = turn.state == .question ? L("needs you") : L("blocked: needs you")
        var body = "\(what) · \(row.project) · \(row.machine)"
        let m = pushShorten(turn.text)
        if !m.isEmpty { body += "\n" + m }
        return PushNote(cardId: row.cardId, kind: .needsYou, title: pushShorten(row.title, 80), body: body, group: pushGroup(w),
                        member: row.member, inbox: row.key)
    }

    /// The message's whole text from the chat, in place of the board's preview (when the machine is on OrcaLink).
    func fetchWhole(_ key: String, turnId: String, machine: String, sessionId: String) {
        guard let readWhole else { return }
        Task { @MainActor [weak self] in
            guard let got = await readWhole(machine, sessionId), let self, var row = self.rows[key],
                  let i = row.turns.firstIndex(where: { $0.id == turnId }), !got.text.isEmpty else { return }
            row.turns[i].text = String(got.text.prefix(Self.maxText))
            row.turns[i].itemId = got.itemId
            row.turns[i].whole = true
            self.rows[key] = row
            self.save([key])
        }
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
    init(_ t: InboxTurn) {
        id = t.id; text = t.text; at = t.at; state = t.state.rawValue; waiting = t.waiting; answeredAt = t.answeredAt; itemId = t.itemId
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
    /// How many turn ends the row holds (`inbox.turns` reads them).
    var count: Int
    /// The newest.
    var turn: InboxTurnVM
}

extension Engine {
    /// A row as the phones get it: what the board knows now (whether its chat opens here, Orca mobile's link).
    func inboxRowVM(_ r: InboxRow) -> InboxRowVM? {
        guard let top = r.turns.first else { return nil }
        let found = findAgent(id: r.cardId, in: inputs.snapshot)
        let chat = found.map { a, w in inputs.mobileLinks && structuredSessionId(a) != nil && ViewModels.linked(w, inputs) } ?? false
        return InboxRowVM(key: r.key, cardId: r.cardId, title: r.title, project: r.project, workspace: r.workspace, branch: r.branch,
                          machine: r.machine, archived: r.archivedAt != nil, chat: chat || (opts.demo && found != nil),
                          mobile: found.flatMap { ViewModels.mobile($0.1, $0.0, inputs) }, count: r.turns.count, turn: InboxTurnVM(top))
    }
}

// MARK: Demo data

extension Inbox {
    /// `--demo`: rows on the demo board's chats covering every state, answered and archived ones included.
    static func demoRows(_ snap: BoardSnapshot, now: Int64) -> [InboxRow] {
        let m: Int64 = 60_000
        typealias T = (ago: Int64, state: InboxState, waiting: Bool, answered: Int64?, text: String)
        let specs: [(session: String, archived: Bool, item: String?, turns: [T])] = [
            ("c-keys", false, nil, [
                (2, .question, true, nil, "Which key store should the new keys go to: the **shared vault** or the per-service one?\n\n- Shared vault: one rotation job, one audit log.\n- Per service: smaller blast radius, five jobs to keep."),
                (95, .finished, false, 80, "I listed every service that signs with the old key: `payments`, `refunds`, `webhooks`, `ledger` and `exports`."),
            ]),
            ("b-res-limits", false, nil, [
                (12, .blocked, true, nil, "Interrupted: the rate-limit endpoint answered **429** three times in a row, so I stopped before the limits table was complete.\n\nRetry in an hour, or should I use the documented limits instead?"),
            ]),
            ("c-main-new", false, "a1", [
                (4, .finished, false, nil, DemoChat.reply),
                (60, .finished, false, 45, "I split the checkout into three steps: **cart**, **shipping** and **payment**. The payment step goes to a worker on the build server."),
                (130, .question, true, 125, "Should the order summary stay visible on every step, or only on the last one?"),
            ]),
            ("b-res-plans", false, nil, [
                (35, .finished, false, 20, "The middle plan wins on egress; the cheapest one has no backups below the paid tier.\n\n| Plan | Egress | Backups |\n|---|---|---|\n| Small | 1 TB | paid |\n| Medium | 5 TB | daily |\n| Large | 20 TB | hourly |"),
            ]),
            ("b-res-survey", false, nil, [
                (90, .question, true, 70, "Draft ready. Should the survey ask for the company size, or keep it to the five product questions?"),
            ]),
            ("c-main-old", true, nil, [
                (300, .finished, false, nil, "Removed the unused feature flags and their dead branches; the build is 4% smaller."),
            ]),
        ]
        var out: [InboxRow] = []
        for s in specs {
            guard let w = snap.workspaces.first(where: { $0.agents.contains { $0.orcaSessionId == s.session } }),
                  let a = w.agents.first(where: { $0.orcaSessionId == s.session }) else { continue }
            let turns = s.turns.enumerated().map { i, t in
                InboxTurn(id: "\(now - t.ago * m)", text: t.text, at: now - t.ago * m, state: t.state, waiting: t.waiting,
                          answeredAt: t.answered.map { now - $0 * m }, itemId: i == 0 ? s.item : nil, whole: true)
            }
            out.append(InboxRow(key: key(w, a), cardId: a.id, title: a.title ?? "", project: project(w, snap), workspace: w.name,
                                branch: w.branch, machine: w.host, member: profileMemberKey(w), archivedAt: s.archived ? now - 200 * m : nil,
                                touchedAt: now, turns: turns, seen: "demo"))
        }
        return out
    }
}
