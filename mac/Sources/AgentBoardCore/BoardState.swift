import Foundation

// Small board-state rules the apps share: finding an agent, the keyboard selection's card and group moves, and the
// replies whose chat left the board.

/// The agent with this card id, and its workspace.
public func findAgent(id: String, in snap: BoardSnapshot) -> (BoardAgent, BoardWorkspace)? {
    for w in snap.workspaces { if let a = w.agents.first(where: { $0.id == id }) { return (a, w) } }
    return nil
}

/// The agent with this Orca session (`orca_session_id:…` or the bare id), and its workspace.
public func findAgent(orcaSession id: String, in snap: BoardSnapshot) -> (BoardAgent, BoardWorkspace)? {
    for w in snap.workspaces { for a in w.agents where orcaSessionRef(a) == id || a.orcaSessionId == id { return (a, w) } }
    return nil
}

/// The agent behind a switcher key (`agent:<id>`).
public func findAgent(switcherKey key: String, in snap: BoardSnapshot) -> (BoardAgent, BoardWorkspace)? {
    for w in snap.workspaces { for a in w.agents where recentKey(agent: a.id) == key { return (a, w) } }
    return nil
}

/// The selected card's agent and workspace (with all its agents), when the selection is a card still on the board.
public func selectedCard(_ selection: NavStop?, _ f: Family) -> (BoardAgent, BoardWorkspace)? {
    guard case .card(let aid, let wid) = selection, let w = f.byId[wid], let a = w.agents.first(where: { $0.id == aid }) else { return nil }
    return (a, w)
}

/// ← / →: on a group header, collapse or expand it; on a card in a group, ← collapses its group. The group to change
/// (the selection then moves to its header), or nil when the key does nothing.
public func collapseOrExpand(_ selection: NavStop?, stops: [NavStop], open: Bool) -> String? {
    guard let sel = selection, let key = groupOf(sel, in: stops) else { return nil }
    if !sel.isGroup && open { return nil }
    return key
}

/// A reply with text whose chat is no longer on the board (it closed, or its host went away).
public struct OrphanReply: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var text: String
    public var error: String?
}

/// The banner above the cards keeps these replies' text until the person copies or discards it. `titles`: each open
/// field's chat title, kept when the field opened.
public func orphanReplies(_ replies: [String: ReplyDraft], titles: [String: String], _ snap: BoardSnapshot, loaded: Bool) -> [OrphanReply] {
    guard loaded, !replies.isEmpty else { return [] }
    let ids = Set(snap.workspaces.flatMap { $0.agents.map(\.id) })
    return replies.filter { !ids.contains($0.key) && !$0.value.sending && replyText($0.value.text) != nil }
        .map { OrphanReply(id: $0.key, title: titles[$0.key] ?? L("(untitled)"), text: $0.value.text, error: $0.value.error) }
        .sorted { $0.id < $1.id }
}
