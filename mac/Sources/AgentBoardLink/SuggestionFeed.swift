import AgentBoardCore
import Foundation

/// Orca's suggested replies on the board, as both apps keep them (M6): the book of current suggestions (memory only)
/// and the reader that keeps one chat stream per watched chat on the board's OrcaLink connections. `sync` makes the
/// streams match the policy (`suggestionTargets`).
@MainActor
public final class SuggestionFeed {
    public private(set) var book = SuggestionBook()
    private var reader: SuggestionReader?
    private var wanted = -1
    private let links: LinkManager
    private let log: (String) -> Void
    /// Called when the book changes.
    public var onChange: () -> Void = {}

    public init(links: LinkManager, log: @escaping (String) -> Void) { self.links = links; self.log = log }

    /// The chat's current suggestion (none while it works or is blocked on a prompt).
    public func suggestion(for a: BoardAgent) -> PromptSuggestion? { book.suggestion(for: a) }

    /// Open chat streams right now (for the log and checks).
    public var streams: Int { reader?.count ?? 0 }

    /// Demo data: a fixed book, no streams.
    public func setDemo(_ b: SuggestionBook) {
        if b != book { book = b; onChange() }
    }

    /// The board read these chats working after their suggestion came: a new turn started.
    public func dropWorking(_ workspaces: [BoardWorkspace], readStartedAt: Int64) {
        if book.dropWorking(workspaces, readStartedAt: readStartedAt) { onChange() }
    }

    /// The person sent the chat a message (a reply field, the phone's chat): its suggestion answered the turn before.
    public func sent(_ sessionId: String) {
        if book.drop(sessionId) { log("suggestion on \(bareSessionId(sessionId).prefix(8)) dropped: a message was sent"); onChange() }
    }

    /// A frame of another stream of the chat (the phone's open chat) said something about its suggestion.
    public func note(_ sessionId: String, _ c: SuggestionChange, working: Bool?) {
        if c == .unchanged && working != true { return }
        if book.apply(sessionId, c, working: working, now: Int64(Date().timeIntervalSince1970 * 1000)) { onChange() }
    }

    /// Makes the chat streams match the policy, whether the board window shows or not (0.9.1: always on, so a
    /// suggestion is ready when the person looks): only chats on hosts whose OrcaLink advertises the capability;
    /// working chats, and chats that need the person or are done and unread within 10 minutes; chats with an open
    /// reply field (`pinned`) first; at most 12, newest first. Everything else is unsubscribed; a suggestion already
    /// received stays (`SuggestionBook`) while its chat is on the board. `visible`: the board's own chats (the host
    /// picker and the filters, not the search text).
    public func sync(_ visible: [VisibleWorkspace], pinned: Set<String>, now: Int64) {
        let capable = Set(links.all.filter(\.suggestionsReady).map(\.label))
        let targets = suggestionTargets(visible, capable: capable, pinned: pinned, now: now)
        let onBoard = Set(visible.flatMap(\.agents).compactMap { $0.orcaSessionId.map(bareSessionId) })
        if book.keep(onBoard) { onChange() }
        if reader == nil && targets.isEmpty { return }
        let r = reader ?? SuggestionReader(links: links) { [weak self] t, e in
            Task { @MainActor in self?.event(t, e) }
        }
        reader = r
        r.set(targets)
        if targets.count != wanted {
            wanted = targets.count
            let hosts = Set(targets.map(\.host)).sorted().joined(separator: ", ")
            log("suggestions: \(targets.count) chat\(targets.count == 1 ? "" : "s") wanted (cap \(SUGGESTION_SUBSCRIPTION_CAP))\(hosts.isEmpty ? "" : " on " + hosts)")
            let log = self.log
            Task { [weak r] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                log("suggestions: \(r?.count ?? 0) chat streams open")
            }
        }
    }

    public func stop() { reader?.stopAll() }

    private func event(_ t: SuggestionTarget, _ e: SuggestionEvent) {
        let before = book.suggestion(t.sessionId)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let changed: Bool
        switch e {
        case .frame(let c, let working, let latency):
            changed = book.apply(t.sessionId, c, working: working, now: now)
            if changed, let s = book.suggestion(t.sessionId), s.id != before?.id {
                log("suggestion on \(t.host) \(t.sessionId.prefix(8)): \(redactedSuggestion(s.text))\(latency.map { ", \($0) ms after the turn ended" } ?? ", cached by the host")")
            }
        case .ended:
            changed = false // the chat stays as the host left it: a new turn, a send or the host's null drops it
        }
        if changed {
            if before != nil, book.suggestion(t.sessionId) == nil { log("suggestion on \(t.host) \(t.sessionId.prefix(8)) dropped") }
            onChange()
        }
    }
}

/// Settings › Connection: which machines give suggested replies now, and which don't (they need OrcaLink and a host
/// that offers them).
public func suggestionSupportText(_ rows: [LinkStatus]) -> String {
    let yes = rows.filter(\.suggestionsReady).map(\.label)
    let no = rows.filter { !$0.suggestionsReady }.map(\.label)
    if rows.isEmpty { return L("No machines yet.") }
    if no.isEmpty { return L("Suggested replies come from: %@.", yes.joined(separator: ", ")) }
    if yes.isEmpty { return L("No machine gives suggested replies now: they need a machine on OrcaLink that offers them (%@).", no.joined(separator: ", ")) }
    return L("Suggested replies come from: %@. Not from: %@ (not on OrcaLink, or its Orca doesn't offer them).", yes.joined(separator: ", "), no.joined(separator: ", "))
}
