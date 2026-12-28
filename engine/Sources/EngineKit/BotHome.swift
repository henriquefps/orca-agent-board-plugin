import AgentBoardCore
import Foundation
import OrcaLink

// What the engine reads and writes in a bot's home (docs/bot-apps.md): under `app/`, a draft's folder and
// `skills/bot-app/`, never through a link. On this computer with file descriptors; on another one with Orca's `files.*`
// over the pairing, the calls Orca's own clients make.

/// A name in a folder. A link is neither a folder nor a file here.
struct BotEntry { var isFolder = false, isFile = false }

protocol BotHome: Sendable {
    /// The names in a folder (`""`: the home); nil when it is not there.
    func list(_ dir: String) async throws -> [String: BotEntry]?
    /// Changes when the file is written or replaced; nil when it is not there.
    func stamp(_ path: String) async throws -> String?
    /// Its first `max` + 1 bytes, with the stamp of the file they came from.
    func read(_ path: String, max: Int) async throws -> (data: Data, stamp: String)?
    /// Writes a new file, with its folder; an error when there is one.
    func create(_ path: String, _ data: Data) async throws
    /// Writes over a plain file.
    func overwrite(_ path: String, _ data: Data) async throws
    func append(_ path: String, _ data: Data) async throws
    /// A file, or the link itself.
    func remove(_ path: String) async throws
    func removeFolder(_ path: String) async throws
}

extension BotHome {
    /// Text of ours in place of what `old` says is there.
    func put(_ path: String, _ data: Data, over old: BotEntry?) async throws {
        if old?.isFile == true { return try await overwrite(path, data) }
        if old != nil { try await remove(path) }
        try await create(path, data)
    }
    /// The names in a folder whose every step is a plain folder; nil when one is not.
    func plain(_ path: String) async throws -> [String: BotEntry]? {
        var at = ""
        for step in path.split(separator: "/") {
            guard try await list(at)?[String(step)]?.isFolder == true else { return nil }
            at += (at.isEmpty ? "" : "/") + step
        }
        return try await list(at)
    }
}

/// A home on another computer. Orca follows links, so whoever reads looks at `list` first, and compares the stamp after.
struct FarBotHome: BotHome {
    let port: ChatPort
    /// `id:<worktree id>`.
    let worktree: String

    /// The computer did not answer, which says nothing about its files.
    static func unreached(_ e: Error) -> Bool {
        guard let r = e as? RPCError else { return true }
        return ["runtime_timeout", "remote_runtime_unavailable"].contains(r.code)
    }

    private func call(_ method: String, _ path: String, _ more: [String: Any] = [:]) async throws -> LinkJSON {
        try await port.hostFiles(method, LinkJSON(more.merging(["worktree": worktree, "relativePath": path]) { $1 }))
    }
    /// Orca's clients say on which computer they take the workspace to be (its own), and Orca refuses when it is not.
    private func change(_ method: String, _ path: String, _ more: [String: Any] = [:]) async throws {
        _ = try await call(method, path, more.merging(["expectedExecutionHostId": "local"]) { $1 })
    }
    private func found<T>(_ f: () async throws -> T) async throws -> T? {
        do { return try await f() } catch let e as RPCError where e.message.hasPrefix("ENOENT") { return nil }
    }
    private func stamp(_ j: LinkJSON) -> String { ["size", "mtime", "ctime"].map { (j[$0].raw as? NSNumber)?.stringValue ?? "" }.joined(separator: ".") }

    func list(_ dir: String) async throws -> [String: BotEntry]? {
        try await found { try await call("readDir", dir) }.map { all in
            Dictionary(all.array.map { e in
                let link = e["isSymlink"].isTrue, folder = e["isDirectory"].isTrue
                return (e["name"].string, BotEntry(isFolder: folder && !link, isFile: !folder && !link))
            }) { a, _ in a }
        }
    }
    func stamp(_ path: String) async throws -> String? { try await found { stamp(try await call("stat", path)) } }

    func read(_ path: String, max: Int) async throws -> (data: Data, stamp: String)? { try await read(path, from: 0, max: max) }
    func read(_ path: String, from: Int64, max: Int) async throws -> (data: Data, stamp: String)? {
        try await found {
            var data = Data(), first: String?
            while true {
                let j = try await call("readChunk", path, ["offset": from + Int64(data.count), "length": min(max + 1 - data.count, FileMethod.maxChunk)])
                let c = try FileChunk(j), s = stamp(j)
                guard first == nil || first == s else { throw RPCError(code: "changed", message: "The file changed while it was read.") }
                first = s
                data += c.data
                if c.eof || c.data.isEmpty || data.count > max { return (data, s) }
            }
        }
    }

    private func bytes(_ path: String, _ data: Data, append: Bool) async throws {
        try await change("writeBase64Chunk", path, ["contentBase64": data.base64EncodedString(), "append": append, "createMode": 0o600])
    }
    func create(_ path: String, _ data: Data) async throws { try await bytes(path, data, append: false) }
    func append(_ path: String, _ data: Data) async throws { try await bytes(path, data, append: true) }
    func overwrite(_ path: String, _ data: Data) async throws { try await change("write", path, ["content": String(decoding: data, as: UTF8.self)]) }
    func remove(_ path: String) async throws { try await change("delete", path) }
    func removeFolder(_ path: String) async throws { try await change("delete", path, ["recursive": true]) }

    /// Adds to `app/decisions.jsonl` the decisions it does not have yet; false when it can't be written there.
    func record(_ lines: [(id: String, line: String)]) async throws -> Bool {
        let path = "app/\(BotAppFolder.record)", tail = 2 << 20
        guard let app = try await plain("app") else { return false }
        guard let old = app[BotAppFolder.record] else { try await create(path, BotAppFolder.unrecorded(lines, after: "")); return true }
        guard old.isFile else { return false }
        let size = FileStat(try await call("stat", path)).size
        let end = try await read(path, from: max(0, size - Int64(tail)), max: tail)?.data ?? Data()
        let new = BotAppFolder.unrecorded(lines, after: String(decoding: end, as: UTF8.self))
        if !new.isEmpty { try await append(path, new) }
        return true
    }

    /// `app/chosen/` with these files, or without it (nil); `pages`: names it may have written before.
    func choose(_ files: [(name: String, data: Data)]?, clear pages: Set<String>) async throws -> Bool {
        let dir = "app/\(BotAppFolder.chosen)", ours = pages.union([BotAppFolder.screen])
        guard let app = try await plain("app") else { return files == nil }
        if let there = app[BotAppFolder.chosen] {
            guard there.isFolder else { return files == nil }
            let old = Set((try await list(dir) ?? [:]).keys)
            for name in old.intersection(ours) { try await remove("\(dir)/\(name)") }
            if files == nil, old.isSubset(of: ours) { try await removeFolder(dir) }
        }
        for (name, data) in files ?? [] { try await create("\(dir)/\(name)", data) }
        return true
    }
}

/// A home on this computer, for what is looked at there now and then: the drafts and the skill.
struct LocalBotHome: BotHome {
    let path: String
    private struct Failed: Error {}

    private func split(_ path: String) -> (dir: String, name: String) { ((path as NSString).deletingLastPathComponent, (path as NSString).lastPathComponent) }
    private func at<T>(_ path: String, _ f: (_ fd: Int32, _ name: String) -> T?) throws -> T {
        let (dir, name) = split(path)
        guard let folder = BotAppFolder(home: self.path, dir), let r = folder.using({ f($0, name) }) else { throw Failed() }
        return r
    }

    func list(_ dir: String) async throws -> [String: BotEntry]? {
        guard let folder = BotAppFolder(home: path, dir) else { return nil }
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.isEmpty ? path : "\(path)/\(dir)")
        return folder.using { fd in
            Dictionary(names.compactMap { name in
                var s = stat()
                guard fstatat(fd, name, &s, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
                return (name, BotEntry(isFolder: s.st_mode & S_IFMT == S_IFDIR, isFile: s.st_mode & S_IFMT == S_IFREG))
            }) { a, _ in a }
        }
    }
    func stamp(_ path: String) async throws -> String? {
        let (dir, name) = split(path)
        return BotAppFolder(home: self.path, dir)?.stamp(of: name)
    }
    func read(_ path: String, max: Int) async throws -> (data: Data, stamp: String)? {
        let (dir, name) = split(path)
        guard let folder = BotAppFolder(home: self.path, dir), let s = folder.stamp(of: name) else { return nil }
        guard let d = folder.bytes(name, max: max) else { throw Failed() }
        return (d, s)
    }
    private func write(_ path: String, _ data: Data, _ flags: Int32) throws {
        let ok = try at(path) { fd, name -> Bool? in
            let f = openat(fd, name, O_WRONLY | O_NOFOLLOW | O_CLOEXEC | flags, 0o600)
            return f >= 0 && (try? FileHandle(fileDescriptor: f, closeOnDealloc: true).write(contentsOf: data)) != nil
        }
        if !ok { throw Failed() }
    }
    func create(_ path: String, _ data: Data) async throws {
        let (dir, _) = split(path), (above, last) = split(dir)
        BotAppFolder(home: self.path, above)?.using { _ = mkdirat($0, last, 0o755) }
        try write(path, data, O_CREAT | O_EXCL)
    }
    /// Whole at once: a new file takes its name.
    func overwrite(_ path: String, _ data: Data) async throws {
        let (dir, name) = split(path), new = ".\(name).new"
        try? await remove("\(dir)/\(new)")
        try write("\(dir)/\(new)", data, O_CREAT | O_EXCL)
        if try at(path, { fd, name in renameat(fd, new, fd, name) }) != 0 { throw Failed() }
    }
    func append(_ path: String, _ data: Data) async throws { try write(path, data, O_APPEND) }
    func remove(_ path: String) async throws { if try at(path, { unlinkat($0, $1, 0) }) != 0 { throw Failed() } }
    func removeFolder(_ path: String) async throws { if try at(path, { unlinkat($0, $1, AT_REMOVEDIR) }) != 0 { throw Failed() } }
}

/// An app's files as they were read from a bot's home: one version of them once a second look finds the same.
struct BotAppCopy: BotAppFiles {
    struct Part { var stamp: String; var content: Result<Data, BotAppError> }
    var parts: [String: Part] = [:]
    var stamp: String { parts.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value.stamp)" }.joined(separator: "|") }

    func stamp(_ pages: [String]) -> String { stamp }
    func stamp(of name: String) -> String? { parts[name]?.stamp }
    func partFiles() -> Result<[String], BotAppError> {
        if case .failure(let e)? = parts[BotAppFolder.parts]?.content { return .failure(e) }
        return .success(parts.keys.filter { $0.hasPrefix(BotAppFolder.parts + "/") }.sorted())
    }
    func read(_ name: String) -> Result<Data, BotAppError> { parts[name]?.content ?? .failure(.missing(name)) }

    /// Reads the folder; what `old` has and did not change is not read again. Nil when there is no such folder.
    init?(_ home: BotHome, _ dir: String, old: BotAppCopy? = nil) async throws {
        guard let names = try await home.list(dir) else { return nil }
        for name in [BotAppFolder.screen, BotAppFolder.data] { parts[name] = try await Self.part(home, dir, name, names[name], old?.parts[name]) }
        let (pages, whole) = pageNames()
        for name in pages { parts[name] = try await Self.part(home, dir, name, names[name], old?.parts[name]) }
        guard whole, let folder = names[BotAppFolder.parts] else { return }
        guard folder.isFolder else { parts[BotAppFolder.parts] = Part(stamp: "link", content: .failure(.notFolder(BotAppFolder.parts))); return }
        let there = try await home.list("\(dir)/\(BotAppFolder.parts)") ?? [:]
        switch BotAppFolder.partFiles(there.keys) {
        case .failure(let e): parts[BotAppFolder.parts] = Part(stamp: e.text, content: .failure(e))
        case .success(let all):
            // One too many is read, for the check to say so. Eight at a time: each is a call over the link.
            let files = Array(all.prefix(BotAppFolder.maxParts + 1)), last = old?.parts ?? [:]
            for at in stride(from: 0, to: files.count, by: 8) {
                try await withThrowingTaskGroup(of: (String, Part).self) { group in
                    for f in files[at..<min(at + 8, files.count)] {
                        let entry = there[String(f.dropFirst(BotAppFolder.parts.count + 1))], old = last[f]
                        group.addTask { (f, try await Self.part(home, dir, f, entry, old)) }
                    }
                    for try await (f, p) in group { parts[f] = p }
                }
            }
        }
    }
    private static func part(_ home: BotHome, _ dir: String, _ name: String, _ entry: BotEntry?, _ old: Part?) async throws -> Part {
        let missing = Part(stamp: "-", content: .failure(.missing(name)))
        guard let entry else { return missing }
        guard entry.isFile else { return Part(stamp: "link", content: .failure(.notPlain(name))) }
        guard let now = try await home.stamp("\(dir)/\(name)") else { return missing }
        if let old, old.stamp == now { return old }
        let max = BotAppFolder.limit(name)
        guard let (d, s) = try await home.read("\(dir)/\(name)", max: max) else { return missing }
        return Part(stamp: s, content: d.count > max ? .failure(.large(name)) : .success(d))
    }
}

/// The skill `bot-app` of this version (`skills/bot-app`, beside the web app's folder).
struct BotSkill {
    static let dir = "skills/bot-app", main = "SKILL.md"
    private static let mark = "<!-- Orca Agents "
    let version: String
    /// By path in the folder.
    let files: [String: Data]

    init?(_ folder: String, version: String = ENGINE_VERSION) {
        var files: [String: Data] = [:]
        for path in FileManager.default.enumerator(atPath: folder)?.compactMap({ $0 as? String }) ?? [] {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: "\(folder)/\(path)", isDirectory: &isDir), !isDir.boolValue else { continue }
            files[path] = FileManager.default.contents(atPath: "\(folder)/\(path)")
        }
        guard let text = files[Self.main] else { return nil }
        files[Self.main] = text + Data("\n\(Self.mark)\(version) -->\n".utf8)
        self.version = version; self.files = files
    }

    /// Brings a bot's copy to this version: only where there is one, only these files, and never back from a newer one.
    /// How many it wrote.
    func keep(in home: BotHome) async throws -> Int {
        guard let have = try await home.plain(Self.dir), have[Self.main]?.isFile == true,
              let main = try await home.read("\(Self.dir)/\(Self.main)", max: 256 * 1024) else { return 0 }
        let text = String(decoding: main.data, as: UTF8.self)
        guard text.contains("Orca Agents") else { return 0 } // another skill of that name
        if let r = text.range(of: Self.mark, options: .backwards) {
            let theirs = text[r.upperBound...].prefix { !$0.isWhitespace }
            if theirs.compare(version, options: .numeric) == .orderedDescending { return 0 }
        }
        var wrote = 0, folders = ["": have]
        for (path, data) in files.sorted(by: { $0.key < $1.key }) {
            let sub = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
            if folders[sub] == nil {
                if let e = have[String(sub.prefix { $0 != "/" })], !e.isFolder { continue }
                folders[sub] = try await home.list("\(Self.dir)/\(sub)") ?? [:]
            }
            let old = folders[sub]![name], full = "\(Self.dir)/\(path)"
            if old?.isFolder == true { continue }
            if old?.isFile == true, try await home.read(full, max: data.count)?.data == data { continue }
            try await home.put(full, data, over: old)
            wrote += 1
        }
        return wrote
    }
}
