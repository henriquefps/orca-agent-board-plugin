import Foundation

// Phone notifications (Web Push from the phone's board, docs/phone.md): which card changes notify, and their text.
// Pure: the engine sends them (linux/engine `Push.swift`), the crypto is AgentBoardLink's `WebPush`.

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
    public var children = ChildPush.failed
    /// Only the projects of `profile`, the profile the phone's board shows ("" is All).
    public var onlyProfile = false
    public var profile = ""
    public init(needsYou: Bool = true, finished: Bool = false, failed: Bool = true, topLevel: Bool = true, bots: Bool = true,
                children: ChildPush = .failed, onlyProfile: Bool = false, profile: String = "") {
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
        children = (try? c.decodeIfPresent(ChildPush.self, forKey: .children)) ?? nil ?? .failed
        onlyProfile = bool(.onlyProfile, false)
        profile = String(((try? c.decodeIfPresent(String.self, forKey: .profile)) ?? nil ?? "").prefix(200))
    }
    public func wants(_ k: PushKind) -> Bool {
        switch k { case .needsYou: needsYou; case .finished: finished; case .failed: failed }
    }
    /// Whether this phone gets `n`: its group's choice, then the profile when "Only the current profile's projects"
    /// is on (`profiles` are the board's; an unknown or empty profile is All).
    public func wants(_ n: PushNote, profiles: [BoardProfile]) -> Bool {
        if onlyProfile, let scope = profileScope(profiles, active: profile), !scope.contains(n.member) { return false }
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

/// The message that resumes a task carries its record from the Tasks list (docs/tasks.md): its first line names the task.
public func isTaskRecord(_ s: String?) -> Bool { s?.range(of: #"^\[[^\]\n]{1,40} · tr-[A-Za-z0-9-]{1,60}\]"#, options: .regularExpression) != nil }

extension BoardAgent {
    /// The chat's name for a notification: never a comment on a task, nor a task's record.
    public var noteTitle: String { title ?? (isTaskComment(prompt) || isTaskRecord(prompt) ? nil : prompt) ?? L("(untitled)") }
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
    if !isTaskComment(a.prompt), let m = (a.last ?? (isTaskRecord(a.prompt) ? nil : a.prompt)).map { pushShorten($0) }, !m.isEmpty { body += "\n" + m }
    return PushNote(cardId: a.id, kind: k, title: pushShorten(a.noteTitle, 80), body: body,
                    group: pushGroup(w), member: profileMemberKey(w))
}

/// One line, at most `n` characters, with "…" when cut.
public func pushShorten(_ s: String, _ n: Int = 160) -> String {
    let one = s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    return one.count <= n ? one : String(one.prefix(n - 1)).trimmingCharacters(in: .whitespaces) + "…"
}
