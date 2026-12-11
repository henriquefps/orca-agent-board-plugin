import Foundation

// Orca's suggested next reply on the board's cards (0.9.0). Pure rules: which chats the board subscribes to (cost is
// one small model request per turn that ends while subscribed, so the set is small and bounded), when a suggestion
// is stale, and the reply field's ghost text. The app runs the subscriptions (AgentBoardLink.SuggestionReader).

/// The suggestion Orca's composer would show for one chat: `promptSuggestion {id, text}` on `agentSession.subscribe`.
/// Memory only, never logged beyond a redacted head, never persisted.
public struct PromptSuggestion: Equatable, Sendable {
    public var id: String
    public var text: String
    /// When the board received it, ms since 1970.
    public var receivedAt: Int64
    public init(id: String, text: String, receivedAt: Int64) { self.id = id; self.text = text; self.receivedAt = receivedAt }
}

// MARK: Which chats to subscribe to

public let SUGGESTION_SUBSCRIPTION_CAP = 12
/// A chat that needs the person or is done and unread stays subscribed this long after its last activity.
public let SUGGESTION_IDLE_MS: Int64 = 10 * 60_000

/// One chat the board would read suggestions from: its host and Orca session id (no prefix).
public struct SuggestionTarget: Hashable, Sendable {
    public var host: String
    public var sessionId: String
    public init(host: String, sessionId: String) { self.host = host; self.sessionId = sessionId }
}

/// When the board is a reader at all: the setting is on and someone can see a suggestion (the board window is
/// visible, or the quick switcher is open).
public struct SuggestionScope: Equatable, Sendable {
    public var enabled: Bool
    public var boardVisible: Bool
    public var switcherOpen: Bool
    public init(enabled: Bool, boardVisible: Bool, switcherOpen: Bool) {
        self.enabled = enabled; self.boardVisible = boardVisible; self.switcherOpen = switcherOpen
    }
    public var active: Bool { enabled && (boardVisible || switcherOpen) }
}

/// Why a chat is worth a reader now; nil when it is not.
/// - working: the board must be attached when the turn ends (Claude only suggests for turns that end with a reader);
/// - needs the person, or done and unread, within `SUGGESTION_IDLE_MS` of its last activity: the host keeps the last
///   suggestion, so a reader picks it up.
/// A read chat, an idle one, a terminal, a chat without an Orca session id, or a host's stale cards: no reader.
public func suggestionWorth(_ a: BoardAgent, _ w: BoardWorkspace, now: Int64) -> Bool {
    guard a.kind == .chat, orcaSessionRef(a) != nil, w.staleSince == nil else { return false }
    if a.state == .working { return true }
    let recent = now - a.updatedAt < SUGGESTION_IDLE_MS
    if isWaiting(a) { return recent }
    if a.state == .done && !isFailed(a) && agentUnread(a, w) { return recent }
    return false
}

/// The chats to subscribe to, at most `cap`, newest activity first. `pinned`: agent ids with an open reply field,
/// first (their suggestion must stay fresh while the person writes). Only hosts in `capable` (OrcaLink up and the
/// host advertises `agent-session.prompt-suggestions.v1`), only the chats the board shows (`visible`: the host picker
/// and the filters already applied).
public func suggestionTargets(_ visible: [VisibleWorkspace], scope: SuggestionScope, capable: Set<String>, pinned: Set<String> = [],
                              now: Int64, cap: Int = SUGGESTION_SUBSCRIPTION_CAP) -> [SuggestionTarget] {
    guard scope.active, cap > 0 else { return [] }
    var seen = Set<String>()
    var rows: [(t: SuggestionTarget, pinned: Bool, at: Int64)] = []
    for v in visible where capable.contains(v.ws.host) {
        for a in v.agents {
            guard let sid = a.orcaSessionId.map(bareSessionId), !sid.isEmpty, !seen.contains(sid) else { continue }
            let pin = pinned.contains(a.id) && a.kind == .chat && v.ws.staleSince == nil
            guard pin || suggestionWorth(a, v.ws, now: now) else { continue }
            seen.insert(sid)
            rows.append((SuggestionTarget(host: v.ws.host, sessionId: sid), pin, a.updatedAt))
        }
    }
    rows.sort { $0.pinned != $1.pinned ? $0.pinned : $0.at != $1.at ? $0.at > $1.at : $0.t.sessionId < $1.t.sessionId }
    return rows.prefix(cap).map(\.t)
}

/// An Orca session id without the `orca_session_id:` prefix (what `agentSession.subscribe` takes).
public func bareSessionId(_ id: String) -> String {
    let t = id.trimmingCharacters(in: .whitespaces)
    return t.hasPrefix(ORCA_SESSION_PREFIX) ? String(t.dropFirst(ORCA_SESSION_PREFIX.count)) : t
}

// MARK: Freshness

/// What one frame of a chat's stream says about its suggestion.
public enum SuggestionChange: Equatable, Sendable {
    /// The frame does not mention it: keep what there is.
    case unchanged
    /// `promptSuggestion: null` (turn start, none cached, chat closed): drop it.
    case cleared
    case set(id: String, text: String)
}

/// The board's suggestions by session id, with the rules that keep them fresh: a `null` or a new turn drops one;
/// a subscription that ends drops its chat's (without a reader nobody would see the next turn start).
public struct SuggestionBook: Equatable, Sendable {
    public private(set) var bySession: [String: PromptSuggestion] = [:]
    public init() {}

    public func suggestion(_ sessionId: String?) -> PromptSuggestion? { sessionId.flatMap { bySession[bareSessionId($0)] } }

    /// Applies a frame's change; true when the book changed.
    @discardableResult
    public mutating func apply(_ sessionId: String, _ c: SuggestionChange, working: Bool? = nil, now: Int64) -> Bool {
        let sid = bareSessionId(sessionId)
        let before = bySession[sid]
        switch c {
        case .unchanged: break
        case .cleared: bySession[sid] = nil
        case .set(let id, let text):
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { bySession[sid] = nil }
            else if before?.id != id || before?.text != t { bySession[sid] = PromptSuggestion(id: id, text: t, receivedAt: now) }
        }
        // A frame saying the chat works again is a new turn: whatever was suggested answers the previous one.
        if working == true, case .unchanged = c { bySession[sid] = nil }
        return bySession[sid] != before
    }

    /// Keeps only these sessions (the others' subscriptions ended); true when something was dropped.
    @discardableResult
    public mutating func keep(_ sessions: Set<String>) -> Bool {
        let n = bySession.count
        bySession = bySession.filter { sessions.contains($0.key) }
        return bySession.count != n
    }

    /// The board read the chat working after the suggestion came: a new turn started. Drops those suggestions; true
    /// when something was dropped. `readStartedAt`: when that read began (a read that began before the suggestion
    /// arrived may still show the turn that produced it).
    @discardableResult
    public mutating func dropWorking(_ workspaces: [BoardWorkspace], readStartedAt: Int64) -> Bool {
        var dropped = false
        for w in workspaces {
            for a in w.agents where a.state == .working {
                guard let sid = a.orcaSessionId.map(bareSessionId), let s = bySession[sid], s.receivedAt < readStartedAt else { continue }
                bySession[sid] = nil
                dropped = true
            }
        }
        return dropped
    }

    public mutating func removeAll() { bySession = [:] }
}

/// Where a card shows its suggestion: the quiet "↳ text" line under its meta row, only on chats that are not blocked
/// on a prompt (those keep "Answer in Orca"; their suggestion shows only inside the Reply… field), and only while
/// no reply field is open (the field shows it as ghost text).
public func showsSuggestionLine(_ a: BoardAgent, _ w: BoardWorkspace, suggestion: PromptSuggestion?, replyOpen: Bool) -> Bool {
    suggestion != nil && !replyOpen && canReply(a) && !isWaiting(a) && a.state != .working && w.staleSince == nil
}

/// The redacted head of a suggestion for logs: two words and the length, never the text.
public func redactedSuggestion(_ text: String) -> String {
    let words = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" })
    let head = words.prefix(2).map { $0.count > 16 ? String($0.prefix(16)) : String($0) }.joined(separator: " ")
    return "“\(head) …” (\(text.count) chars)"
}

// MARK: The reply field

/// The suggestion a reply field's text came from (prefilled from the card line, or accepted with Tab).
public struct SuggestionSeed: Equatable, Sendable {
    public var id: String
    public var text: String
    /// The chat moved on (the suggestion was dropped or replaced) while the field was open.
    public var stale = false
    public init(id: String, text: String) { self.id = id; self.text = text }
}

extension ReplyDraft {
    /// A field opened from a suggestion: its text, all of it selected so typing replaces it.
    public init(prefill s: PromptSuggestion) {
        self.init(text: s.text)
        seed = SuggestionSeed(id: s.id, text: s.text)
    }

    /// The text is still an untouched suggestion that no longer answers the chat's last turn: never send it.
    public var outdated: Bool { seed.map { $0.stale && text == $0.text } ?? false }

    /// The ghost text to draw in the empty field: the chat's current suggestion, like Orca's composer.
    public func ghost(_ current: PromptSuggestion?) -> String? {
        guard let s = current, text.isEmpty, editable else { return nil }
        return s.text
    }

    /// Tab on the ghost text: the field takes the suggestion (nothing is sent).
    @discardableResult
    public mutating func acceptGhost(_ current: PromptSuggestion?) -> Bool {
        guard let s = current, ghost(s) != nil else { return false }
        text = s.text
        seed = SuggestionSeed(id: s.id, text: s.text)
        return true
    }

    /// The chat's suggestion changed (a new one, or none): a field seeded from another one is outdated from now on.
    public mutating func suggestionChanged(_ current: PromptSuggestion?) {
        guard var s = seed, !s.stale, current?.id != s.id else { return }
        s.stale = true
        seed = s
    }
}
