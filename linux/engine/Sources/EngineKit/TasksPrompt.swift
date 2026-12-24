import AgentBoardCore
import Foundation
import OrcaLink

// Which task a prompt is about (docs/tasks.md, "When a prompt is sent"): when a turn starts in a chat with open tasks, a
// decision model (TypeSafe Jev) says for each whether the prompt is about it. Those it ties show in progress while the chat
// works on that turn; the ledger's state is the turn's reading's alone. Each answer is kept without text, with what the
// reading changed later, so the two can be compared (`--tasks-prompts`). Nothing here logs text.

/// What Jev reads: the prompt, the end of what the agent said before it, and each open task's title with what it waits for,
/// or where it stands.
struct PromptInput: Equatable, Sendable {
    struct Item: Equatable, Sendable { var title: String, expects: String, status: String }
    var prompt: String
    var before: String
    var tasks: [Item]
}

/// The probability that the prompt is about each task, in their order.
struct PromptAnswer: Sendable, InboxUsed {
    var about: [Double]
    var usage: InboxUsage?
}

protocol PromptJudge: Sendable { func judge(_ i: PromptInput) async throws -> PromptAnswer }

struct JevPromptJudge: PromptJudge {
    static let model = "jev-1.16.0"
    /// The questions' version, kept with every answer: change it with their words.
    static let questions = "tasks-prompt-q1"
    let key: String

    func judge(_ i: PromptInput) async throws -> PromptAnswer {
        let d = try await InboxAI.post("https://api.typesafe.ai/v1/systemone", headers: ["authorization": "Bearer \(key)"], body: Self.body(i))
        return try InboxAIError.withUsage(d, provider: "typesafe", model: Self.model, { try Self.parse($0, i.tasks.count) }) { $0.usage = $1 }
    }

    static func body(_ i: PromptInput) -> [String: Any] {
        var tasks: [String: Any] = [:], questions: [String: Any] = [:]
        for (n, t) in i.tasks.enumerated() {
            let id = "t\(n + 1)"
            tasks[id] = t.expects.isEmpty ? ["title": t.title, "status": t.status] : ["title": t.title, "waits_for": t.expects]
            questions[id] = [
                "type": "noul",
                "instructions": "`prompt` is a message just sent to an AI coding agent. `agent_said` is the end of the agent's message before it. Is `prompt` about the work in `tasks.\(id)`?",
                "criteria": [
                    "true": "`prompt` names this work, asks for a part, a change or a follow-up of it, or is a short answer (yes, go ahead, continue, a choice) to what `agent_said` asks or proposes about this work.",
                    "false": "`prompt` is about other work, asks for something new, or is a short answer to what `agent_said` asks about other work. Work that `agent_said` only mentions or reports as finished is not what a short answer is about.",
                ],
            ] as [String: Any]
        }
        return ["model": model, "state": ["prompt": i.prompt, "agent_said": i.before, "tasks": tasks] as [String: Any], "questions": questions]
    }

    static func parse(_ d: Data, _ count: Int) throws -> PromptAnswer {
        let a = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["answers"] as? [String: Any]
        let p = (0..<count).compactMap { ((a?["t\($0 + 1)"] as? [String: Any])?["noul"] as? NSNumber)?.doubleValue }
        guard p.count == count else { throw InboxAIError(description: "bad answer") }
        return PromptAnswer(about: p)
    }
}

/// The turn a chat works on, and the tasks its prompts were tied to.
struct TaskTurn {
    /// The board's prompt (hashed) when the chat was last looked at; nil: look again.
    var board: String?
    /// The prompt that opened it and the last one asked about, by item.
    var first: String?
    var item: String?
    /// When each was tied.
    var tasks: [String: Int64] = [:]
}

/// One line of `prompts.jsonl`: an answer, or (with `read`) what the turn's reading later changed.
struct PromptRecord: Codable, Equatable {
    var at: Int64
    var chat: String
    /// The prompt's item in the chat.
    var prompt: String
    var tasks: [String]?
    var p: [Double]?
    var model: String?
    var questions: String?
    var input: Int?
    var output: Int?
    /// The tasks the reading changed from this prompt on, up to the next one.
    var read: [String]?
    var key: String { "\(chat)|\(prompt)" }
}

extension TaskLine { var isPrompt: Bool { who == .person || who == .mail } }

extension Tasks {
    /// Jev's probability at or above this ties the task to the prompt: the decision-apis band's clear yes. Not fitted.
    nonisolated static let promptFrom = 0.7
    /// The end of the agent's message sent with the prompt, and a task's status or what it expects, clipped.
    static let promptContextChars = 1500, promptStatusChars = 300

    /// A chat with task `t` works on a turn whose prompt was tied to it. Neither what finished it meanwhile nor the person's
    /// later correction is overridden.
    func working(on t: LedgerTask) -> Bool {
        t.state != .done && turns.contains { sid, turn in
            places[sid]?.working == true && turn.tasks.contains { (joined[$0.key] ?? $0.key) == t.id && $0.value > t.personAt ?? .min }
        }
    }

    /// Ends the marks of the turns that ended, and asks about the prompts the board shows new. A chat whose last turn is still
    /// being read is asked after it, with the tasks that reading leaves.
    func promptsChanged() {
        for (sid, p) in places where !p.working {
            // Waiting on a question or an approval, the turn goes on once answered.
            if p.waiting { turns[sid]?.board = nil } else { turns[sid] = nil }
        }
        guard allowed else { return }
        for (sid, p) in places where p.working && turns[sid]?.board != p.prompt && !asking.contains(sid) && !busy.contains(sid)
            && (p.record || judge != nil && listed(sid).contains(where: { $0.state != .done })) {
            asking.insert(sid)
            Task { @MainActor [weak self] in
                let looked = await self?.ask(sid, self?.judge) ?? false
                self?.asking.remove(sid)
                // Another prompt may have come meanwhile. A chat that could not be read waits for the board's next snapshot.
                if looked { self?.promptsChanged() }
                self?.onChange()
            }
        }
    }

    /// Asks about a working chat's newest prompt, once whatever comes back. False when the chat can't be read yet.
    func ask(_ sid: String, _ judge: PromptJudge?) async -> Bool {
        guard let p = places[sid], let port = await engine.chatPort(host: p.machine), port.supports(ChatCapability.structured),
              let got = await Self.fetch(port, sid, after: nil), got.working else { return false }
        let prompt = await Self.prompt(port, sid, got)
        guard places[sid]?.working == true else { return false }
        var turn = turns[sid] ?? TaskTurn()
        turn.board = p.prompt
        guard let prompt, prompt.item != turn.item else { turns[sid] = turn; return true }
        // Sent into a turn that goes on: the tasks it was already about stay.
        if turn.first.map({ Self.ended(got.items, since: $0) }) ?? true { turn.first = prompt.item; turn.tasks = [:] }
        turn.item = prompt.item
        turns[sid] = turn
        // Tasks he resumed: their record names them, no model does.
        let back = prompt.records.compactMap(resumed)
        for id in back { resume(id, in: sid); tie(id, sid, prompt.at, prompt.personAt) }
        // Only a comment or a record, whose task is known.
        guard let judge, !prompt.text.isEmpty else { return true }
        let open = listed(sid).filter { $0.state != .done && !back.contains($0.id) }
        guard !open.isEmpty, allowed else { return true }
        let input = PromptInput(prompt: prompt.text, before: prompt.before, tasks: open.map {
            .init(title: $0.title, expects: InboxAI.clip($0.expects, Self.promptStatusChars), status: InboxAI.clip($0.status, Self.promptStatusChars))
        })
        let t = await Inbox.timed { @Sendable in try await judge.judge(input) }
        if let u = t.usage { spend(u, project: p.project, ok: t.error == nil) }
        let tied = zip(open, t.value?.about ?? []).filter { $1 >= Self.promptFrom }.map(\.0.id)
        log("tasks: a prompt asked about \(open.count) tasks (\(t.report("Jev") ?? "none")\(t.value == nil ? "" : ", \(tied.count) tied"))")
        guard let answer = t.value else { return true }
        keep(PromptRecord(at: clock(), chat: sid, prompt: prompt.item, tasks: open.map(\.id), p: answer.about, model: answer.usage?.model,
                          questions: JevPromptJudge.questions, input: answer.usage?.input, output: answer.usage?.output))
        // The turn ended, or Tasks went off, before the answer: the turn's reading says it all.
        guard on, turns[sid]?.item == prompt.item else { return true }
        for id in tied.map({ joined[$0] ?? $0 }) { tie(id, sid, prompt.at, prompt.personAt) }
        return true
    }

    /// The turn `sid` works on is about task `id`.
    func tie(_ id: String, _ sid: String, _ at: Int64, _ personAt: Int64?) {
        guard var t = tasks[id], !t.discarded, t.state != .done else { return }
        turns[sid]?.tasks[id] = clock()
        t.promptAt = max(t.promptAt ?? at, at)
        if let personAt { t.act(personAt) }
        tasks[id] = t
        sorted[id] = nil
        save([id])
    }

    /// The prompt a working chat is on: its newest one, with those sent right before it (comments on tasks and records left out, the records' tasks
    /// apart), and the agent's message they follow.
    /// nil when a turn finished since: nobody's prompt opened this one.
    static func prompt(_ port: ChatPort, _ sid: String, _ got: Fetched) async -> (item: String, at: Int64, personAt: Int64?, text: String, before: String, records: [String])? {
        func newest(_ items: [ChatItem]) -> (run: ArraySlice<TaskLine>, before: TaskLine?)? {
            let lines = TaskText.lines(items, epoch: got.epoch, repo: nil)
            guard let n = lines.lastIndex(where: \.isPrompt) else { return nil }
            let from = (lines[..<n].lastIndex { !$0.isPrompt } ?? -1) + 1
            return (lines[from...n], lines[..<from].last { $0.who == .agent })
        }
        guard let seen = newest(got.items), let last = seen.run.last, !ended(got.items, since: last.item),
              let a = got.items.firstIndex(where: { $0.id == seen.before?.item ?? seen.run.first?.item }),
              let b = got.items.firstIndex(where: { $0.id == last.item }), a <= b,
              let (run, before) = newest(await whole(port, sid, Array(got.items[a...b]))) else { return nil }
        // A card's item is dated when it was shown, not when it was answered.
        func at(_ l: TaskLine) -> Int64 { got.items.first { $0.id == l.item }?.kind == "message" ? l.at : max(l.at, Engine.clock) }
        return (last.item, at(last), run.last { $0.who == .person }.map(at), run.filter { $0.comment == nil && $0.record == nil }.map(\.text).joined(separator: "\n\n"),
                String((before?.text ?? "").suffix(promptContextChars)), run.compactMap(\.record))
    }

    /// Whether the turn that item `id` opened or came into finished.
    static func ended(_ items: [ChatItem], since id: String) -> Bool {
        guard let n = items.firstIndex(where: { $0.id == id }) else { return false }
        return items.enumerated().contains { i, t in
            t.kind == "turn" && !t.sub && t.state != nil && t.state != "running" && (i > n || t.opener == id || t.id == items[n].turn)
        }
    }

    // MARK: The answers, for comparing with the readings

    var promptsFile: String? { store.map { "\($0.dir)/prompts.jsonl" } }

    /// At start: drops what is older than finished tasks are kept, and finds the prompts whose turn was not read yet.
    func loadPrompts() {
        guard let file = promptsFile, let store, let d = FileManager.default.contents(atPath: file) else { return }
        let all = Self.promptRecords(d), kept = all.filter { clock() - $0.at <= Self.keepMs }
        for r in kept { if r.read == nil { awaited.insert(r.key) } else { awaited.remove(r.key) } }
        if kept.count < all.count { store.write(Data(kept.compactMap { try? JSONEncoder().encode($0) }.joined(separator: Data("\n".utf8))) + Data("\n".utf8), to: file) }
    }

    nonisolated static func promptRecords(_ d: Data) -> [PromptRecord] {
        d.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(PromptRecord.self, from: Data($0)) }
    }

    func keep(_ r: PromptRecord) {
        if r.read == nil { awaited.insert(r.key) } else { awaited.remove(r.key) }
        guard let store, let file = promptsFile, let d = try? JSONEncoder().encode(r) else { return }
        store.append(d, to: file)
    }

    /// The reading of `piece` changed the tasks of `about`, each by those lines: noted for each prompt of it that was asked about.
    func compare(_ piece: TaskPiece, _ sid: String, _ about: [String: Set<String>]) {
        for (n, l) in piece.lines.enumerated() where l.isPrompt && awaited.contains("\(sid)|\(l.item)") {
            let from = (piece.lines[..<n].lastIndex { !$0.isPrompt } ?? -1) + 1
            let to = piece.lines[(n + 1)...].firstIndex { $0.isPrompt } ?? piece.lines.count
            let ids = Set(piece.lines[from..<to].map(\.id))
            keep(PromptRecord(at: clock(), chat: sid, prompt: l.item, read: about.filter { !$0.value.isDisjoint(with: ids) }.keys.sorted()))
        }
    }

    /// The kept answers at `line`, against what the readings changed: one paragraph per model and questions.
    nonisolated static func agreement(_ records: [PromptRecord], line: Double) -> String {
        var read: [String: Set<String>] = [:], asked: [String: PromptRecord] = [:]
        for r in records { if let ids = r.read { read[r.key, default: []].formUnion(ids) } else { asked[r.key] = r } }
        var out: [String] = []
        for (name, group) in Dictionary(grouping: asked.values, by: { "\($0.model ?? "unknown model"), \($0.questions ?? "")" }).sorted(by: { $0.key < $1.key }) {
            var n = [0, 0, 0, 0], prompts = 0
            for r in group {
                guard let changed = read[r.key] else { continue }
                prompts += 1
                for (id, p) in zip(r.tasks ?? [], r.p ?? []) { n[(p >= line ? 0 : 2) + (changed.contains(id) ? 0 : 1)] += 1 }
            }
            let pairs = n.reduce(0, +)
            out.append("""
                \(name), at \(line): \(prompts) prompts read (\(group.count - prompts) not yet), \(pairs) tasks
                  tied and changed \(n[0]) · tied, not changed \(n[1]) · changed, not tied \(n[2]) · neither \(n[3])
                  agreement \(pairs == 0 ? "-" : String(format: "%.0f%%", Double(n[0] + n[3]) * 100 / Double(pairs)))
                """)
        }
        return out.isEmpty ? "No answer kept yet." : out.joined(separator: "\n")
    }
}

/// The demo's: every prompt is about the task its chat was asked last.
struct DemoPromptJudge: PromptJudge {
    func judge(_ i: PromptInput) async throws -> PromptAnswer {
        PromptAnswer(about: i.tasks.indices.map { $0 == i.tasks.count - 1 ? 0.9 : 0.1 })
    }
}

extension EngineMain {
    /// `--tasks-prompts [--line 0.7]`: how often Jev's kept answers agree with the turns' readings at that line. Calls nobody.
    static func tasksPrompts(args: [String], paths: XDGPaths) async -> Int32 {
        var line = Tasks.promptFrom
        if let i = args.firstIndex(of: "--line") {
            guard i + 1 < args.count, let v = Double(args[i + 1]), (0...1).contains(v) else {
                FileHandle.standardError.write(Data("usage: --tasks-prompts [--line <0 to 1>]\n".utf8)); return 2
            }
            line = v
        }
        let d = FileManager.default.contents(atPath: "\(paths.config)/agent-board/tasks/prompts.jsonl") ?? Data()
        print(Tasks.agreement(Tasks.promptRecords(d), line: line))
        return 0
    }
}
