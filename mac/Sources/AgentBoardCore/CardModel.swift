import Foundation

// What one agent card shows, before any drawing: its title, status, the "where" row (project / workspace, machine,
// pull requests), the "how" row (status label, agent kind, subagents, terminal, children) and the parent and fork
// lines, following the person's hidden card elements and where the card sits (the flat list, or under a header).

/// "shop / feature-x", or "Floating workspace".
public func projectWorkspaceText(_ snap: BoardSnapshot, _ w: BoardWorkspace) -> String {
    w.floating ? L("Floating workspace") : "\(snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo) / \(w.name)"
}

public struct CardModel: Equatable, Sendable {
    public var title: String
    public var status: CardStatus
    public var statusLabel: String
    /// Needs you, unread or failed: the title is strong.
    public var strong: Bool
    /// A bot's Home Chat (the house mark) / a forked chat (the fork mark).
    public var homeChat: Bool
    public var forked: Bool
    /// "5m", when Time shows.
    public var time: String?
    /// The last reply (or the prompt), when Last reply shows.
    public var message: String?
    /// The where row: only in the flat list.
    public var projectLine: String?
    public var showHost: Bool
    public var showPrs: Bool
    /// The how row.
    public var showStatus: Bool
    /// "claude · 2 subagents · terminal".
    public var tail: String?
    /// The children summary, on the workspace's newest card when it has children.
    public var children: ChildSummary?
    public var parent: ParentRef?
    public var fork: ForkRef?

    public var whereRow: Bool { projectLine != nil || showHost || showPrs }
}

/// `w` carries all the workspace's agents (the card is "latest" when it is first). `title` is the card's title now
/// (a just-saved one first, see `PendingTitle`). `grouped`: under a project, workspace or bot header (no where row,
/// no parent line).
public func cardModel(_ a: BoardAgent, _ w: BoardWorkspace, _ snap: BoardSnapshot, _ f: Family, hidden: HiddenElements,
                      grouped: Bool, title: String?, now: Int64) -> CardModel {
    func shows(_ e: CardElement) -> Bool { !hidden.contains(e) }
    let st = cardStatus(a, w)
    let sum = childSummary(f, w)
    let tail = [
        shows(.agent) ? (a.agent ?? L("agent")) : nil,
        shows(.subagents) && a.subagents > 0 ? L(a.subagents > 1 ? "%d subagents" : "%d subagent", a.subagents) : nil,
        shows(.terminal) && a.kind == .terminal ? L("terminal") : nil,
    ].compactMap { $0 }
    return CardModel(
        title: title ?? a.prompt ?? L("(untitled)"),
        status: st.status, statusLabel: st.label,
        strong: st.status == .waiting || st.status == .unread || st.status == .failed,
        homeChat: a.home && w.isBot, forked: a.forkedFrom != nil,
        time: shows(.time) ? ago(a.updatedAt, now: now) : nil,
        message: shows(.reply) ? a.last ?? a.prompt : nil,
        projectLine: shows(.project) && !grouped ? projectWorkspaceText(snap, w) : nil,
        showHost: shows(.host) && !grouped,
        showPrs: shows(.pr) && !grouped && !w.prs.isEmpty,
        showStatus: shows(.status),
        tail: tail.isEmpty ? nil : tail.joined(separator: " · "),
        children: shows(.children) && isLatest(a, w) && sum.count > 0 ? sum : nil,
        parent: shows(.parent) && !grouped ? parentRef(snap, f, w) : nil,
        fork: shows(.fork) ? forkRef(f, a, w) : nil)
}
