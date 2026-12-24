import AgentBoardCore
import Foundation
import OrcaLink

// A chat's workers, as the phone's subagents pill lists them (docs/phone.md, "The chat"): the Orca workers the chat
// dispatched (`orchestration.sessionWorkers`), each placed on the board (its card, its machine); on a host without that
// method, the chat workspace's child workspaces from the board. The in-session subagents come with the chat's stream
// (`ChatTask`); lib.js joins both, counts and sorts them.

/// One worker as the browser draws it.
public struct SubagentVM: Encodable, Equatable {
    var id: String
    /// `worker` (a dispatch of this chat) or `child` (a child workspace, on hosts without dispatches).
    var kind: String
    var title: String
    var agent: String?
    /// `working`, `waiting`, `done`, `failed`.
    var state: String
    var machine: String?
    /// Epoch ms; nil when the host does not say (a child workspace).
    var startedAt: Int64?
    /// When it settled (a child: its last change), epoch ms.
    var endedAt: Int64?
    /// The card to open in the phone's chat, when it runs in a structured chat on the board.
    var key: String?
}

/// The workers `chat` dispatched, each placed on the board: its chat's card (by session), else its workspace's newest
/// chat (by worktree id), and the machine it runs on. `host` is the chat's own machine; `opens`: the phone's chat can
/// open a chat of this workspace (its machine is connected over OrcaLink).
func subagentWorkers(_ workers: [ChatWorker], host: String, _ snap: BoardSnapshot, opens: (BoardWorkspace) -> Bool = { _ in true }) -> [SubagentVM] {
    workers.map { w in
        var hit: (BoardAgent, BoardWorkspace)?
        if let sid = w.chatSessionId {
            hit = snap.workspaces.lazy.compactMap { ws in ws.agents.first { structuredSessionId($0) == sid || $0.orcaSessionId == sid }.map { ($0, ws) } }.first
        }
        if hit == nil, let wt = w.worktreeId {
            let found = snap.workspaces.filter { $0.worktreeId == wt }
            let ws = found.first { w.host == "local" ? $0.host == host : $0.host != host } ?? found.first
            hit = ws.flatMap { ws in (ws.agents.first { structuredSessionId($0) != nil } ?? ws.agents.first).map { ($0, ws) } }
        }
        let machine = hit?.1.host ?? (w.host == "local" ? host : snap.workspaces.first { $0.environmentId != nil && $0.environmentId == w.hostEnvironmentId }?.host)
        let state = w.running ? (w.waiting || hit.map { isWaiting($0.0) } == true ? "waiting" : "working")
            : w.state == "completed" ? "done" : "failed"
        // A worker its host can't title (its Task lives on the paired server) takes its chat's title.
        let title = w.title == w.dispatchId ? hit?.0.title ?? w.title : w.title
        return SubagentVM(id: w.dispatchId, kind: "worker", title: title, agent: w.agent ?? hit?.0.agent, state: state, machine: machine,
                          startedAt: w.startedAt > 0 ? w.startedAt : nil, endedAt: w.running ? nil : w.settledAt,
                          key: hit.flatMap { structuredSessionId($0.0) != nil && opens($0.1) ? $0.0.id : nil })
    }
}

/// A host without `orchestration.sessionWorkers`: the child workspaces of the chat's workspace (on any machine), each
/// as its newest agent. Only the workspace's newest chat lists them, as the board's children summary does.
func subagentChildren(chatKey: String, workspaceId: String, _ f: Family, opens: (BoardWorkspace) -> Bool = { _ in true }) -> [SubagentVM] {
    guard let ws = f.byId[workspaceId], latestOf(ws)?.id == chatKey else { return [] }
    return (f.kids[workspaceId] ?? []).compactMap { c in
        guard let a = latestOf(c) else { return nil }
        let st = cardStatus(a, c).status
        let state = st == .waiting ? "waiting" : st == .working ? "working" : st == .failed ? "failed" : "done"
        return SubagentVM(id: c.id, kind: "child", title: a.title ?? a.prompt ?? c.name, agent: a.agent, state: state, machine: c.host,
                          startedAt: nil, endedAt: state == "working" || state == "waiting" ? nil : a.updatedAt,
                          key: structuredSessionId(a) != nil && opens(c) ? a.id : nil)
    }
}

/// Errors that mean the host has no `orchestration.sessionWorkers` for this caller: use the board's children.
func workersUnsupported(_ e: Error) -> Bool {
    guard let r = e as? RPCError else { return false }
    return ["method_not_found", "unsupported_method", "forbidden", "unknown_method"].contains(r.code)
}
