import AgentBoardCore
import Foundation

// How the apps show the ledger (docs/tasks.md, "Who has the ball"): a task in progress by its messages shows so only while
// somebody works on it. Computed when a task is sent; the ledger keeps the state the messages gave. Also when the person
// last acted on a task, and their answers while going through the old ones. The one judgment of a model in it is which task a
// prompt is about (TasksPrompt.swift).

/// A task's state as it shows. `stopped`: it waits on the person because nobody works on it and nothing was asked.
enum TaskShown: Equatable {
    case ledger(TaskState), stopped
    var state: TaskState { if case .ledger(let s) = self { s } else { .you } }
}

/// An answer for an old task: it still matters, parked, done, dropped, or not a task.
enum TaskSortAnswer: String { case keep, park, done, drop, discard }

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

    /// The state `t` shows. The test for in progress: would it move without the person? That a chat of it works counts only
    /// when the prompt it works on is about `t`.
    func shown(_ t: LedgerTask) -> TaskShown {
        if working(on: t) { return .ledger(.doing) }
        // A chat was asked for him, and he set nothing since, nor gave the task up in a chat.
        if t.history.contains(where: { $0.comment?.waiting.map { clock() - $0 < Self.owedMs && $0 >= max(t.personAt ?? .min, t.state == .dropped ? t.stateAt : .min) } ?? false }) { return .ledger(.doing) }
        guard t.state == .doing else { return .ledger(t.state) }
        // Set by hand (a comment says what is left, not that somebody is on it), and the engine applied nothing to it since.
        if let hand = t.personAt, hand == t.stateAt, t.engineAt ?? .min <= hand, !t.history.contains(where: { $0.at == hand && $0.comment != nil }),
           !t.history.contains(where: { $0.at > hand && $0.by != "app" && $0.by != "import" }) { return .ledger(.doing) }
        if t.chats.contains(where: { $0.waiting.map { clock() - $0 < Self.owedMs } ?? false }) { return .ledger(.doing) }
        if t.links.contains(where: { !$0.final && $0.pr.flatMap { engine.inputs.prs.status($0) }?.ci == .pending }) { return .ledger(.doing) }
        return .stopped
    }

    /// When something last happened to `t`: a prompt about it, a change from a turn, a fact of it, an answer owed to it (also the day running
    /// out) or the person's correction. The apps order tasks by it.
    func changedAt(_ t: LedgerTask) -> Int64 {
        let now = clock()
        let asked = t.history.compactMap { $0.comment?.waiting } + (t.state == .doing ? t.chats.compactMap(\.waiting) : [])
        let over = asked.map { $0 + Self.owedMs }.filter { $0 <= now }
        return (over + t.history.filter { $0.what != "imported" }.map(\.at) + [t.factAt ?? 0, t.promptAt ?? 0]).reduce(t.touchedAt, max)
    }

    /// One answer while going through the old tasks.
    func sort(_ id: String, _ a: TaskSortAnswer) throws {
        let was = tasks[id]
        switch a {
        case .keep: try edit(id) { _ in }
        case .park: try setState(id, .parked, expects: nil)
        case .done: try setState(id, .done, expects: nil)
        case .drop: try setState(id, .dropped, expects: nil)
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
