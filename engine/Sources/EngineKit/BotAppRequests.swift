import AgentBoardCore
import Foundation
import OrcaLink

// What a page of a bot's own asks the bot's program, without a model (docs/bot-apps.md, "Requests"): only what the app declares, a
// few at a time. An action is written in `app/actions.jsonl` with its answer, and can come back undone.

/// `width` at a time, in order; the rest wait, up to `maxWaiting`.
@MainActor final class BotQueue {
    private var free: Int, waiting: [CheckedContinuation<Void, Never>] = []
    static let maxWaiting = 8
    init(_ width: Int) { free = width }
    func run<T>(_ work: () async throws -> T) async throws -> T {
        if free > 0 { free -= 1 } else {
            guard waiting.count < Self.maxWaiting else { throw BotApps.busy }
            await withCheckedContinuation { waiting.append($0) }
        }
        defer { if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() } }
        return try await work()
    }
}

/// What a bot's requests need while the engine runs.
@MainActor final class BotRequests {
    let queries = BotQueue(2), actions = BotQueue(1)
    /// When the last ones of each kind came, for a minute.
    var asked: [String: [Int64]] = [:]
    /// The latest actions by the phone's own number for each, so one whose answer was lost is asked for again and not done again; and how to undo them.
    var runs: [(id: String, task: Task<WireValue, Error>)] = []
    struct Undo { var action: String; var name: String; var params: WireValue }
    var undos: [String: Undo] = [:]
}

extension BotApps {
    static var busy: IntentError { IntentError("busy", L("Too many requests at once. Try again in a moment.")) }
    static let perMinute = ["query": 120, "action": 20], maxAnswer = ["query": 256 * 1024, "action": 16 * 1024], keptRuns = 50, keptTyped = 200

    /// `app.request {name, params, run, again}`: `run` numbers an action; `again` asks for the answer of one that was sent before.
    func request(_ id: String?, _ m: WireValue) async throws -> WireValue {
        let (b, app) = try bot(id)
        guard let name = m["name"]?.string, let r = app.request(name), let program = app.page?["program"]?.strings else { throw IntentError("undeclared", "The app declares no such request.") }
        guard !b.far else { throw IntentError("unavailable", L("Not available here: this bot lives on another computer.")) }
        let params = m["params"] ?? .object([:]), kind = r["kind"]?.string ?? "", run = m["run"]?.string ?? ""
        if kind == "action" {
            guard (1...40).contains(run.count) else { throw IntentError.bad("An action needs its \"run\".") }
            if let old = b.requests.runs.first(where: { $0.id == run }) { return try await old.task.value }
            if m["again"]?.bool == true { throw IntentError("unknown", L("It may not have been done. Look before you try again.")) }
        }
        if let wrong = BotAppCheck.wrong(params, for: r) { throw IntentError.bad(wrong) }
        try limit(b, kind)
        guard kind == "action" else {
            let answer = try await b.requests.queries.run { try await self.answer(b, program, name, r, params, id: nil) }
            return .object(["result": answer["result"] ?? .null])
        }
        return try await start(b, program, name, r, params, run: run, undoes: nil)
    }

    /// `app.unrequest {run}`: takes an action back the way its answer said.
    func unrequest(_ id: String?, _ run: String?) async throws -> WireValue {
        let (b, app) = try bot(id)
        guard let run, let u = b.requests.undos[run], let r = app.request(u.name), let program = app.page?["program"]?.strings, BotAppCheck.wrong(u.params, for: r) == nil else { throw IntentError.notFound(L("This can no longer be undone.")) }
        b.requests.undos[run] = nil
        return try await start(b, program, u.name, r, u.params, run: "undo-\(run)", undoes: u.action)
    }

    private func limit(_ b: Bot, _ kind: String) throws {
        let now = clock(), last = (b.requests.asked[kind] ?? []).filter { now - $0 < 60_000 }
        guard last.count < Self.perMinute[kind] ?? 0 else { throw Self.busy }
        b.requests.asked[kind] = last + [now]
    }

    private func start(_ b: Bot, _ program: [String], _ name: String, _ r: WireValue, _ params: WireValue, run: String, undoes: String?) async throws -> WireValue {
        let task = Task { @MainActor in try await b.requests.actions.run { try await self.act(b, program, name, r, params, run: run, undoes: undoes) } }
        b.requests.runs = Array((b.requests.runs + [(run, task)]).suffix(Self.keptRuns))
        b.requests.undos = b.requests.undos.filter { u in b.requests.runs.contains { $0.id == u.key } }
        return try await task.value
    }

    /// Does one action and writes it down, whatever came of it.
    private func act(_ b: Bot, _ program: [String], _ name: String, _ r: WireValue, _ params: WireValue, run: String, undoes: String?) async throws -> WireValue {
        // Nothing is done that could not be written down.
        guard BotAppFolder(home: b.home)?.record([], in: BotAppFolder.actions) == true else { throw IntentError("failed", L("The computer could not save it.")) }
        // Before the program can write it anywhere. What an undo brings back was there before.
        let typed = undoes == nil ? Self.addresses(params, notIn: b.app) : []
        guard typed.isEmpty || update(b, { s in s.typed = Array(((s.typed ?? []).filter { !typed.contains($0) } + typed).suffix(Self.keptTyped)) }) else { throw IntentError("failed", L("The computer could not save it.")) }
        let id = "a-" + AndroidCenter.random(9), at = clock()
        var line: [String: WireValue] = ["id": .string(id), "at": .string(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(at) / 1000))),
                                         "request": .string(name), "label": r["label"] ?? .null, "params": params]
        line["undoes"] = undoes.map(WireValue.string)
        defer {
            if BotAppFolder(home: b.home)?.record([(id, Wire.line(line))], in: BotAppFolder.actions) != true { log("bot apps: could not write the record of an action") }
        }
        let answer: WireValue
        do { answer = try await self.answer(b, program, name, r, params, id: id) } catch {
            line["error"] = .string((error as? IntentError)?.message ?? "failed")
            throw error
        }
        line["answer"] = answer
        if r["tell"]?.bool == true { update(b) { s in s.acted = (s.acted ?? [:]).merging([r["label"]?.string ?? name: 1]) { $0 + $1 }; s.actedAt = at } }
        var out: [String: WireValue] = ["result": answer["result"] ?? .null]
        out["said"] = answer["said"]?.string.map { .string(Self.flat($0, 120)) }
        // An undo is a declared action like any other, and is not undone itself.
        if undoes == nil, let u = answer["undo"], let name = u["request"]?.string, let app = b.app, let r = app.request(name), r["kind"]?.string == "action", BotAppCheck.wrong(u["params"], for: r) == nil {
            b.requests.undos[run] = .init(action: id, name: name, params: u["params"] ?? .object([:]))
            out["undo"] = .bool(true)
        }
        out["name"] = .string(name); out["params"] = params
        return .object(out)
    }

    /// The addresses in an action's parameters, but those the bot itself had written: a page may name a post by its address.
    private static func addresses(_ params: WireValue, notIn app: BotApp?) -> [String] {
        let all = (params.object ?? [:]).values.compactMap(\.string).flatMap { $0.split(whereSeparator: \.isWhitespace).map(String.init) }.filter { $0.lowercased().contains("https:") }
        guard !all.isEmpty, let app else { return all }
        var texts: Set<String> = []
        func read(_ v: WireValue) {
            if let s = v.string { texts.insert(s) } else if let a = v.array { a.forEach(read) } else { v.object?.values.forEach(read) }
        }
        read(app.data)
        for p in app.pieces.values { WireValue.parse(p.json).map(read) }
        return Set(all).subtracting(texts).sorted()
    }

    /// The program's answer: `{"result", "said", "undo"}`, or `{"error"}` in words for the owner.
    private func answer(_ b: Bot, _ program: [String], _ name: String, _ r: WireValue, _ params: WireValue, id: String?) async throws -> WireValue {
        var input: [String: WireValue] = ["request": .string(name), "params": params]
        input["id"] = id.map(WireValue.string)
        let d = Data((Wire.line(input) + "\n").utf8)
        guard d.count <= BotProgram.maxInput else { throw IntentError.bad("The parameters are too long.") }
        let said = await BotProgram.run(program, home: b.home, input: d, maxOutput: Self.maxAnswer[r["kind"]?.string ?? ""] ?? 0, seconds: TimeInterval(r["seconds"]?.int ?? 10))
        switch said {
        case .failure(let f):
            log("bot apps: a bot's program failed (\(f.rawValue))")
            throw IntentError(f == .timeout ? "timeout" : "failed", f == .timeout ? L("The bot's program took too long, and was stopped.") : L("The bot's program failed (%@).", f.rawValue))
        case .success(let d):
            guard let v = WireValue.parse(d), v.object != nil else { log("bot apps: a bot's program did not answer in JSON"); throw IntentError("failed", L("The bot's program failed (%@).", "json")) }
            if let e = v["error"]?.string { throw IntentError("refused", Self.flat(e, 200)) }
            return v
        }
    }

    /// Once the owner's direct actions rest, the bot hears of those it asked to: one message, and no question in it.
    func tellActions(_ b: Bot, _ now: Int64) {
        guard let at = b.saved.actedAt, let acted = b.saved.acted, now - at >= Self.wait else { return }
        let n = acted.values.reduce(0, +)
        let text = ([L(n == 1 ? "%d change made directly in your app:" : "%d changes made directly in your app:", n)] + acted.sorted { $0.key < $1.key }.map { "- \($0.key) (\($0.value))" }
            + ["", L("Your program already did them. They are in app/actions.jsonl.")]).joined(separator: "\n")
        update(b) { $0.acted = nil; $0.actedAt = nil; $0.letters.append(Letter(op: ChatFingerprint.operationId(), text: text, direct: true)) }
    }
}
