import Foundation

// Phone notifications (Web Push from the phone's board, docs/phone.md): which card changes notify, and their text.
// Pure: the engine sends them (`Push.swift`), the crypto is AgentBoardLink's `WebPush`.

/// What a card's state notifies as.
public enum PushKind: String, Codable, CaseIterable, Sendable {
    /// A permission or question prompt (the card's own needs-you state).
    case needsYou
    /// A chat finished with an unread message.
    case finished
    case failed
}

/// Which chats a card is, for "Which chats" (Settings › Notifications on the phone).
public enum PushGroup: String, Codable, Sendable {
    /// No parent recorded: a main checkout or a top-level workspace.
    case topLevel
    /// A bot's home (the board's bot cards).
    case bot
    /// A parent is recorded: a worker or a subagent's workspace.
    case child
}

/// What a child workspace notifies.
public enum ChildPush: String, Codable, Sendable {
    /// Only `failed` (failed or interrupted), whatever "Notify me when" says.
    case failed
    /// The same kinds as the others.
    case all
    case never
}

/// A card's group: a bot's home is a bot, else any recorded parent makes it a child.
public func pushGroup(_ w: BoardWorkspace) -> PushGroup {
    w.isBot ? .bot : w.parentId != nil ? .child : .topLevel
}

/// What one phone wants notified (Settings › Notifications on the phone). Missing keys (a subscription saved before
/// a key existed) take the defaults.
public struct PushPrefs: Codable, Equatable, Sendable {
    public var needsYou = true
    public var finished = false
    public var failed = true
    public var topLevel = true
    public var bots = true
    /// What the bots' apps notify (docs/bot-apps.md).
    public var apps = true
    public var children = ChildPush.failed
    /// Only the projects of `profile`, the profile the phone's board shows ("" is All).
    public var onlyProfile = false
    public var profile = ""
    public init(needsYou: Bool = true, finished: Bool = false, failed: Bool = true, topLevel: Bool = true, bots: Bool = true,
                children: ChildPush = .failed, onlyProfile: Bool = false, profile: String = "", apps: Bool = true) {
        self.apps = apps
        self.needsYou = needsYou; self.finished = finished; self.failed = failed
        self.topLevel = topLevel; self.bots = bots; self.children = children; self.onlyProfile = onlyProfile; self.profile = profile
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func bool(_ k: CodingKeys, _ def: Bool) -> Bool { (try? c.decodeIfPresent(Bool.self, forKey: k)) ?? nil ?? def }
        needsYou = bool(.needsYou, true)
        finished = bool(.finished, false)
        failed = bool(.failed, true)
        topLevel = bool(.topLevel, true)
        bots = bool(.bots, true)
        apps = bool(.apps, true)
        children = (try? c.decodeIfPresent(ChildPush.self, forKey: .children)) ?? nil ?? .failed
        onlyProfile = bool(.onlyProfile, false)
        profile = String(((try? c.decodeIfPresent(String.self, forKey: .profile)) ?? nil ?? "").prefix(200))
    }
    public func wants(_ k: PushKind) -> Bool {
        switch k { case .needsYou: needsYou; case .finished: finished; case .failed: failed }
    }
    private func inProfile(_ n: PushNote, _ profiles: [BoardProfile]) -> Bool {
        guard onlyProfile, let holds = profileFilter(profiles, active: profile) else { return true }
        return holds(n.member)
    }
    /// Whether this phone gets a notification of a bot's app.
    public func wantsApp(_ n: PushNote, profiles: [BoardProfile]) -> Bool { apps && inProfile(n, profiles) }
    /// Whether this phone gets `n`: its group's choice, then the profile when "Only the current profile's projects"
    /// is on (`profiles` are the board's; an unknown or empty profile is All).
    public func wants(_ n: PushNote, profiles: [BoardProfile]) -> Bool {
        guard inProfile(n, profiles), !(n.byApp && apps) else { return false }
        switch n.group {
        case .topLevel: return topLevel && wants(n.kind)
        case .bot: return bots && wants(n.kind)
        case .child:
            switch children {
            case .failed: return n.kind == .failed
            case .all: return wants(n.kind)
            case .never: return false
            }
        }
    }
}

/// The kind a card notifies as now, or nil (running, done and read, a terminal that finished).
public func pushKind(_ a: BoardAgent, _ w: BoardWorkspace) -> PushKind? {
    switch cardStatus(a, w).status {
    case .waiting: .needsYou
    case .failed: .failed
    case .unread: a.kind == .chat ? .finished : nil
    case .working, .done: nil
    }
}

/// One notification: `cardId` is the card's id (`BoardAgent.id`, what `#chat=<id>` opens) and its tag.
public struct PushNote: Equatable, Sendable {
    public var cardId: String
    public var kind: PushKind
    public var title: String
    public var body: String
    /// Which chats the card is (`pushGroup`) and its profile member key (`profileMemberKey`), for each phone's filter.
    public var group: PushGroup
    public var member: String
    /// The phone's Inbox row it is about (a tap opens the row), or nil for the board's own notes.
    public var inbox: String?
    /// The Inbox row's turn end it is about, and whether a plain "go ahead" answers it (the Android app's buttons).
    public var turn: String?
    public var goAhead: Bool
    /// The bot's app notified in this turn: a phone that takes those is not told that it finished too.
    public var byApp = false
    public init(cardId: String, kind: PushKind, title: String, body: String, group: PushGroup = .topLevel, member: String = "", inbox: String? = nil,
                turn: String? = nil, goAhead: Bool = false) {
        self.cardId = cardId; self.kind = kind; self.title = title; self.body = body; self.group = group; self.member = member; self.inbox = inbox
        self.turn = turn; self.goAhead = goAhead
    }
}

/// Each card's last kind, remembered between snapshots. A card notifies when it enters a kind it was not in; the
/// first snapshot only sets the baseline (starting the engine never notifies). A card missing from a snapshot (a
/// machine that did not answer) keeps its kind, so it does not notify again when it comes back.
public struct PushWatch: Equatable, Sendable {
    public private(set) var known: [String: PushKind?]?
    public init() {}

    public mutating func update(_ snap: BoardSnapshot) -> [PushNote] {
        var next = known ?? [:]
        var out: [PushNote] = []
        for w in snap.workspaces {
            for a in w.agents {
                let k = pushKind(a, w)
                if let known, let k, known[a.id] != .some(k) { out.append(pushNote(a, w, k, snap)) }
                next[a.id] = .some(k)
            }
        }
        known = next
        return out
    }
}

/// The message the phone's engine sends for a comment on a task (docs/tasks.md): its first line names the comment.
public func isTaskComment(_ s: String?) -> Bool { s?.range(of: #"^\[[^\]\n]{1,40} · tc-[0-9a-f]{8}\]"#, options: .regularExpression) != nil }

/// Orca's board has a message on one line, cut at 200 characters.
let ORCA_PROMPT_MAX = 200

private let RECORD_PATTERN = try! NSRegularExpression(pattern: #"(?:^|\s)\[[^\]\n]{1,40} · tr-([A-Za-z0-9-]{1,60})\](?:\s[\s\S]*?\s\[tr-\1\](?=\s|$)|[\s\S]*$)"#)

/// What a message says without the records of tasks it carries (docs/tasks.md, "Resuming a task"), and those tasks' ids, from a
/// message whole or as Orca's board has it. nil when it carries none.
public func taskRecords(_ s: String) -> (words: String, ids: [String])? {
    guard s.utf8.contains(UInt8(ascii: "[")) else { return nil }
    var s = s, cut = false
    // Cut inside the first line of one.
    if s.utf16.count >= ORCA_PROMPT_MAX - 1, let at = s.lastIndex(of: "[") {
        let tail = s[at...], mark = "[\(L("Tasks")) · tr-"
        if tail.count > 1, !tail.contains("]"), mark.hasPrefix(tail) || tail.hasPrefix(mark) { s = String(s[..<at]); cut = true }
    }
    // The board asks this of every chat, on every read: most messages end here, before the pattern.
    guard cut || s.contains(" · tr-") else { return nil }
    let all = NSRange(s.startIndex..., in: s)
    let ids = RECORD_PATTERN.matches(in: s, range: all).compactMap { Range($0.range(at: 1), in: s).map { String(s[$0]) } }
    guard cut || !ids.isEmpty else { return nil }
    return (RECORD_PATTERN.stringByReplacingMatches(in: s, range: all, withTemplate: "").trimmingCharacters(in: .whitespacesAndNewlines), ids)
}

/// The message on the board carries tasks' records, or was cut where one may follow his words.
public func mayCarryTasks(_ s: String?) -> Bool { s.map { $0.utf16.count >= ORCA_PROMPT_MAX - 1 || taskRecords($0) != nil } ?? false }

extension BoardAgent {
    /// The prompt as Orca has it.
    public var promptSent: String? { promptWhole ?? prompt }
    /// The chat's name for a notification: never a comment on a task.
    public var noteTitle: String { title ?? (isTaskComment(prompt) ? nil : prompt) ?? L("(untitled)") }
}

extension BoardSnapshot {
    /// What the board shows of a message that carries tasks' records: his words and the tasks' titles (`title`: by id). A chat Orca
    /// named after such a message, the same.
    public func withoutTaskRecords(_ title: (String) -> String?) -> BoardSnapshot {
        func said(_ s: String?) -> String?? {
            guard let s, let r = taskRecords(s) else { return nil }
            let all = ([r.words] + r.ids.compactMap(title)).filter { !$0.isEmpty }
            return .some(all.isEmpty ? nil : all.joined(separator: " · "))
        }
        var s = self
        for w in s.workspaces.indices { for a in s.workspaces[w].agents.indices {
            if let p = said(s.workspaces[w].agents[a].prompt) { s.workspaces[w].agents[a].promptWhole = s.workspaces[w].agents[a].prompt; s.workspaces[w].agents[a].prompt = p }
            if let t = said(s.workspaces[w].agents[a].title) { s.workspaces[w].agents[a].title = t }
        } }
        return s
    }
}

/// Title: the card's title. Body: what happened and where (machine), then the question or last message, shortened; in a
/// turn opened by a comment on a task, without the words.
public func pushNote(_ a: BoardAgent, _ w: BoardWorkspace, _ k: PushKind, _ snap: BoardSnapshot) -> PushNote {
    let what: String = switch k {
    case .needsYou: cardStatus(a, w).label
    case .failed: cardStatus(a, w).label
    case .finished: L("finished")
    }
    let project = w.floating ? L("Floating workspace") : snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo
    var body = "\(what) · \(project) · \(w.host)"
    if !isTaskComment(a.prompt), let m = (a.last ?? a.prompt).map { pushShorten($0) }, !m.isEmpty { body += "\n" + m }
    return PushNote(cardId: a.id, kind: k, title: pushShorten(a.noteTitle, 80), body: body,
                    group: pushGroup(w), member: profileMemberKey(w))
}

/// One line, at most `n` characters, with "…" when cut.
public func pushShorten(_ s: String, _ n: Int = 160) -> String {
    let one = s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    return one.count <= n ? one : String(one.prefix(n - 1)).trimmingCharacters(in: .whitespaces) + "…"
}
