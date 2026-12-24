import AgentBoardCore
import Foundation

// How the apps show the ledger (docs/tasks.md, "Who has the ball"): a task in progress by its messages shows so only while
// somebody works on it. Computed when a task is sent; the ledger keeps the state the messages gave. Also when the person
// last acted on a task, and their answers while going through the old ones. No model decides any of it.

/// A task's state as it shows. `stopped`: it waits on the person because nobody works on it and nothing was asked.
enum TaskShown: Equatable {
    case ledger(TaskState), stopped
    var state: TaskState { if case .ledger(let s) = self { s } else { .you } }
}

/// An answer for an old task: it still matters, parked, done, or not a task.
enum TaskSortAnswer: String { case keep, park, done, discard }

extension LedgerTask {
    /// The person acted on it at `at`.
    mutating func act(_ at: Int64) { actedAt = max(actedAt ?? at, at) }

    /// A task kept before `actedAt` was, or imported: its history says.
    mutating func fillActed() {
        guard actedAt == nil else { return }
        actedAt = history.filter { $0.by == "person" || $0.by == "app" }.map(\.at).max()
    }
}

extension TaskPiece {
    /// When the person wrote the message behind line `l`: its own, or the one that opened the turn it is in. nil in a turn
    /// that another agent's mail opened, or that nobody did.
    func asked(_ l: TaskLine) -> Int64? {
        guard let i = lines.firstIndex(where: { $0.id == l.id }), let o = lines[...i].last(where: { $0.who == .person || $0.who == .mail }), o.who == .person else { return nil }
        return o.at
    }
}

extension Tasks {
    /// An answer awaited for longer than this is not coming by itself.
    static let owedMs: Int64 = 86_400_000

    /// The state `t` shows. The test for in progress: would it move without the person?
    func shown(_ t: LedgerTask) -> TaskShown {
        guard t.state == .doing else { return .ledger(t.state) }
        // A chat that was only asked something, and answered, works on its own things.
        let chats = t.chats.filter { $0.role != .consulted || $0.waiting != nil }
        let agents = chats.compactMap { $0.cardId.isEmpty ? nil : findAgent(id: $0.cardId, in: engine.inputs.snapshot)?.0 }
        // A turn that just ended still counts until it is read: what it said may finish the task, or ask.
        if agents.contains(where: { $0.state == .working }) || history?.running != true && chats.contains(where: { queue.contains($0.id) || busy.contains($0.id) }) { return .ledger(.doing) }
        // Set by hand, and nothing happened since.
        if let hand = t.personAt, hand == t.stateAt, !agents.contains(where: { $0.updatedAt > hand }),
           !t.history.contains(where: { $0.at > hand && $0.by != "app" && $0.by != "import" }) { return .ledger(.doing) }
        if agents.contains(where: isWaiting) { return .ledger(.you) }
        if chats.contains(where: { $0.waiting.map { clock() - $0 < Self.owedMs } ?? false }) { return .ledger(.doing) }
        if t.links.contains(where: { !$0.final && $0.pr.flatMap { engine.inputs.prs.status($0) }?.ci == .pending }) { return .ledger(.doing) }
        return .stopped
    }

    /// Notes when a task starts or stops being worked on, which is a change of it as any other. A chat that comes to the
    /// board or leaves it (a machine that connects) is not.
    func track() {
        var now: [String: (shown: TaskShown, here: [String])] = [:]
        for t in tasks.values where t.state == .doing && !t.discarded {
            let n = (shown: shown(t), here: t.chats.map(\.id).filter { places[$0] != nil })
            if let was = lastShown[t.id], was.here == n.here, was.shown != n.shown { movedAt[t.id] = clock() }
            now[t.id] = n
        }
        lastShown = now
    }

    /// One answer while going through the old tasks.
    func sort(_ id: String, _ a: TaskSortAnswer) throws {
        let was = tasks[id]
        switch a {
        case .keep: try edit(id) { _ in }
        case .park: try setState(id, .parked, expects: nil)
        case .done: try setState(id, .done, expects: nil)
        case .discard: try discard(id)
        }
        if let was, let t = tasks[id] { sorted[id] = (was, t.touchedAt) }
    }

    /// Takes back the last `sort` of a task, unless something happened to it since.
    func unsort(_ id: String) throws {
        guard let s = sorted[id], tasks[id]?.touchedAt == s.at else { throw IntentError("conflict", L("This task changed since; open it to correct it.")) }
        tasks[id] = s.was
        sorted[id] = nil
        save([id])
    }
}
