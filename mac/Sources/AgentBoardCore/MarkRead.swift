import Foundation

// "Mark workspace as read": what makes a card unread in Orca, and the calls that clear it. Orca keeps two marks:
// the workspace's flag (`worktree.ps` `unread`, cleared by `orca worktree set --read`) and each chat's or agent's
// read cutoff on the host that runs it (`agents[].activity.unread`, cleared by `agentActivity.setRead`, which Orca's
// window and phone send when a chat is viewed; the CLI has no command for it). The board clears both.

/// `agentActivity.setRead {paneKeys, read: true}` → `{applied}`, on the host that runs the agents.
public struct ChatReadRequest: Equatable, Sendable {
    public static let method = "agentActivity.setRead"
    /// Orca takes at most 500 pane keys per call.
    public static let maxPanes = 500
    public var paneKeys: [String]
    public var params: [String: Any] { ["paneKeys": paneKeys, "read": true] }
}

/// Every agent pane in the workspace (the whole workspace is read, not only the panes the board saw as unread);
/// nil when it has none.
public func chatReadRequest(_ w: BoardWorkspace) -> ChatReadRequest? {
    var seen = Set<String>()
    let keys = w.agents.compactMap(\.paneKey).filter { !$0.isEmpty && seen.insert($0).inserted }
    return keys.isEmpty ? nil : ChatReadRequest(paneKeys: Array(keys.prefix(ChatReadRequest.maxPanes)))
}

/// Marks the workspace read: its flag through the CLI, then its chats through `o.readChats`. The toast says what
/// happened; a chat read that failed leaves a warning (the workspace flag is cleared, its chats are not).
public func markWorkspaceRead(_ w: BoardWorkspace, cli: CliRunner?, via o: OrcaOpening?) async -> (ok: Bool, toast: BoardToast) {
    let name = "\(w.repo)/\(w.name)"
    guard let sel = w.selector, let cli else { return (false, BoardToast(L("Could not mark %@ read: %@", name, L("Orca CLI not found")), .danger)) }
    let r = await cli.run(["worktree", "set", "--environment", w.env, "--worktree", sel, "--read"])
    if let e = r.error { return (false, BoardToast(L("Could not mark %@ read: %@", name, e), .danger)) }
    if let req = chatReadRequest(w) {
        let e: String? = if let o { await o.readChats(req, in: w) } else { L("no connection to Orca") }
        if let e { return (false, BoardToast(L("Marked %@ read, but its chats stay unread: %@", name, e), .warning)) }
    }
    return (true, BoardToast(L("Marked %@ read", name), .success))
}
