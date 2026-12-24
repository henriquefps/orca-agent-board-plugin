import AgentBoardCore
import Foundation

// The first ledger from a file (docs/tasks.md, "Importing a list"): `--tasks-import <file>` checks it and leaves it in
// `tasks/import/` for the engine that serves, the ledger's only writer, which takes it in at its next read of the board
// and leaves its answer beside it.

/// A chat of the file, by what is known outside Orca.
struct TaskImportChat: Codable, Equatable {
    var computer: String, project: String, title: String
    var transcript: String?
    var session: String?
    /// The time of the last message read there.
    var readThrough: Int64?

    /// Its id while the board does not show it.
    var id: String { session ?? "x" + inboxHash([computer, project, title, transcript ?? ""].joined(separator: "|")) }
}

/// What a task was when it was imported: untouched since, a newer file may replace it.
struct TaskImportMark: Codable, Equatable { var hash: String; var touchedAt: Int64; var events: Int }

struct TaskImport {
    var chats: [String: TaskImportChat] = [:]
    /// Each with its chats and events naming the file's chat ids.
    var tasks: [LedgerTask] = []

    /// The file, or the first thing wrong in it and where.
    init(_ data: Data) throws {
        guard let root = WireValue.parse(data), root.object != nil else { throw IntentError.bad("not a JSON object") }
        func at(_ path: String, _ why: String) -> IntentError { .bad("\(path): \(why)") }
        func text(_ v: WireValue, _ k: String, _ path: String, max: Int = 400) throws -> String {
            guard let s = v[k]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { throw at("\(path).\(k)", "missing") }
            return InboxAI.clip(s, max)
        }
        func optional(_ v: WireValue, _ k: String, _ path: String, max: Int = 400) throws -> String? {
            guard let x = v[k], x != .null, x.string?.isEmpty != true else { return nil }
            guard x.string != nil else { throw at("\(path).\(k)", "not a text") }
            return try text(v, k, path, max: max)
        }
        func time(_ v: WireValue, _ k: String, _ path: String) throws -> Int64? {
            guard let s = try optional(v, k, path) else { return nil }
            let f = ISO8601DateFormatter()
            f.formatOptions = s.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
            guard let d = f.date(from: s) else { throw at("\(path).\(k)", "not an ISO 8601 time with an offset") }
            return Int64(d.timeIntervalSince1970 * 1000)
        }
        func one<T: RawRepresentable>(_: T.Type, _ s: String, _ path: String) throws -> T where T.RawValue == String {
            guard let x = T(rawValue: s) else { throw at(path, "unknown value") }
            return x
        }
        guard root["version"]?.int == 1 else { throw at("version", "must be 1") }
        for (n, c) in (root["chats"]?.array ?? []).enumerated() {
            let p = "chats[\(n)]", id = try text(c, "id", p)
            guard chats[id] == nil else { throw at("\(p).id", "used twice") }
            chats[id] = TaskImportChat(computer: try text(c, "computer", p), project: try text(c, "project", p), title: try text(c, "title", p),
                                       transcript: try optional(c, "transcript", p), session: try optional(c, "session", p).map(bareSessionId), readThrough: try time(c, "readThrough", p))
        }
        var keys: Set<String> = []
        for (n, v) in (root["tasks"]?.array ?? []).enumerated() {
            let p = "tasks[\(n)]", key = try text(v, "key", p)
            guard keys.insert(key).inserted else { throw at("\(p).key", "used twice") }
            func chat(_ v: WireValue, _ path: String) throws -> String {
                let id = try text(v, "chat", path)
                guard chats[id] != nil else { throw at("\(path).chat", "not in chats") }
                return id
            }
            guard let asked = try time(v, "asked", p) else { throw at("\(p).asked", "missing") }
            guard let touched = try time(v, "touched", p) else { throw at("\(p).touched", "missing") }
            var t = LedgerTask(id: "ti" + inboxHash(key), title: try text(v, "title", p, max: 200), state: try one(TaskState.self, try text(v, "state", p), "\(p).state"),
                               stateAt: touched, askedAt: asked, touchedAt: touched)
            t.status = try optional(v, "status", p) ?? ""
            if t.state == .you { t.expects = try optional(v, "expects", p) ?? t.status }
            for (i, s) in (v["steps"]?.array ?? []).enumerated() {
                let q = "\(p).steps[\(i)]"
                t.steps.append(TaskStep(title: try text(s, "title", q), done: s["done"]?.bool ?? false, proof: try optional(s, "proof", q), at: try time(s, "at", q)))
            }
            for (i, c) in (v["chats"]?.array ?? []).enumerated() {
                let q = "\(p).chats[\(i)]", id = try chat(c, q)
                guard !t.chats.contains(where: { $0.id == id }) else { throw at("\(q).chat", "used twice") }
                var out = TaskChat(id: id, role: try one(TaskRole.self, try text(c, "role", q), "\(q).role"))
                out.waiting = try time(c, "waiting", q)
                t.chats.append(out)
            }
            guard !t.chats.isEmpty else { throw at("\(p).chats", "missing") }
            func step(_ v: WireValue, _ path: String) throws -> Int? {
                guard let s = v["step"]?.int else { return nil }
                guard t.steps.indices.contains(s - 1) else { throw at("\(path).step", "not one of the task's steps") }
                return s
            }
            for (i, h) in (v["history"]?.array ?? []).enumerated() {
                let q = "\(p).history[\(i)]", by = try text(h, "by", q)
                guard ["person", "agent", "mail", "fact"].contains(by) else { throw at("\(q).by", "unknown value") }
                guard let when = try time(h, "at", q) else { throw at("\(q).at", "missing") }
                let state = try optional(h, "state", q).map { try one(TaskState.self, $0, "\(q).state") }, s = try step(h, q)
                t.history.append(TaskEvent(at: when, by: by, what: state != nil ? "state" : s != nil ? "step" : "note", state: state, step: s.map { t.steps[$0 - 1].title },
                                           text: try optional(h, "text", q) ?? "", chat: h["chat"] == nil || h["chat"] == .null ? nil : try chat(h, q)))
            }
            t.history.sort { $0.at < $1.at }
            t.stateAt = try time(v, "stateAt", p) ?? t.history.last { $0.state != nil }?.at ?? touched
            for (i, l) in (v["links"]?.array ?? []).enumerated() {
                let q = "\(p).links[\(i)]", kind = try text(l, "kind", q), repo = try text(l, "repo", q), ref = try text(l, "ref", q), state = try optional(l, "state", q)
                let states = ["pr": ["open", "draft", "merged", "closed", "unknown"], "release": ["published", "pending"]]
                guard let known = states[kind] else { throw at("\(q).kind", "unknown value") }
                guard state.map(known.contains) ?? true else { throw at("\(q).state", "unknown value") }
                let url = kind == "pr" ? "https://github.com/\(repo)/pull/\(ref.drop { $0 == "#" })" : "https://github.com/\(repo)/releases/tag/\(ref)"
                guard repo.split(separator: "/").count == 2, var link = TaskLink(ref: url, repo: nil, state: state), link.kind == kind else { throw at(q, "repo must be owner/name and ref a number or a tag") }
                link.step = try step(l, q)
                t.links.append(link)
            }
            // What the file says of it, its chats included: the same again changes nothing.
            let said = t.chats.compactMap { chats[$0.id]?.id }.joined(separator: "|")
            let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
            t.imported = TaskImportMark(hash: inboxHash(said + String(decoding: (try? enc.encode(t)) ?? Data(), as: UTF8.self)), touchedAt: touched, events: t.history.count + 1)
            tasks.append(t)
        }
        guard !tasks.isEmpty || !chats.isEmpty else { throw at("tasks", "missing") }
    }
}

extension Tasks {
    /// Takes in the files `--tasks-import` left, and answers each beside it.
    func takeImports() {
        guard let dir = store.map({ "\($0.dir)/import" }), let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
        for name in names.sorted() where name.hasSuffix(".json") {
            let path = "\(dir)/\(name)"
            guard let d = FileManager.default.contents(atPath: path) else { continue }
            var answer = "not a list of tasks\n"
            do { answer = take(try TaskImport(d)) } catch { answer = "refused: \((error as? IntentError)?.message ?? "\(error)")\n" }
            unlink(path)
            InboxStore(dir: dir).write(Data(answer.utf8), to: "\(path.dropLast(5)).txt")
        }
    }

    /// The file's tasks in the ledger. One the ledger has already stays as it is, unless nothing happened to it since it was
    /// imported and the file says something new.
    func take(_ file: TaskImport) -> String {
        var ids: [String: String] = [:], missing: [String] = []
        for (name, c) in file.chats.sorted(by: { $0.key < $1.key }) {
            let sid = match(c)
            ids[name] = sid ?? c.id
            if sid == nil { missing.append(name); if c.session == nil { imports[c.id] = c } }
            if let sid = sid ?? c.session, let at = c.readThrough { readThrough(sid, at) }
        }
        var added = 0, updated = 0, kept = 0, touched: [String] = []
        for var t in file.tasks {
            if joined[t.id] != nil { kept += 1; continue }
            if let old = tasks[t.id] {
                guard Self.untouched(old), old.imported?.hash != t.imported?.hash else { kept += 1; continue }
                updated += 1
            } else { added += 1 }
            t.chats = t.chats.map { c in
                var c = c
                if let of = file.chats[c.id] { c.title = of.title; c.machine = of.computer; c.project = of.project }
                c.id = ids[c.id] ?? c.id
                fill(&c)
                return c
            }
            for i in t.history.indices { t.history[i].chat = t.history[i].chat.map { ids[$0] ?? $0 } }
            t.history.append(TaskEvent(at: clock(), by: "import", what: "imported"))
            t.fillActed()
            tasks[t.id] = t
            touched.append(t.id)
        }
        save(touched)
        saveChats()
        log("tasks: imported \(added) new, \(updated) updated, \(kept) kept; \(file.chats.count - missing.count) of \(file.chats.count) chats on the board")
        return "\(added) tasks added, \(updated) updated, \(kept) kept as they are\n\(file.chats.count - missing.count) of \(file.chats.count) chats found on the board"
            + (missing.isEmpty ? "" : "; not found: \(missing.joined(separator: ", ")) (they keep their titles, and are linked if they appear)") + "\n"
    }

    /// Nothing happened to the task since it was imported. (Its own function: inside `take`, Swift 6.3's optimizer crashes.)
    private static func untouched(_ t: LedgerTask) -> Bool {
        !t.discarded && t.personAt == nil && t.imported?.events == t.history.count && t.imported?.touchedAt == t.touchedAt
    }

    /// The board's chat a file's chat is: by its session, else the only one with its title in its project on its computer. A
    /// computer the board has no such name for narrows nothing.
    func match(_ c: TaskImportChat) -> String? {
        if let s = c.session { return places[s] == nil ? nil : s }
        func flat(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let here = ProcessInfo.processInfo.hostName.split(separator: ".").first.map(String.init) ?? "", computer = flat(c.computer)
        let host = computer == flat(here) ? flat(LOCAL_HOST) : computer
        let known = places.values.contains { flat($0.machine) == host }
        let hits = places.filter { flat($0.value.title) == flat(c.title) && (!known || flat($0.value.machine) == host) && $0.value.folders.contains { flat($0) == flat(c.project) } }
        return hits.count == 1 ? hits.first?.key : nil
    }

    /// The chat was read up to `at` outside: its turns are followed from there, and nothing before it is read again.
    func readThrough(_ sid: String, _ at: Int64) {
        var r = chats[sid] ?? TaskChatRecord()
        guard r.imported ?? .min < at else { return }
        r.imported = at
        if r.from == nil, r.back == nil {
            r.mark = TaskMark(at: at); r.seen = 0; r.built = true
        } else if let from = r.from, from.at > at, r.back?.at ?? .min < at {
            r.back = TaskMark(at: at); r.built = false // what lies between is the person's to read
        }
        chats[sid] = r
        failed[sid] = nil
    }

    /// Imported chats the board shows now: their tasks take the chat, and its turns are followed from where it was read.
    func matchImports() {
        for (id, c) in imports {
            guard let sid = match(c) else { continue }
            imports[id] = nil
            for var t in tasks.values where t.chats.contains(where: { $0.id == id }) {
                if t.chats.contains(where: { $0.id == sid }) { t.chats.removeAll { $0.id == id } }
                for i in t.chats.indices where t.chats[i].id == id { t.chats[i].id = sid; fill(&t.chats[i]) }
                for i in t.history.indices where t.history[i].chat == id { t.history[i].chat = sid }
                tasks[t.id] = t
                save([t.id])
            }
            if let at = c.readThrough { readThrough(sid, at) }
            saveChats()
        }
    }
}

extension EngineMain {
    /// `--tasks-import <file.json>`: checks the file, hands it to the engine that serves, and prints its answer.
    static func tasksImport(args: [String], paths: EnginePaths, wait: Double = 45) async -> Int32 {
        func say(_ s: String) { FileHandle.standardError.write(Data(s.utf8)) }
        guard let i = args.firstIndex(of: "--tasks-import"), i + 1 < args.count, let d = FileManager.default.contents(atPath: args[i + 1]) else {
            say("usage: --tasks-import <file.json>\n"); return 2
        }
        do { _ = try TaskImport(d) } catch { say("refused, nothing imported: \((error as? IntentError)?.message ?? "\(error)")\n"); return 1 }
        let dir = "\(paths.config)/tasks/import", name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(getpid())"
        InboxStore(dir: dir).write(d, to: "\(dir)/\(name).json")
        guard FileManager.default.fileExists(atPath: "\(dir)/\(name).json") else { say("can't write in \(dir)\n"); return 1 }
        let until = Date().addingTimeInterval(wait)
        while Date() < until {
            if let a = FileManager.default.contents(atPath: "\(dir)/\(name).txt") {
                unlink("\(dir)/\(name).txt")
                let s = String(decoding: a, as: UTF8.self)
                print(s, terminator: "")
                return s.hasPrefix("refused") ? 1 : 0
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        print("checked and left for the service (agent-board-serve), which imports it when it next reads the board")
        return 0
    }
}
