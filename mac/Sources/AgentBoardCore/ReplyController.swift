import Foundation

// The board's reply fields and what a send does next, shared by both apps (M6): which fields are open and their
// text, the keyboard focus, "Sent 14:32" / "Queued 14:32", following a send with `orca agent wait`, and the text
// back in the field when the chat refused it. The send route is `ReplySending` (the Orca CLI on both apps; demo data
// fakes it). Nothing is ever sent without an explicit `send`.

/// How a reply reaches the chat: `orca agent send` and `orca agent wait`.
public protocol ReplySending: Sendable {
    func send(_ args: [String], to a: BoardAgent) async -> SendResult
    /// The wait's answer; nil when there is no usable answer (the follow stops).
    func wait(_ args: [String], timeout: Int) async -> WaitResult?
    /// Whether an accepted send is followed with `agent wait` (not for demo data).
    var follows: Bool { get }
}

/// Both apps: the Orca CLI (`--json` answers parsed by `parseSendResult` / `parseWaitResult`).
public struct CliReplySender: ReplySending {
    public let runner: CliRunner
    public init(runner: CliRunner) { self.runner = runner }
    public func send(_ args: [String], to a: BoardAgent) async -> SendResult {
        let raw = await runner.runRaw(args, timeout: 45)
        return raw.startError.map { .failed($0) } ?? parseSendResult(stdout: raw.stdout, stderr: raw.stderr, timedOut: raw.timedOut)
    }
    public func wait(_ args: [String], timeout: Int) async -> WaitResult? {
        // Outside the runner's limit: a long wait must not hold up the board's polling.
        parseWaitResult(stdout: await runner.runRaw(args, timeout: TimeInterval(timeout + 20), gated: false).stdout)
    }
    public var follows: Bool { true }
}

/// Demo data: a simulated send after 600 ms. `AGENTBOARD_DEMO_SEND_FAIL=1` makes it a refusal (for screenshots).
public struct DemoReplySender: ReplySending {
    public var fail: Bool
    public init(fail: Bool = ProcessInfo.processInfo.environment["AGENTBOARD_DEMO_SEND_FAIL"] == "1") { self.fail = fail }
    public func send(_ args: [String], to a: BoardAgent) async -> SendResult {
        try? await Task.sleep(nanoseconds: 600_000_000)
        return fail ? .failed(L("Demo data: no chat %@ on this Orca.", orcaSessionRef(a) ?? "")) : .accepted(requestId: "", queued: replyQueuesBehindPrompt(a))
    }
    public func wait(_ args: [String], timeout: Int) async -> WaitResult? { nil }
    public var follows: Bool { false }
}

/// The reply field that takes the keyboard focus, and a counter that changes on every request.
public struct ReplyFocus: Equatable, Sendable {
    public var id: String
    public var token: Int
    /// The field opened with a suggestion: select all of it, so typing replaces it.
    public var selectAll = false
    public init(id: String, token: Int, selectAll: Bool = false) { self.id = id; self.token = token; self.selectAll = selectAll }
}

@MainActor
public final class ReplyController {
    /// Open reply fields by card agent id. The text lives here, so it survives scrolling, refreshes and failures.
    public private(set) var drafts: [String: ReplyDraft] = [:]
    /// "Sent 14:32" / "Queued 14:32" after a reply, by card agent id (see `mark` for what shows now).
    public private(set) var marks: [String: ReplyMark] = [:]
    public private(set) var focus: ReplyFocus?
    /// Bumped each time the controller itself replaces a field's text (a prefill, Tab, the text back after a refusal),
    /// by agent id: an interface that keeps its own copy of the text while the person types takes it then.
    public private(set) var textRevs: [String: Int] = [:]
    /// The chat title of each open field, for the banner that keeps a draft whose chat closed.
    private var titles: [String: String] = [:]
    /// The send each card's `agent wait` follows (a newer send to the same chat takes over).
    private var following: [String: String] = [:]

    /// The send route now (nil: no Orca CLI).
    public var sender: () -> ReplySending?
    /// Reads Orca again (after a send, and when a queued reply is taken).
    public var refresh: () async -> Void
    /// Called after every change.
    public var onChange: () -> Void
    /// Called when a chat took a reply (sent or queued): its suggestion answered the turn before.
    public var onSent: (BoardAgent) -> Void = { _ in }
    public var clock: () -> Int64

    public init(sender: @escaping () -> ReplySending?, refresh: @escaping () async -> Void = {}, onChange: @escaping () -> Void = {},
                clock: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        self.sender = sender; self.refresh = refresh; self.onChange = onChange; self.clock = clock
    }

    /// Chats with an open field: their suggestions stay subscribed first.
    public var pinned: Set<String> { Set(drafts.keys) }

    /// Opens the reply field on a chat card (or focuses the one already open, keeping its text). With `prefill` (the
    /// card's suggestion line, the switcher's reply key), an empty field takes the suggestion, all selected so typing
    /// replaces it; only while that suggestion is still the chat's `current` one. False for a card that takes no reply.
    @discardableResult
    public func open(_ a: BoardAgent, prefill: PromptSuggestion? = nil, current: PromptSuggestion?) -> Bool {
        guard canReply(a) else { return false }
        var select = false
        if let p = prefill, p == current, replyText(drafts[a.id]?.text ?? "") == nil, drafts[a.id]?.editable ?? true {
            drafts[a.id] = ReplyDraft(prefill: p)
            textRevs[a.id, default: 0] += 1
            select = true
        } else if drafts[a.id] == nil {
            drafts[a.id] = ReplyDraft()
        }
        titles[a.id] = a.title ?? a.prompt ?? L("(untitled)")
        focus = ReplyFocus(id: a.id, token: (focus?.token ?? 0) + 1, selectAll: select)
        onChange()
        return true
    }

    /// What the person typed (ignored while the field is read-only: sending, or a lost answer waiting for Retry).
    public func setText(_ id: String, _ text: String) {
        guard var d = drafts[id], d.editable, d.text != text else { return }
        d.text = text
        drafts[id] = d
        onChange()
    }

    /// Tab in an empty field: it takes the ghost suggestion (nothing is sent). False when there is none.
    @discardableResult
    public func acceptGhost(_ id: String, current: PromptSuggestion?) -> Bool {
        guard var d = drafts[id], d.acceptGhost(current) else { return false }
        drafts[id] = d
        textRevs[id, default: 0] += 1
        onChange()
        return true
    }

    /// Esc or Cancel: closes the field and drops its text. Not while a send runs (false then).
    @discardableResult
    public func cancel(_ id: String) -> Bool {
        guard let d = drafts[id], !d.sending else { return false }
        drafts[id] = nil
        titles = titles.filter { drafts[$0.key] != nil }
        if focus?.id == id { focus = nil }
        onChange()
        return true
    }

    /// Reply fields with text whose chat is no longer on the board: the banner keeps their text.
    public func orphans(_ snap: BoardSnapshot, loaded: Bool) -> [OrphanReply] {
        orphanReplies(drafts, titles: titles, snap, loaded: loaded)
    }

    /// The mark to draw on a card now, if any.
    public func mark(_ id: String, now: Int64) -> ReplyMark? {
        guard let m = marks[id], m.visible(now: now) else { return nil }
        return m
    }

    /// The chats' suggestions changed: fields seeded from one that is no longer current become outdated.
    public func suggestionsChanged(_ snap: BoardSnapshot, current: (BoardAgent) -> PromptSuggestion?) {
        guard drafts.contains(where: { $0.value.seed != nil }) else { return }
        var changed = false
        for w in snap.workspaces {
            for a in w.agents where drafts[a.id]?.seed != nil {
                let before = drafts[a.id]
                drafts[a.id]?.suggestionChanged(current(a))
                if drafts[a.id] != before { changed = true }
            }
        }
        if changed { onChange() }
    }

    /// Sends the field's text, only from an explicit Send (button or Enter). On success the field closes and the card
    /// shows "Sent" or "Queued"; on failure the text stays with the error. Nil when there was nothing to send (an empty
    /// field, a send running, or an untouched suggestion that went stale: `ReplyDraft.outdated`).
    @discardableResult
    public func send(_ a: BoardAgent, in w: BoardWorkspace) async -> SendResult? {
        guard var d = drafts[a.id], let ref = orcaSessionRef(a), let req = d.request(ref: ref, env: w.env) else { return nil }
        d.sending = true
        d.error = nil
        drafts[a.id] = d
        onChange()
        let route = sender()
        let result = await route?.send(req.args, to: a) ?? .failed(L("Orca CLI not found"))
        var now = drafts[a.id] ?? d
        if now.finish(result, sentText: req.text), case .accepted(let rid, let queued) = result {
            drafts[a.id] = nil
            titles[a.id] = nil
            if focus?.id == a.id { focus = nil }
            onSent(a)
            let mark = ReplyMark(at: clock(), queued: queued, requestId: rid)
            marks[a.id] = mark
            if !queued { expireMark(a.id, mark) }
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                await self?.refresh()
            }
            if !rid.isEmpty, let route, route.follows {
                following[a.id] = rid
                Task { await self.follow(a, env: w.env, text: req.text, mark: mark, via: route) }
            }
        } else {
            if now.text != d.text { textRevs[a.id, default: 0] += 1 }
            drafts[a.id] = now
        }
        onChange()
        return result
    }

    /// `orca agent wait` after a send: "Queued" while the message waits, "Sent" once a turn takes it, and the text
    /// back in the field when the chat refused it. Never sends again.
    private func follow(_ a: BoardAgent, env: String, text: String, mark start: ReplyMark, via route: ReplySending) async {
        var mark = start
        let began = Date()
        var timeout = 15
        while Date().timeIntervalSince(began) < Double(REPLY_QUEUED_MS / 1000) {
            let answer = await route.wait(waitArgs(requestId: mark.requestId, env: env, timeout: timeout), timeout: timeout)
            guard following[a.id] == mark.requestId, let w = answer else { return }
            if w.notDelivered {
                following[a.id] = nil
                marks[a.id] = nil
                var d = drafts[a.id] ?? ReplyDraft(text: text)
                if replyText(d.text) == nil { d.text = text; textRevs[a.id, default: 0] += 1 }
                d.error = w == .refused ? L("The chat refused the message: it never reached the agent.")
                                        : L("The chat's conversation was replaced before the message ran.")
                drafts[a.id] = d
                titles[a.id] = titles[a.id] ?? a.title ?? a.prompt ?? L("(untitled)")
                onChange()
                return
            }
            let wasQueued = mark.queued
            mark.apply(w, now: clock())
            // A "Sent" mark that already expired stays gone; "Queued" (or Queued -> Sent) shows.
            if mark.queued || wasQueued || marks[a.id] != nil { marks[a.id] = mark; onChange() }
            if wasQueued && !mark.queued { expireMark(a.id, mark); await refresh() }
            if !w.queued { break }
            timeout = 60
        }
        if following[a.id] == mark.requestId { following[a.id] = nil }
    }

    private func expireMark(_ id: String, _ mark: ReplyMark) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(REPLY_SENT_MS) * 1_000_000)
            guard let self, self.marks[id] == mark else { return }
            self.marks[id] = nil
            self.onChange()
        }
    }
}
