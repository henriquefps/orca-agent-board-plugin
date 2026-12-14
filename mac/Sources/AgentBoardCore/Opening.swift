import Foundation

// Opening an agent in this computer's Orca window: which calls (select the chat's tab, switch the window to the
// workspace, `worktree activate`), in which order, and what the toast says. The calls go through `OrcaOpening`, which
// each app implements (Mac: the runtime socket, OrcaLink for a paired server's tab, the CLI).

/// How a toast reads: its edge colour, and how long it stays.
public enum ToastTone: Sendable, Equatable { case info, success, warning, danger }

/// A short message at the bottom of the board, as data.
public struct BoardToast: Equatable, Sendable {
    public var text: String
    public var tone: ToastTone
    public init(_ text: String, _ tone: ToastTone) { self.text = text; self.tone = tone }
}

/// Seconds a toast stays: errors longer.
public func toastSeconds(_ tone: ToastTone) -> Int { tone == .danger ? 6 : 3 }

/// The calls that open an agent; each app implements them.
public protocol OrcaOpening: Sendable {
    /// `terminal.reveal` over this computer's runtime socket (an agent's pane, or a workspace focus).
    func reveal(_ target: RevealTarget) async -> RevealOutcome
    /// `session.tabs.activate`: this computer's chats over its runtime socket, a paired server's over its OrcaLink
    /// (`.windowPicksTab`, not sent, when that server advertises `ChatTabRequest.serverLayoutCapability`).
    func selectTab(_ request: ChatTabRequest, in w: BoardWorkspace) async -> TabSelectOutcome
    /// `orca worktree activate` for one of this computer's workspaces; true when it worked.
    func activateWorktree(env: String, selector: String) async -> Bool
    /// `agentActivity.setRead` on the host that runs the agents: this computer's over its runtime socket, a paired
    /// server's over its OrcaLink. Nil when applied, else why not.
    func readChats(_ request: ChatReadRequest, in w: BoardWorkspace) async -> String?
}

/// What opening did: whether Orca opened it, the toast, the reply for Settings' About line (nil: unchanged), and
/// whether to bring Orca to the front (when the setting asks for it).
public struct OpenResult: Equatable, Sendable {
    public var opened: Bool
    public var toast: BoardToast
    public var lastReveal: String?
    public var activate: Bool
    public init(opened: Bool, toast: BoardToast, lastReveal: String?, activate: Bool) {
        self.opened = opened; self.toast = toast; self.lastReveal = lastReveal; self.activate = activate
    }
}

/// The switcher's Recent key an open remembers: `remember`, else the agent, else the workspace.
public func openRecentKey(agent a: BoardAgent?, workspace w: BoardWorkspace, remember: String? = nil) -> String {
    remember ?? a.map { recentKey(agent: $0.id) } ?? recentKey(workspace: w.id)
}

/// Opens the agent (or the workspace's newest agent) in this computer's Orca window.
/// - A chat: selects its tab and switches the window to its workspace (`openChat`).
/// - A terminal agent: reveals its pane; on failure, this computer's workspaces fall back to `worktree activate`.
/// - No agent to reveal: `worktree activate` (this computer), else a workspace focus.
public func openAgent(_ a: BoardAgent?, in w: BoardWorkspace, via o: OrcaOpening) async -> OpenResult {
    let name = "\(w.repo)/\(w.name)"
    if let req = chatTabRequest(workspace: w, agent: a) { return await openChat(req, in: w, via: o) }
    func activated() -> OpenResult {
        OpenResult(opened: true, toast: BoardToast(L("Opened in Orca: %@", name), .success), lastReveal: "worktree activate", activate: true)
    }
    if let target = revealTarget(workspace: w, agent: a) {
        let out = await o.reveal(target)
        if out.ok {
            return OpenResult(opened: true, toast: BoardToast(L("Opened in Orca: %@", w.floating ? L("floating workspace") : name), .success),
                              lastReveal: out.summary, activate: true)
        }
        if w.env == "local", let sel = w.selector, await o.activateWorktree(env: w.env, selector: sel) { return activated() }
        return OpenResult(opened: false, toast: BoardToast(L("Could not open %@ agent in this window: %@", w.host, out.summary), .danger),
                          lastReveal: out.summary, activate: false)
    }
    if w.env == "local", let sel = w.selector, await o.activateWorktree(env: w.env, selector: sel) { return activated() }
    // No agent to reveal (a paired server's workspace, or `worktree activate` failed): switch to the workspace.
    var reply: String?
    if let target = workspaceFocusTarget(w) {
        let out = await o.reveal(target)
        reply = out.summary
        if out.ok { return OpenResult(opened: true, toast: BoardToast(L("Opened in Orca: %@", name), .success), lastReveal: reply, activate: true) }
    }
    return OpenResult(opened: false, toast: BoardToast(L("Orca could not open this workspace."), .warning), lastReveal: reply, activate: false)
}

/// A chat: selects its tab (`session.tabs.activate`) and switches the window to its workspace. A paired server's chat
/// is selected first (the window keeps that selection until it shows the workspace, so there is no flash of another
/// tab); this computer's own chat after the switch (its window only follows while on the workspace). "Opened" only
/// when the tab was selected. A paired server whose desktops pick their own tab gets the workspace switch only, and the
/// toast asks the user to pick the tab.
public func openChat(_ req: ChatTabRequest, in w: BoardWorkspace, via o: OrcaOpening) async -> OpenResult {
    var tab: TabSelectOutcome?
    if req.selectsBeforeSwitch { tab = await o.selectTab(req, in: w) }
    var shown = false
    var switchReply = "no workspace target"
    if let target = workspaceFocusTarget(w) {
        let out = await o.reveal(target)
        shown = out.ok; switchReply = out.summary
    }
    if !shown, w.env == "local", let sel = w.selector, await o.activateWorktree(env: w.env, selector: sel) {
        shown = true; switchReply = "worktree activate"
    }
    if !req.selectsBeforeSwitch, shown { tab = await o.selectTab(req, in: w) }
    let reply = [tab?.summary, switchReply].compactMap { $0 }.joined(separator: "; ")
    let name = "\(w.repo)/\(w.name)"
    let toast: BoardToast
    switch (shown, tab?.ok == true) {
    case (true, true): toast = BoardToast(L("Opened in Orca: %@", name), .success)
    case (true, false) where tab == .windowPicksTab: toast = BoardToast(L("Showed %@; select the chat tab in Orca", name), .warning)
    case (true, false): toast = BoardToast(L("Showed %@; Orca could not select the chat tab", name), .warning)
    case (false, true): toast = BoardToast(L("Selected the chat tab, but Orca could not show %@ in this window", name), .warning)
    case (false, false):
        return OpenResult(opened: false, toast: BoardToast(L("Could not open %@ agent in this window: %@", w.host, switchReply), .danger),
                          lastReveal: reply, activate: false)
    }
    return OpenResult(opened: shown && tab?.ok == true, toast: toast, lastReveal: reply, activate: true)
}
