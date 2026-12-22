import Foundation

// Replying to a chat agent from its card: `orca agent send` and `orca agent wait`. Pure rules and parsers; the app
// runs the commands. Nothing here sends anything by itself: a send needs the person's explicit Send.

// MARK: Which cards get a reply

/// What a card offers for replying.
public enum ReplyAffordance: Equatable, Sendable {
    /// A terminal agent, or a chat without an Orca session id: no reply at all (`orca agent send` refuses terminals).
    case none
    /// Any other chat: "Reply…" in the ⋯ and right-click menu, and the keyboard key.
    case menu
    /// A chat whose turn finished and that is unread (the agent asked and stopped): a quiet "Reply" button in the
    /// card's state row, besides the menu and the key.
    case reply
    /// A chat that needs the person (waiting or blocked on its question tool or a permission prompt). A typed
    /// reply would only queue behind that prompt, so the card's quiet action is "Answer in Orca"; "Reply…" stays
    /// in the menu, and its field says the message will queue.
    case answerInOrca
}

/// A bot's own seat in a group chat: it takes messages through the group only, so nothing here sends it one (stop and
/// answers to its prompts still work). The web's twin is `groupMember` (linux/web/lib.js).
public func isGroupMember(_ sessionRef: String?) -> Bool { sessionRef.map { bareSessionId($0).hasPrefix("bot-group-member-") } ?? false }

public func canReply(_ a: BoardAgent) -> Bool { a.kind == .chat && orcaSessionRef(a) != nil && !isGroupMember(a.orcaSessionId) }

public func replyAffordance(_ a: BoardAgent, _ w: BoardWorkspace) -> ReplyAffordance {
    // Before `canReply`: a group member's prompt is still answered.
    guard a.kind == .chat, orcaSessionRef(a) != nil else { return .none }
    if isWaiting(a) { return .answerInOrca }
    guard canReply(a) else { return .none }
    if a.state == .done && !isFailed(a) && agentUnread(a, w) { return .reply }
    return .menu
}

/// The field's one-line note: a reply to a chat blocked on a prompt queues until the prompt is answered in Orca.
public func replyQueuesBehindPrompt(_ a: BoardAgent) -> Bool { isWaiting(a) }

// MARK: Sending

/// The text a send would carry: what the person typed, without leading and trailing blank space. Nil when nothing
/// is left (empty or whitespace-only text can't be sent).
public func replyText(_ typed: String) -> String? {
    let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    return t.isEmpty ? nil : t
}

/// `orca agent send` arguments (the runner adds `--json`). The id and the text go as `--id=` and `--text=`: a
/// positional text starting with `--` would be read as a flag (a reply "--now" must never steer the turn). Never
/// `--now`: a busy chat queues the message. `--environment` only for a paired host (`env` is not `local`), and
/// `--retry-request` only to replay a send whose answer was lost.
public func sendArgs(ref: String, text: String, env: String, retryRequest: String? = nil) -> [String] {
    var a = ["agent", "send", "--id=\(ref)", "--text=\(text)"]
    if !env.isEmpty && env != "local" { a += ["--environment", env] }
    if let r = retryRequest, !r.isEmpty { a += ["--retry-request", r] }
    return a
}

/// `orca agent wait` arguments, against the same host as the send.
public func waitArgs(requestId: String, env: String, timeout: Int) -> [String] {
    var a = ["agent", "wait", requestId, "--timeout", String(max(1, min(600, timeout)))]
    if !env.isEmpty && env != "local" { a += ["--environment", env] }
    return a
}

public enum SendResult: Equatable, Sendable {
    /// The chat took the message. `queued`: Orca queued it (`admitted_queued`) behind a running turn or a prompt.
    case accepted(requestId: String, queued: Bool)
    /// Nothing was sent (Orca refused or failed before sending): the text can be edited and sent again.
    case failed(String)
    /// The answer was lost, so the message may have been sent. With a request id it can be replayed with
    /// `--retry-request` (never sends twice); without one nobody can tell, and the person checks the chat.
    case lost(String, requestId: String?)
}

/// Reads an `orca agent send --json` answer. `stdout` empty or not JSON (the process died or timed out) is a lost
/// answer: it may have been sent.
public func parseSendResult(stdout: Data, stderr: Data = Data(), timedOut: Bool = false) -> SendResult {
    let errText = String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let j = JSON.parse(stdout), j["ok"].raw is Bool else {
        if timedOut { return .lost(L("Orca did not answer in time."), requestId: nil) }
        return .lost(errText.isEmpty ? L("Orca did not answer.") : String(errText.prefix(300)), requestId: nil)
    }
    if j["ok"].bool {
        let r = j["result"]
        let rid = r["receipt"]["requestId"].optString ?? r["mutation"]["requestId"].optString ?? r["requestId"].optString
        let status = r["status"].string
        if status == "accepted" || (status.isEmpty && !r["receipt"].isNull) {
            if let rid { return .accepted(requestId: rid, queued: r["receipt"]["delivery"].string.contains("queued")) }
            // Accepted with no request id to wait on: still sent.
            return .accepted(requestId: "", queued: r["receipt"]["delivery"].string.contains("queued"))
        }
        let shown = status.isEmpty ? "unknown" : status
        return .failed(L("Orca did not take the message (%@).", shown))
    }
    let e = j["error"]
    let msg = e["message"].optString ?? L("Orca CLI error")
    let code = e["code"].string
    let data = e["data"]
    // A replay Orca can't run: the first send may or may not have happened.
    if code == "retry_not_replayable" { return .lost(msg, requestId: nil) }
    if data["effectsApplied"].raw as? Bool == false { return .failed(msg) }
    if code == "request_mismatch" || code == "invalid_argument" { return .failed(msg) }
    // A failure that carries the request id and doesn't say nothing happened: the send may have gone through.
    if let rid = data["requestId"].optString ?? data["orchestrationRequestId"].optString { return .lost(msg, requestId: rid) }
    return .failed(msg)
}

// MARK: Waiting

public enum WaitResult: Equatable, Sendable {
    /// The turn that took the message ended (`outcome`: success, failure…).
    case done(outcome: String?)
    /// The message joined a turn another message opened.
    case shared
    /// Still queued (`stage: queued`) or running when the wait ran out.
    case timedOut(queued: Bool)
    /// Orca can't tell which turn handled it.
    case unproven
    /// The chat's conversation was replaced before the message ran.
    case fenced
    /// The agent refused the message before any turn: it never reached the agent.
    case refused
    case unknown(String)

    /// The message is still waiting in the chat's queue.
    public var queued: Bool { if case .timedOut(let q) = self { return q } else { return false } }
    /// A turn took the message.
    public var taken: Bool {
        switch self { case .done, .shared: true; case .timedOut(let q): !q; default: false }
    }
    /// The message never reached the agent: the text goes back into the field.
    public var notDelivered: Bool { self == .refused || self == .fenced }
}

/// Reads an `orca agent wait --json` answer; nil when there is no usable answer.
public func parseWaitResult(stdout: Data) -> WaitResult? {
    guard let j = JSON.parse(stdout), j["ok"].bool else { return nil }
    let r = j["result"]
    switch r["status"].string {
    case "done": return .done(outcome: r["outcome"].optString)
    case "shared": return .shared
    case "timed_out": return .timedOut(queued: r["stage"].string == "queued")
    case "unproven": return .unproven
    case "fenced": return .fenced
    case "refused": return .refused
    case let s: return .unknown(s)
    }
}

// MARK: The reply field's state

/// A send whose answer was lost: it can only be replayed, with this request id and exactly this text.
public struct PendingRetry: Equatable, Sendable {
    public var requestId: String
    public var text: String
    public init(requestId: String, text: String) { self.requestId = requestId; self.text = text }
}

/// One open reply field. It lives in the store, keyed by the card's agent id, so the typed text survives the card
/// scrolling out of the lazy board, a refresh, or a failed send.
public struct ReplyDraft: Equatable, Sendable {
    public var text: String
    public var sending = false
    /// The last failure, shown inline under the field.
    public var error: String?
    /// Set after a lost answer that carries a request id: the field is read-only and Send becomes Retry.
    public var pendingRetry: PendingRetry?
    /// The suggestion the text came from, if any (0.9.0): an untouched one that went stale is never sent.
    public var seed: SuggestionSeed?
    public init(text: String = "") { self.text = text }

    public var editable: Bool { !sending && pendingRetry == nil }
    public var canSend: Bool { !sending && (pendingRetry != nil || (replyText(text) != nil && !outdated)) }

    /// The send to run for an explicit Send (nil when there is nothing to send): the same text and request id
    /// again after a lost answer, else the trimmed text.
    public func request(ref: String, env: String) -> (args: [String], text: String)? {
        guard canSend else { return nil }
        if let p = pendingRetry { return (sendArgs(ref: ref, text: p.text, env: env, retryRequest: p.requestId), p.text) }
        guard let t = replyText(text) else { return nil }
        return (sendArgs(ref: ref, text: t, env: env), t)
    }

    /// Applies a send's answer. Returns true when the chat took the message (the field closes); otherwise the text
    /// stays in the field with the error.
    @discardableResult
    public mutating func finish(_ r: SendResult, sentText: String) -> Bool {
        sending = false
        switch r {
        case .accepted:
            error = nil; pendingRetry = nil
            return true
        case .failed(let m):
            pendingRetry = nil
            error = m
        case .lost(let m, let rid?):
            pendingRetry = PendingRetry(requestId: rid, text: sentText)
            text = sentText
            error = L("%@ The message may have been sent: Retry asks Orca again and never sends it twice.", m)
        case .lost(let m, nil):
            pendingRetry = nil
            error = L("%@ Orca can't tell whether the message was sent: check the chat before sending it again.", m)
        }
        return false
    }
}

/// "Sent 14:32" / "Queued 14:32" on a card after a reply.
public struct ReplyMark: Equatable, Sendable {
    /// When the chat took the message (or when a queued one was taken), ms since 1970.
    public var at: Int64
    public var queued: Bool
    public var requestId: String
    public init(at: Int64, queued: Bool, requestId: String) { self.at = at; self.queued = queued; self.requestId = requestId }

    /// "Sent" shows a short while, then the card is back to normal. "Queued" stays while the message waits, at most
    /// half an hour.
    public func visible(now: Int64) -> Bool {
        now - at < (queued ? REPLY_QUEUED_MS : REPLY_SENT_MS)
    }

    /// After a wait: queued until a turn takes the message, then "Sent" from that moment.
    public mutating func apply(_ w: WaitResult, now: Int64) {
        if w.queued { queued = true }
        else if w.taken && queued { queued = false; at = now }
    }
}

public let REPLY_SENT_MS: Int64 = 12_000
public let REPLY_QUEUED_MS: Int64 = 30 * 60_000

/// "14:32" in the person's locale.
public func clockTime(_ ms: Int64) -> String {
    let f = DateFormatter()
    f.locale = Locale.current
    f.dateStyle = .none
    f.timeStyle = .short
    return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
}
