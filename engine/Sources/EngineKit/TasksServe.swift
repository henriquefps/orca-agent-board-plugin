import AgentBoardCore
import Foundation
import OrcaLink

// The tasks' ledger as the apps get it (`tasks` lines, `tasks.*` intents: docs/tasks.md), and the dry run.

public struct TaskStepVM: Encodable, Equatable { var title: String; var done: Bool; var proof: String?; var at: Int64? }

public struct TaskChatVM: Encodable, Equatable {
    /// What the history's `chat` names.
    var id: String
    /// The board's card (`#chat=<cardId>`), or "".
    var cardId: String
    var title: String
    var machine: String
    var project: String
    var role: String
    /// Since when its answer is awaited (ms).
    var waiting: Int64?
    /// It opens in the phone's chat; else `mobile` opens it in Orca mobile.
    var chat: Bool
    var mobile: MobileVM?
    var working: Bool
    /// It waits on the person: a question, an approval, a blocked turn.
    var asking: Bool
}

public struct TaskLinkVM: Encodable, Equatable { var kind: String; var ref: String; var url: String; var state: String; var step: Int? }

public struct TaskVM: Encodable, Equatable {
    var id: String
    var title: String
    /// As it shows (`Tasks.shown`): in progress only while somebody works. `stopped`: `you`, because nobody does.
    var state: String
    var stopped: Bool
    /// With `state` `done`, which is all an older page knows: the person gave it up.
    var dropped: Bool
    var stateAt: Int64
    var expects: String
    var status: String
    var project: String
    var steps: [TaskStepVM]
    var chats: [TaskChatVM]
    /// Newest first.
    var history: [TaskEvent]
    var links: [TaskLinkVM]
    var askedAt: Int64
    var touchedAt: Int64
    /// When something last happened to it (`Tasks.changedAt`).
    var changedAt: Int64
    /// When the person last acted on it.
    var actedAt: Int64?
    /// Open, and nobody mentioned it for `Tasks.quietMs`.
    var quiet: Bool
    /// Another task (its id) that may be the same one.
    var suggest: String?
    /// Where a new chat of its project can start (a workspace), when a comment found its chats closed.
    var newChat: String?
    /// None of its chats is in the browser's profile: a chat shows it, the Tasks tab does not.
    var outside = false
    /// Its number at the task service it comes from (TaskService.swift); absent on the ledger's.
    var number: Int?
}

extension TaskEvent {
    /// As the apps get it: `dropped` goes as `done` with a mark, as on the task.
    var sent: TaskEvent {
        var e = self
        if e.state == .dropped { e.state = .done; e.dropped = true }
        if e.comment?.state == .dropped { e.comment?.state = .done; e.comment?.dropped = true }
        return e
    }
}

extension Tasks {
    func vm(_ t: LedgerTask) -> TaskVM {
        let snap = engine.inputs.snapshot, show = shown(t), gone = show.state == .dropped
        let history = t.history.enumerated().sorted { ($0.element.at, $0.offset) > ($1.element.at, $1.offset) }.map(\.element.sent)
        return TaskVM(id: t.id, title: t.title, state: (gone ? .done : show.state).rawValue, stopped: show == .stopped, dropped: gone, stateAt: t.stateAt,
                      // An agent works on it: what it asked is being acted on.
                      expects: t.state == .you && show.state == .doing ? "" : t.expects, status: t.status, project: t.chats.first?.project ?? "",
                      steps: t.steps.map { TaskStepVM(title: $0.title, done: $0.done, proof: $0.proof, at: $0.at) },
                      chats: t.chats.map { c in
                          let found = c.cardId.isEmpty ? nil : findAgent(id: c.cardId, in: snap)
                          return TaskChatVM(id: c.id, cardId: found == nil ? "" : c.cardId, title: c.title, machine: c.machine, project: c.project, role: c.role.rawValue,
                                            waiting: c.waiting ?? t.history.last { $0.comment?.waiting != nil && $0.comment?.chat == c.id }?.comment?.waiting,
                                            chat: engine.phoneChat(found), mobile: found.flatMap { ViewModels.mobile($0.1, $0.0, engine.inputs) }, working: found?.0.state == .working,
                                            asking: found.map { isWaiting($0.0) } ?? false)
                      }, history: history, links: t.links.map { TaskLinkVM(kind: $0.kind, ref: $0.ref, url: $0.url, state: $0.state, step: $0.step) },
                      askedAt: t.askedAt, touchedAt: t.touchedAt, changedAt: changedAt(t), actedAt: t.actedAt,
                      quiet: !t.state.ended && clock() - max(t.touchedAt, t.promptAt ?? 0) >= Self.quietMs,
                      suggest: t.suggest.flatMap { tasks[$0]?.discarded == false ? $0 : nil }, newChat: newChat(t))
    }

    /// The switch and what goes with it, sent also while it is off.
    var settings: [String: WireValue] {
        let today = inbox.costs.total(from: InboxCosts.dayStart(clock(), back: 0), feature: "tasks")
        return ["on": .bool(on && !offByLimit), "offByLimit": .bool(on && offByLimit), "limit": inbox.monthlyLimit.map(WireValue.double) ?? .null,
                "missing": .array(reader == nil ? [.string("ANTHROPIC_API_KEY")] : []), "model": .string(model),
                "usd": .double(today.usd), "unknown": .int(Int64(today.unknown)), "calls": .int(Int64(today.calls)),
                "history": history.map(wire) ?? .null]
    }

    /// One `tasks.*` message (docs/tasks.md, "What the apps get").
    func intent(_ type: String, _ m: WireValue) async throws -> WireValue {
        func task() throws -> String { try Engine.str(m, "task") }
        switch type {
        case "tasks.setOn":
            let on = try Engine.flag(m, "on")
            setOn(on)
            if on { Task { await engine.refresh() } }
        case "tasks.setModel": setModel(try Engine.str(m, "model"))
        case "tasks.setState":
            guard let s = TaskState(rawValue: try Engine.str(m, "state")) else { throw IntentError.bad("Unknown state.") }
            try setState(try task(), s, expects: m["expects"]?.string)
        case "tasks.rename": try rename(try task(), try Engine.str(m, "title"))
        case "tasks.comment": try comment(try task(), try Engine.str(m, "text"))
        case "tasks.retryComment": try retryComment(try task(), try Engine.str(m, "comment"))
        case "tasks.setStep": try setStep(try task(), m["step"]?.int ?? 0, done: try Engine.flag(m, "done"))
        case "tasks.merge": try merge(try Engine.str(m, "other"), into: try task())
        case "tasks.keepApart": try keepApart(try task())
        case "tasks.discard": try discard(try task())
        case "tasks.sort":
            guard let a = TaskSortAnswer(rawValue: try Engine.str(m, "answer")) else { throw IntentError.bad("Unknown answer.") }
            try sort(try task(), a)
        case "tasks.unsort": try unsort(try task())
        case "tasks.planHistory":
            let plan = await planHistory(chat: m["chat"]?.string, days: m["days"]?.int)
            return .object(["chats": wire(plan), "messages": .int(Int64(plan.reduce(0) { $0 + $1.messages })), "pieces": .int(Int64(plan.reduce(0) { $0 + $1.pieces })),
                            "usd": .double(plan.reduce(0) { $0 + $1.usd })])
        case "tasks.startHistory": try startHistory(m["chats"]?.strings ?? [])
        case "tasks.stopHistory": stopHistory()
        default: throw IntentError("unknown_intent", "Unknown tasks message \(type).")
        }
        return .object([:])
    }
}

extension Server {
    /// Where the tasks come from: the service when there is one, and then the ledger is not even made; else the ledger.
    func connectTasks(_ service: TaskService?, else ledger: () -> Tasks) {
        taskService = service
        tasks = service == nil ? ledger() : nil
        service?.onChange = { [unowned engine] in engine.changed() }
        tasks?.onChange = { [unowned engine] in engine.changed() }
        engine.taskTitle = { [weak self] in self?.taskService?.title($0) ?? self?.tasks?.title($0) }
    }

    func tasksIntent(_ id: Int, _ rid: String?, _ type: String, _ m: WireValue) {
        let service = taskService, tasks = tasks
        guard service != nil || tasks != nil else { return }
        Task { @MainActor [weak self] in
            var reply: [String: WireValue] = ["type": .string("reply"), "id": .string(rid ?? "")]
            do {
                reply["result"] = if let service { try await service.intent(type, m) } else { try await tasks?.intent(type, m) }
                reply["ok"] = .bool(true)
            } catch {
                let e = error as? IntentError ?? IntentError("failed", "\(error)")
                reply["ok"] = .bool(false)
                reply["error"] = .object(["code": .string(e.code), "message": .string(e.message)])
            }
            guard let self else { return }
            if rid != nil, let c = self.clients[id] { self.send(c, Wire.line(reply)) }
            self.engine.changed()
        }
    }

    /// The browser's tasks, the service's or the ledger's (none while it is off): every task when `full` or first, else those that
    /// changed and those gone. A task is in the browser's profile when one of its chats is; the others go marked `outside`, since a
    /// chat of another profile opens too (a notification, a worker's row) and shows its tasks.
    func pushTasks(_ c: Client, full: Bool) {
        let holds = profileFilter(engine.prefs.profiles, active: engine.prefs.activeProfile), all: [TaskVM], settings: [String: WireValue]
        if let taskService { all = taskService.vms(holds); settings = taskService.settings } else if let tasks {
            all = tasks.tasks.values.filter { tasks.on && !$0.discarded }.map { t in
                var vm = tasks.vm(t)
                vm.outside = holds.map { h in !t.chats.contains { h($0.member) } } ?? false
                return vm
            }
            settings = tasks.settings
        } else { return }
        var now: [String: Data] = [:], vms: [String: TaskVM] = [:]
        for vm in all { if let d = try? Wire.encoder.encode(vm) { now[vm.id] = d; vms[vm.id] = vm } }
        let first = full || c.tasks == nil
        let changed = now.keys.filter { first || c.tasks?[$0] != now[$0] }.sorted()
        let removed = first ? [] : (c.tasks ?? [:]).keys.filter { now[$0] == nil }.sorted()
        guard first || !changed.isEmpty || !removed.isEmpty || c.tasksSettings != settings else { return }
        c.tasks = now
        c.tasksSettings = settings
        send(c, Wire.line(settings.merging(["type": .string("tasks"), "full": .bool(first), "tasks": .array(changed.compactMap { vms[$0].map(wire) }),
                                            "removed": .array(removed.map(WireValue.string))]) { $1 }))
    }
}

// MARK: The dry run

extension Tasks {
    /// `--tasks-dry-run <chat>`: reads one chat's whole history as a first start would, in memory, and gives the list as
    /// Markdown with what it cost. nil when the chat can't be read.
    static func dryRun(_ engine: Engine, chat: String, reader: TaskReader, model: String?, progress: (String) -> Void = { _ in }) async -> String? {
        let tasks = Tasks(engine: engine, inbox: Inbox(store: nil), dir: nil)
        engine.ledger = tasks
        tasks.reader = reader
        tasks.setOn(true)
        if let model { tasks.setModel(model) }
        tasks.place(engine.inputs.snapshot)
        var sid = chat.hasPrefix("orca_session_id:") ? String(chat.dropFirst("orca_session_id:".count)) : chat
        sid = tasks.places.first { $0.value.cardId == sid }?.key ?? sid
        if tasks.places[sid] == nil {
            // Not on the board (a closed chat): the machine that has it.
            for host in engine.inputs.snapshot.hosts {
                guard let page = try? await engine.chatPort(host: host)?.chatTail(sid, limit: 1), let last = page.items.last else { continue }
                tasks.places[sid] = Place(title: "", cardId: "", machine: host, project: "", member: "", repo: nil, seen: last.at)
                break
            }
        }
        guard tasks.places[sid] != nil, let u = await tasks.unread(sid) else { return nil }
        progress("\(u.messages) messages in \(u.pieces.count) pieces, about US$\(String(format: "%.4f", TaskText.estimate(u.pieces, model: tasks.model)))\n")
        let ended = await tasks.readHistory(sid)
        let t = tasks.inbox.costs.total(from: 0), r = tasks.inbox.costs.records
        let cost = "\(tasks.model) · \(t.calls) calls (\(r.filter { !$0.ok }.count) failed) · \(r.reduce(0) { $0 + $1.input }) tokens in, \(r.reduce(0) { $0 + $1.output }) out · US$\(String(format: "%.4f", t.usd))"
        return tasks.markdown(title: tasks.places[sid]?.title ?? "", read: "\(u.messages) messages in \(u.pieces.count) pieces" + (ended.map { ", stopped: \($0)" } ?? ""), cost: cost)
    }

    func markdown(title: String, read: String, cost: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
        func when(_ ms: Int64) -> String { f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000)) }
        var out = ["# Tasks\(title.isEmpty ? "" : ": \(title)")", "", "\(read) · \(cost)"]
        let names: [(TaskState, String)] = [(.you, "Waiting on you"), (.doing, "In progress"), (.todo, "To do"), (.parked, "Parked"), (.done, "Done"), (.dropped, "Dropped")]
        for (state, name) in names {
            let list = tasks.values.filter { $0.state == state && !$0.discarded }.sorted { ($0.askedAt, $0.id) < ($1.askedAt, $1.id) }
            guard !list.isEmpty else { continue }
            out += ["", "## \(name) (\(list.count))"]
            for t in list {
                let v = vm(t)
                out += ["", "### \(t.title)", "", "Asked \(when(t.askedAt)) · last mentioned \(when(t.touchedAt))\(v.quiet ? " · quiet" : "")", ""]
                if !t.expects.isEmpty { out.append("- **Expects:** \(t.expects)") }
                if !t.status.isEmpty { out.append("- **Status:** \(t.status)") }
                for (n, s) in t.steps.enumerated() { out.append("- [\(s.done ? "x" : " ")] \(n + 1). \(s.title)\(s.proof.map { " (\($0))" } ?? "")") }
                for l in t.links { out.append("- **\(l.kind == "pr" ? "PR" : "Release"):** \(l.ref), \(l.state)\(l.step.map { ", step \($0)" } ?? "")") }
                for c in t.chats.dropFirst() { out.append("- **Chat:** \(c.title.isEmpty ? c.id : c.title), \(c.role.rawValue)\(c.waiting != nil ? ", still waiting on it" : "")") }
                out.append("- **History:**")
                for e in v.history.reversed() { out.append("  - \(when(e.at)) \(e.by): \(e.what)\(e.state.map { " \($0.rawValue)" } ?? "")\(e.step.map { " [\($0)]" } ?? "")\(e.text.isEmpty ? "" : " “\(e.text)”")") }
            }
        }
        if tasks.isEmpty { out += ["", "No task found."] }
        return out.joined(separator: "\n") + "\n"
    }
}

extension EngineMain {
    /// `--tasks-dry-run <session id, orca_session_id:… or card id> [--model <id>] [--wait <s>]`. The key comes from
    /// `$ANTHROPIC_API_KEY` (`skv run anthropic -- …`). Nothing is saved; only the chat's text goes to the model.
    static func tasksDryRun(_ engine: Engine, args: [String]) async -> Int32 {
        func say(_ s: String) { FileHandle.standardError.write(Data(s.utf8)) }
        func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        guard let chat = value("--tasks-dry-run"), !chat.isEmpty, !chat.hasPrefix("--") else { say("usage: --tasks-dry-run <chat> [--model <id>]\n"); return 2 }
        let model = value("--model")
        guard model.map(Tasks.models.contains) ?? true else { say("--model is one of \(Tasks.models.joined(separator: ", "))\n"); return 2 }
        guard let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !key.isEmpty else { say("set ANTHROPIC_API_KEY (skv run anthropic -- …)\n"); return 2 }
        await settleLinks(engine, wait: value("--wait").flatMap(Double.init) ?? 10)
        let md = await Tasks.dryRun(engine, chat: chat, reader: ClaudeTaskReader(key: key), model: model, progress: say)
        await MainActor.run { engine.stop() }
        guard let md else { say("this chat can't be read: not found on a connected machine, or the person never typed in it\n"); return 1 }
        print(md)
        return 0
    }
}
