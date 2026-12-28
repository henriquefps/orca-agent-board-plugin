import AgentBoardCore
import Foundation

// A bot's app on the phone (docs/bot-apps.md): the files a bot writes in its home's `app/` folder, read without leaving
// that folder and checked before anything of them is used. `--check-app` runs the same check for a bot. The format is a
// subset of A2UI 1.0; its texts are for a model that corrects its file, so they stay in English.

/// Where an app's files are read from.
protocol BotAppFiles {
    /// Differs when a file was written or replaced (`pages`: the Custom blocks').
    func stamp(_ pages: [String]) -> String
    /// A plain file's content, or what is wrong with it.
    func read(_ name: String) -> Result<Data, BotAppError>
}
extension BotAppFiles {
    /// The pages that screen.json's Custom blocks name now.
    func pageNames() -> [String] {
        guard case .success(let d) = read(BotAppFolder.screen), let all = BotApp.json(d)?["createSurface"]?["components"]?.array else { return [] }
        return Set(all.filter { $0["component"]?.string == "Custom" }.compactMap { $0["page"]?.string }.filter(BotAppPage.named)).sorted()
    }
}

/// A bot's `app/` folder, held open: each file is opened by its name in it, never through a link.
final class BotAppFolder: BotAppFiles {
    static let screen = "screen.json", data = "data.json", record = "decisions.jsonl"
    static let limits = [screen: 64 * 1024, data: 512 * 1024], pageLimit = 128 * 1024
    static func limit(_ name: String) -> Int { limits[name] ?? pageLimit }
    /// Where the engine puts the screen the owner went back to.
    static let chosen = "chosen"
    private let fd: Int32

    /// The folder itself (`--check-app`).
    init?(_ path: String) {
        fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        if fd < 0 { return nil }
    }
    /// `app` (or another folder) in a bot's home; nil when it has none, or when a step to it is a link.
    init?(home: String, _ path: String = "app") {
        var at = open(home, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        for step in path.split(separator: "/") where at >= 0 {
            let next = openat(at, String(step), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            close(at)
            at = next
        }
        fd = at
        if fd < 0 { return nil }
    }
    deinit { if fd >= 0 { close(fd) } }

    func using<T>(_ f: (Int32) -> T) -> T { withExtendedLifetime(self) { f(fd) } }

    func stamp(_ pages: [String]) -> String { ([Self.screen, Self.data] + pages).map { stamp(of: $0) ?? "-" }.joined(separator: "|") }
    func stamp(of name: String) -> String? {
        var s = stat()
        guard fstatat(fd, name, &s, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
        #if canImport(Darwin)
        let t = s.st_mtimespec
        #else
        let t = s.st_mtim
        #endif
        return "\(s.st_ino).\(s.st_size).\(t.tv_sec).\(t.tv_nsec)"
    }

    func read(_ name: String) -> Result<Data, BotAppError> {
        guard let d = bytes(name, max: Self.limit(name)) else { return .failure(errno == ENOENT ? .missing(name) : .notPlain(name)) }
        return d.count > Self.limit(name) ? .failure(.large(name)) : .success(d)
    }
    /// The first `max` + 1 bytes of a plain file; nil with `errno` when it is none.
    func bytes(_ name: String, max: Int) -> Data? {
        let f = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard f >= 0 else { return nil }
        let h = FileHandle(fileDescriptor: f, closeOnDealloc: true)
        var s = stat()
        guard fstat(f, &s) == 0, s.st_mode & S_IFMT == S_IFREG, let d = try? h.read(upToCount: max + 1) ?? Data() else { errno = EINVAL; return nil }
        return d
    }

    /// Writes the screen the owner went back to in `chosen/`, or takes it away (nil); `pages`: names it may have written before.
    func choose(_ files: [(name: String, data: Data)]?, clear pages: Set<String>) -> Bool {
        if files != nil { _ = mkdirat(fd, Self.chosen, 0o700) }
        let d = openat(fd, Self.chosen, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard d >= 0 else { return files == nil }
        defer { close(d) }
        for name in pages.union([Self.screen]) { _ = unlinkat(d, name, 0) }
        guard let files else { _ = unlinkat(fd, Self.chosen, AT_REMOVEDIR); return true }
        for (name, data) in files {
            let f = openat(d, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard f >= 0, (try? FileHandle(fileDescriptor: f, closeOnDealloc: true).write(contentsOf: data)) != nil else { return false }
        }
        return true
    }

    /// Adds to the record the decisions it does not have yet (`id` and line); false when it can't be written.
    func record(_ lines: [(id: String, line: String)]) -> Bool {
        let f = openat(fd, Self.record, O_RDWR | O_APPEND | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard f >= 0 else { return false }
        let h = FileHandle(fileDescriptor: f, closeOnDealloc: true)
        var s = stat()
        guard fstat(f, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { return false }
        // A delivery tried again after a restart: its lines are at the end.
        try? h.seek(toOffset: UInt64(max(0, Int64(s.st_size) - (2 << 20))))
        let tail = String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
        let new = Self.unrecorded(lines, after: tail)
        return new.isEmpty || (try? h.write(contentsOf: new)) != nil
    }
    /// What to add after `tail`, the end of the record.
    static func unrecorded(_ lines: [(id: String, line: String)], after tail: String) -> Data {
        let new = lines.filter { !tail.contains("\"id\":\"\($0.id)\"") }.map { $0.line + "\n" }.joined()
        return Data((new.isEmpty || tail.isEmpty || tail.utf8.last == 0x0A ? new : "\n" + new).utf8)
    }
}

struct BotAppError: Error, Equatable {
    var text: String
    static func missing(_ name: String) -> Self { .init(text: "\(name): is missing. Write it in this folder.") }
    static func notPlain(_ name: String) -> Self { .init(text: "\(name): can't be read. It must be a plain file, not a link.") }
    static func large(_ name: String) -> Self { .init(text: "\(name): is larger than \(BotAppFolder.limit(name) / 1024) KB, the most allowed.") }
}
struct BotAppErrors: Error { var list: [String] }

/// A checked app.
struct BotApp {
    static let catalog = "https://github.com/henriquefps/orca-agent-board-plugin/bot-apps/v1"
    typealias Part = [String: WireValue]

    let components: [WireValue]
    let data: WireValue
    let parts: [String: Part]
    /// The Custom blocks' pages, by file name.
    var pages: [String: String] = [:]
    /// The bot's words for its latest change of the screen, and the screen of the owner's it started from.
    var title: String?, why: String?, basedOn: String?

    /// The same for the same blocks and pages, whatever the bot says about them.
    var screenId: String {
        let whole = WireValue.object(["components": .array(components), "pages": .object(pages.mapValues(WireValue.string))])
        return "s-" + inboxHash(String(decoding: whole.encoded(), as: UTF8.self))
    }

    /// Reads and checks the folder's files.
    static func load(_ folder: BotAppFiles) -> Result<BotApp, BotAppErrors> {
        var errors: [String] = [], files: [String: Data] = [:]
        for name in [BotAppFolder.screen, BotAppFolder.data] {
            switch folder.read(name) {
            case .success(let d): files[name] = d
            case .failure(let e): errors.append(e.text)
            }
        }
        for name in folder.pageNames() {
            switch folder.read(name) {
            case .success(let d): files[name] = d
            case .failure(let e): errors.append(e.text)
            }
        }
        guard errors.isEmpty else { return .failure(BotAppErrors(list: errors)) }
        let screen = files.removeValue(forKey: BotAppFolder.screen)!, data = files.removeValue(forKey: BotAppFolder.data)!
        return check(screen: screen, data: data, pages: files)
    }

    /// What a file has; Windows' editors may start it with a byte order mark.
    static func json(_ d: Data) -> WireValue? { WireValue.parse(unmarked(d)) }
    static func unmarked(_ d: Data) -> Data { d.starts(with: [0xEF, 0xBB, 0xBF]) ? Data(d.dropFirst(3)) : d }

    static func check(screen: Data, data: Data, pages: [String: Data] = [:]) -> Result<BotApp, BotAppErrors> {
        let screen = unmarked(screen), data = unmarked(data), pages = pages.mapValues(unmarked)
        var c = BotAppCheck(pages: pages)
        let app = c.app(screen, data)
        return app.map { c.errors.isEmpty ? .success($0) : .failure(BotAppErrors(list: c.errors)) } ?? .failure(BotAppErrors(list: c.errors))
    }

    /// What a bot is told of files it has not published. `token`: of the earlier screen the owner went back to; `now`: the blocks
    /// of its own screen, which it may keep.
    static func verdict(_ files: BotAppFiles, token: String?, now: [WireValue]?) -> (ok: Bool, text: String) {
        switch load(files) {
        case .failure(let e): return (false, e.list.joined(separator: "\n"))
        case .success(let app):
            if let token, app.basedOn != token, now != app.components { return (false, notBased(on: token)) }
            return (true, "ok: \(app.components.count) components, \(app.items.count) items")
        }
    }

    /// What a bot hears when its new screen would undo the owner's choice by accident.
    static func notBased(on token: String) -> String {
        "screen.json: the owner went back to an earlier screen, and this one does not start from it. Copy the files of app/chosen/, make your change in the copy and keep its \"basedOn\": \"\(token)\"."
    }

    /// `screen.json` for these blocks.
    static func file(_ components: [WireValue], basedOn: String? = nil) -> WireValue {
        var o: [String: WireValue] = ["version": .string("1.0"), "createSurface": .object(["surfaceId": .string("main"), "catalogId": .string(catalog), "components": .array(components)])]
        o["basedOn"] = basedOn.map(WireValue.string)
        return .object(o)
    }

    /// Today's data on an earlier screen, which may not fit it. Every item stays in sight: states the screen has no filter
    /// for join the filter that decides when they wait for the owner, else a filter of their own. A Message or an EditableList
    /// whose data has another shape now is left out.
    func on(_ old: [WireValue], pages: [String: String]) -> BotApp {
        var parts = Dictionary(old.compactMap { c in c.object.flatMap { o in o["id"]?.string.map { ($0, o) } } }) { a, _ in a }
        if let id = parts.first(where: { $0.value["component"]?.string == "List" })?.key, var filters = parts[id]?["filters"]?.array {
            let known = Set(filters.flatMap { $0["states"]?.strings ?? [] }), waits = undecided
            func add(_ states: Set<String>, to i: Int) {
                guard var f = filters[i].object else { return }
                f["states"] = .array((f["states"]?.array ?? []) + states.sorted().map(WireValue.string))
                filters[i] = .object(f)
            }
            var left = Set(items.compactMap { $0["state"]?.string }).subtracting(known)
            if let i = filters.firstIndex(where: { $0["decide"]?.bool == true }) { add(left.intersection(waits), to: i); left.subtract(waits) }
            if !left.isEmpty {
                filters.append(.object(["id": .string("other-states"), "label": .string(L("Others")), "states": .array([]), "decide": .bool(!left.isDisjoint(with: waits))]))
                add(left, to: filters.count - 1)
            }
            parts[id]!["filters"] = .array(filters)
        }
        if let children = parts["root"]?["children"]?.array {
            parts["root"]!["children"] = .array(children.filter { c in c.string.flatMap { parts[$0] }.map { BotAppCheck.draws($0, data) } ?? false })
        }
        let components = old.map { c in c["id"]?.string.flatMap { parts[$0] }.map(WireValue.object) ?? c }
        return BotApp(components: components, data: data, parts: parts, pages: pages)
    }

    // MARK: What the engine asks of it

    /// A literal, or what a `{"@path"}` points at: from the root with a leading `/`, else in `item`.
    func value(_ v: WireValue?, item: WireValue? = nil) -> WireValue? { Self.value(v, data: data, item: item) }
    static func value(_ v: WireValue?, data: WireValue, item: WireValue?) -> WireValue? {
        guard let path = v?["@path"]?.string else { return v }
        var at: WireValue? = path.hasPrefix("/") ? data : item ?? data
        for key in path.split(separator: "/") {
            let k = key.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
            at = at?.array.flatMap { a in Int(k).flatMap { a.indices.contains($0) ? a[$0] : nil } } ?? at?[k]
        }
        return at
    }
    static func text(_ v: WireValue?) -> String? {
        switch v { case .string(let s): s; case .int(let i): String(i); case .double(let d): String(d); case .bool(let b): String(b); default: nil }
    }
    func text(_ v: WireValue?, item: WireValue? = nil) -> String? { Self.text(value(v, item: item)) }

    var items: [WireValue] { data["items"]?.array ?? [] }
    func item(_ id: String) -> WireValue? { items.first { $0["id"]?.string == id } }
    /// The states whose items wait for the owner.
    var undecided: Set<String> {
        Set(filters.filter { $0["decide"]?.bool == true }.flatMap { $0["states"]?.strings ?? [] })
    }
    private var list: Part? { parts.values.first { $0["component"]?.string == "List" } }
    private var filters: [WireValue] { list?["filters"]?.array ?? [] }

    /// The button named `event` of the block `component`, when the screen shows that block for this item in its state.
    func button(_ component: String, _ event: String, item: WireValue) -> WireValue? {
        guard let state = item["state"]?.string, let f = filters.first(where: { $0["states"]?.strings?.contains(state) == true }),
              let card = (f["componentId"] ?? list?["children"]?["componentId"])?.string.flatMap({ parts[$0] }) else { return nil }
        let detail = card["detail"]?.string.flatMap { parts[$0] }
        // A Custom page asks about an item, and the app shows it with these buttons: an item that waits for the owner, or in one of the block's `states`.
        let asks = (parts["root"]?["children"]?.strings ?? []).compactMap { parts[$0] }.filter { $0["component"]?.string == "Custom" }.compactMap { $0["actions"]?.string }
            .filter { parts[$0]?["states"] != nil || undecided.contains(state) }
        let shown = (card["children"]?.strings ?? []) + (detail?["children"]?.strings ?? []) + [detail?["actions"]?.string].compactMap { $0 } + asks
        guard shown.contains(component), let p = parts[component], p["component"]?.string == "Actions",
              p["states"]?.strings?.contains(state) ?? true else { return nil }
        return p["buttons"]?.array?.first { $0["action"]?["event"]?["name"]?.string == event }
    }

    /// What a Message or an EditableList shows now (null shows nothing).
    func bound(_ component: String, _ kind: String) -> WireValue? {
        guard let p = parts[component], p["component"]?.string == kind else { return nil }
        return value(p["value"])
    }
}

/// The check: every problem says where it is, what is wrong and what is allowed.
struct BotAppCheck {
    static let icons = ["bell-simple", "bookmark-simple", "check", "check-circle", "circle-notch", "clock", "eye", "file-text", "folder", "hand-palm", "house",
                        "image", "info", "lightbulb", "list-checks", "paper-plane-right", "pencil-simple", "question", "sparkle", "warning-circle", "x"]
    static let tones = ["attention", "progress", "good", "bad", "quiet"]
    static let maxErrors = 30, maxText = 4000
    /// Each block's keys (`*`: required) and what it may hold.
    static let blocks: [String: [String]] = [
        "Column": ["children*"],
        "Text": ["text*", "variant", "tone", "icon", "label", "detail", "empty", "states"],
        "Message": ["value*", "title", "answers"],
        "List": ["children*", "filters*"],
        "Card": ["children*", "variant", "detail"],
        "Detail": ["title*", "subtitle", "facts", "children", "actions"],
        "Actions": ["buttons*", "states"],
        "EditableList": ["value*", "title*", "text", "description", "icon", "add"],
        "Custom": ["page*", "title*", "data", "actions"],
    ]
    static let holds = ["Column": ["Text", "Message", "List", "EditableList", "Custom"], "Card": ["Text", "Actions"], "Detail": ["Text", "Actions"]]

    var pages: [String: Data] = [:]
    private(set) var errors: [String] = []
    private var data = WireValue.null
    private var kinds: [String: String] = [:]
    private var states: Set<String> = [], filterIds: Set<String> = []
    /// Where a message leads is not looked at.
    private var anywhere = false

    init(pages: [String: Data] = [:]) { self.pages = pages }

    /// Whether a block of an earlier screen can still draw what `data` has for it.
    static func draws(_ part: BotApp.Part, _ data: WireValue) -> Bool {
        var c = BotAppCheck()
        c.data = data; c.anywhere = true
        switch part["component"]?.string {
        case "Message": c.message(part["value"], "")
        case "EditableList": c.entries(part["value"], "")
        default: break
        }
        return c.errors.isEmpty
    }

    private mutating func fail(_ at: String, _ what: String) {
        if errors.count < Self.maxErrors { errors.append("\(at): \(what)") }
    }
    private static func list(_ a: some Sequence<String>) -> String { a.sorted().map { "\"\($0)\"" }.joined(separator: ", ") }
    /// A name from the file, short and on one line.
    private static func shown(_ s: String) -> String { "\"\(BotApps.flat(s, 60))\"" }

    private mutating func json(_ d: Data, _ name: String) -> WireValue? {
        if let v = WireValue.parse(d) { return v }
        var why = "it could not be parsed"
        do { _ = try JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]) } catch {
            why = ((error as NSError).userInfo["NSDebugDescription"] as? String) ?? why
        }
        fail(name, "is not valid JSON (\(BotApps.flat(why, 200))).")
        return nil
    }

    mutating func app(_ screen: Data, _ raw: Data) -> BotApp? {
        guard let s = json(screen, BotAppFolder.screen), let d = json(raw, BotAppFolder.data) else { return nil }
        guard d.object != nil else { fail(BotAppFolder.data, "must be an object: {\"items\": […], …}."); return nil }
        data = d
        let at = BotAppFolder.screen
        guard let top = object(s, at, ["version*", "createSurface*", "change", "basedOn"]), let surface = object(top["createSurface"], "\(at) createSurface", ["surfaceId*", "catalogId*", "components*"]) else { return nil }
        if let c = top["change"], object(c, "\(at) change", ["title*", "why*"]) != nil {
            plain(c["title"], "\(at) change.title", max: 60)
            plain(c["why"], "\(at) change.why", max: 300)
        }
        plain(top["basedOn"], "\(at) basedOn", max: 80)
        if top["version"]?.string != "1.0" { fail("\(at) version", "must be \"1.0\".") }
        if surface["surfaceId"]?.string != "main" { fail("\(at) surfaceId", "must be \"main\".") }
        if surface["catalogId"]?.string != BotApp.catalog { fail("\(at) catalogId", "must be \"\(BotApp.catalog)\".") }
        guard let all = array(surface["components"], "\(at) components", 1...100) else { return nil }
        var parts: [String: BotApp.Part] = [:], order: [(String, BotApp.Part)] = []
        for (i, c) in all.enumerated() {
            guard let o = c.object, let id = o["id"]?.string, id.range(of: #"^[A-Za-z_][A-Za-z0-9_]{0,63}$"#, options: .regularExpression) != nil else {
                fail("\(at) components[\(i)]", "needs an \"id\" of letters, digits and _ (up to 64, not starting with a digit).")
                continue
            }
            if parts[id] != nil { fail("\(at) components[\(i)]", "repeats the id \"\(id)\"; each id is used once.") }
            guard let kind = o["component"]?.string, Self.blocks[kind] != nil else {
                fail("\(at) \"\(id)\"", "unknown component \(Self.shown(o["component"]?.string ?? "")). Allowed: \(Self.list(Self.blocks.keys)).")
                continue
            }
            parts[id] = o; kinds[id] = kind; order.append((id, o))
        }
        if kinds["root"] != "Column" { fail("\(at) \"root\"", "is missing: one component has \"id\": \"root\" and \"component\": \"Column\".") }
        let lists = order.filter { kinds[$0.0] == "List" }
        if lists.count > 1 { fail("\(at) \"\(lists[1].0)\"", "is a second List; a screen has one, with a filter for each group of states.") }
        for f in lists.first?.1["filters"]?.array ?? [] {
            states.formUnion(f["states"]?.strings ?? [])
            if let id = f["id"]?.string { filterIds.insert(id) }
        }
        if order.count(where: { kinds[$0.0] == "Custom" }) > 4 { fail("\(at) components", "has more than 4 Custom blocks.") }
        checkData()
        for (id, o) in order { block(id, o) }
        return BotApp(components: all, data: d, parts: parts, pages: pages.mapValues { String(decoding: $0, as: UTF8.self) },
                      title: top["change"]?["title"]?.string, why: top["change"]?["why"]?.string, basedOn: top["basedOn"]?.string)
    }

    // MARK: Shapes

    /// An object with only these keys (`*`: required).
    private mutating func object(_ v: WireValue?, _ at: String, _ keys: [String]) -> BotApp.Part? {
        guard let o = v?.object else { fail(at, "must be an object with \(Self.list(keys.map { $0.replacingOccurrences(of: "*", with: "") }))."); return nil }
        let names = Set(keys.map { $0.replacingOccurrences(of: "*", with: "") })
        for k in o.keys.sorted() where !names.contains(k) { fail(at, "unknown key \(Self.shown(k)). Allowed: \(Self.list(names)).") }
        for k in keys where k.hasSuffix("*") && o[String(k.dropLast())] == nil { fail(at, "needs \"\(k.dropLast())\".") }
        return o
    }
    private mutating func array(_ v: WireValue?, _ at: String, _ count: ClosedRange<Int>) -> [WireValue]? {
        guard let a = v?.array, count.contains(a.count) else { fail(at, "must be a list of \(count.lowerBound) to \(count.upperBound)."); return nil }
        return a
    }
    private mutating func word(_ v: WireValue?, _ at: String, _ allowed: [String]) {
        guard let v else { return }
        if !allowed.contains(v.string ?? "") { fail(at, "must be one of \(Self.list(allowed)).") }
    }
    private mutating func plain(_ v: WireValue?, _ at: String, max: Int, empty: Bool = false) {
        guard let v else { return }
        guard let s = v.string, s.count <= max, empty || !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return fail(at, "must be text of \(empty ? 0 : 1) to \(max) characters.") }
    }
    /// An identifier of the bot's data.
    private mutating func id(_ v: WireValue?, _ at: String, _ seen: inout Set<String>) {
        guard let s = v?.string, (1...80).contains(s.count), !s.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else { return fail(at, "needs an \"id\", text of 1 to 80 characters.") }
        if !seen.insert(s).inserted { fail(at, "repeats the id \(Self.shown(s)); each id is used once.") }
    }
    private mutating func stateList(_ v: WireValue?, _ at: String) {
        guard let v else { return }
        guard let s = v.strings, !s.isEmpty, s.allSatisfy({ states.contains($0) }) else { return fail(at, "must be a list of states that some filter has: \(Self.list(states)).") }
    }

    /// A literal or a `{"@path"}`, and what it gives for every item it is drawn for.
    private mutating func text(_ v: WireValue?, _ at: String, items: Bool, _ ok: (String) -> String? = { _ in nil }) {
        guard let v else { return }
        if let o = v.object {
            guard o.count == 1, let path = o["@path"]?.string, !path.isEmpty else { return fail(at, "must be text or {\"@path\": \"name\"}.") }
            let scopes: [(String, WireValue?)] = items && !path.hasPrefix("/") ? (data["items"]?.array ?? []).enumerated().map { ("items[\($0)]", $1) } : [("", nil)]
            for (name, item) in scopes {
                guard let got = BotApp.value(v, data: data, item: item), got != .null else { continue }
                guard let s = BotApp.text(got) else { fail("\(BotAppFolder.data) \(name)", "\(Self.shown(path)) must be text or a number (used by \(at))."); return }
                if let why = ok(s) { fail("\(BotAppFolder.data) \(name)", "\(Self.shown(path)) \(why) (used by \(at))."); return }
            }
        } else if let s = BotApp.text(v) { if s.count > Self.maxText { fail(at, "is longer than \(Self.maxText) characters.") } else if let why = ok(s) { fail(at, why + ".") } }
        else { fail(at, "must be text or {\"@path\": \"name\"}.") }
    }

    static func link(_ s: String) -> URL? {
        guard s.count <= 2048, let u = URL(string: s), u.scheme?.lowercased() == "https", u.host?.isEmpty == false, u.user == nil else { return nil }
        return u
    }

    // MARK: Blocks

    private mutating func block(_ id: String, _ o: BotApp.Part) {
        let kind = kinds[id]!, at = "\(BotAppFolder.screen) \"\(id)\"", item = ["Text", "Actions", "Detail"].contains(kind)
        guard object(.object(o), at, ["id*", "component*"] + Self.blocks[kind]!) != nil else { return }
        word(o["icon"], "\(at).icon", Self.icons)
        word(o["tone"], "\(at).tone", Self.tones)
        stateList(o["states"], "\(at).states")
        for k in ["text", "label", "detail", "empty", "title", "subtitle", "description"] where !(kind == "Card" && k == "detail") { text(o[k], "\(at).\(k)", items: item) }
        if let children = o["children"], kind != "List", let a = array(children, "\(at).children", (kind == "Detail" ? 0 : 1)...50) {
            for c in a { child(c, "\(at).children", Self.holds[kind]!) }
        }
        switch kind {
        case "Text": word(o["variant"], "\(at).variant", ["title", "body", "strong", "caption"])
        case "Card":
            word(o["variant"], "\(at).variant", ["card", "row"])
            if let d = o["detail"] { child(d, "\(at).detail", ["Detail"]) }
        case "Detail":
            if let a = o["actions"] { child(a, "\(at).actions", ["Actions"]) }
            if let facts = o["facts"], let a = array(facts, "\(at).facts", 0...20) {
                for (i, f) in a.enumerated() where object(f, "\(at).facts[\(i)]", ["label*", "value*"]) != nil {
                    text(f["label"], "\(at).facts[\(i)].label", items: true)
                    text(f["value"], "\(at).facts[\(i)].value", items: true)
                }
            }
        case "Actions": buttons(o["buttons"], "\(at).buttons", 1...4, answers: false)
        case "Message":
            if let a = o["answers"] { buttons(a, "\(at).answers", 1...3, answers: true) }
            message(o["value"], at)
        case "List": filters(o, at)
        case "EditableList":
            if let add = o["add"] { plain(add, "\(at).add", max: 60) }
            entries(o["value"], at)
        case "Custom":
            if let a = o["actions"] { child(a, "\(at).actions", ["Actions"]) }
            if let d = o["data"] {
                if let d = d.object, d.count <= 10 {
                    for (k, v) in d where v["@path"]?.string?.hasPrefix("/") != true || v.object?.count != 1 { fail("\(at).data.\(BotApps.flat(k, 40))", "must be {\"@path\": \"/name\"}, a place in data.json.") }
                } else { fail("\(at).data", "must be an object of up to 10 names, each {\"@path\": \"/name\"}.") }
            }
            guard let name = o["page"]?.string, BotAppPage.named(name) else { return fail("\(at).page", "must be the name of an .html file in this folder, of letters, digits, _ and -.") }
            guard let d = pages[name] else { return } // its reading said why
            guard let html = String(data: d, encoding: .utf8), !html.isEmpty else { return fail(name, "must be text in UTF-8.") }
            for p in BotAppPage.problems(html) { fail(name, p) }
        default: break
        }
    }

    private mutating func child(_ v: WireValue, _ at: String, _ allowed: [String]) {
        guard let id = v.string, let kind = kinds[id] else { return fail(at, "names \(Self.shown(v.string ?? "")), which is no component's id.") }
        if !allowed.contains(kind) { fail(at, "holds \"\(id)\", a \(kind). Allowed there: \(allowed.joined(separator: ", ")).") }
    }

    private mutating func buttons(_ v: WireValue?, _ at: String, _ count: ClosedRange<Int>, answers: Bool) {
        guard let a = array(v, at, count) else { return }
        var names: Set<String> = []
        for (i, b) in a.enumerated() {
            let at = "\(at)[\(i)]"
            guard let o = object(b, at, ["label*", "action*", "variant", "icon", "tone", "done"] + (answers ? [] : ["to", "reasons"])) else { continue }
            plain(o["label"], "\(at).label", max: 24)
            plain(o["done"], "\(at).done", max: 200)
            word(o["variant"], "\(at).variant", ["primary", "small", "quiet"])
            word(o["icon"], "\(at).icon", Self.icons)
            word(o["tone"], "\(at).tone", Self.tones)
            if let to = o["to"], !states.contains(to.string ?? "") { fail("\(at).to", "must be a state that some filter has: \(Self.list(states)).") }
            if let r = o["reasons"], let list = array(r, "\(at).reasons", 1...12) { for x in list { plain(x, "\(at).reasons", max: 40) } }
            guard let action = o["action"] else { continue }
            if let e = action["event"] {
                guard object(action, "\(at).action", ["event*"]) != nil, let e = object(e, "\(at).action.event", ["name*", "context"]) else { continue }
                if e["name"]?.string?.range(of: #"^[A-Za-z_][A-Za-z0-9_]{0,63}$"#, options: .regularExpression) == nil { fail("\(at).action.event.name", "must be letters, digits and _ (up to 64).") }
                else if !names.insert(e["name"]!.string!).inserted { fail("\(at).action.event.name", "repeats a name of the same block.") }
                if let c = e["context"] {
                    guard let c = c.object, c.count <= 10 else { fail("\(at).action.event.context", "must be an object of up to 10 values."); continue }
                    for (k, x) in c { text(x, "\(at).action.event.context.\(BotApps.flat(k, 40))", items: !answers) }
                }
            } else if let f = action["functionCall"], !answers {
                guard object(action, "\(at).action", ["functionCall*"]) != nil, let f = object(f, "\(at).action.functionCall", ["@call*", "args"]) else { continue }
                word(f["@call"], "\(at).action.functionCall.@call", ["openUrl", "openChat"])
                if f["@call"]?.string == "openUrl", let args = object(f["args"], "\(at).action.functionCall.args", ["url*"]) {
                    text(args["url"], "\(at).action.functionCall.args.url", items: true) { $0.isEmpty || Self.link($0) != nil ? nil : "must be an https link" }
                }
            } else { fail("\(at).action", answers ? "must be {\"event\": {\"name\": …}}." : "must be {\"event\": {\"name\": …}} or {\"functionCall\": {\"@call\": \"openUrl\" or \"openChat\"}}.") }
        }
    }

    private mutating func filters(_ o: BotApp.Part, _ at: String) {
        if let c = object(o["children"], "\(at).children", ["path*", "componentId*"]) {
            if c["path"]?.string != "/items" { fail("\(at).children.path", "must be \"/items\".") }
            if let id = c["componentId"] { child(id, "\(at).children.componentId", ["Card"]) }
        }
        guard let a = array(o["filters"], "\(at).filters", 1...8) else { return }
        var ids: Set<String> = [], used: Set<String> = []
        for (i, f) in a.enumerated() {
            let at = "\(at).filters[\(i)]"
            guard let f = object(f, at, ["id*", "label*", "states*", "decide", "mark", "componentId", "empty"]) else { continue }
            id(f["id"], at, &ids)
            plain(f["label"], "\(at).label", max: 30)
            plain(f["empty"], "\(at).empty", max: 200)
            if let s = f["states"]?.strings, (1...10).contains(s.count), s.allSatisfy({ (1...40).contains($0.count) }) {
                for x in s where !used.insert(x).inserted { fail("\(at).states", "\(Self.shown(x)) is in two filters; a state has one.") }
            } else { fail("\(at).states", "must be a list of 1 to 10 names of up to 40 characters.") }
            stateList(f["mark"], "\(at).mark")
            if let d = f["decide"] {
                if d.bool == nil { fail("\(at).decide", "must be true or false.") }
                if d.bool == true, data["noun"] == nil { fail("\(BotAppFolder.data) noun", "is needed by a filter with \"decide\": {\"one\": \"flat\", \"other\": \"flats\"}.") }
            }
            if let c = f["componentId"] { child(c, "\(at).componentId", ["Card"]) }
        }
    }

    // MARK: Data

    private mutating func checkData() {
        let at = BotAppFolder.data
        if tooLong(data, 0) { fail(at, "has text longer than \(Self.maxText) characters, or is nested more than 12 deep.") }
        if let v = data["items"], let a = array(v, "\(at) items", 0...200) {
            var ids: Set<String> = []
            for (i, x) in a.enumerated() {
                let at = "\(at) items[\(i)]"
                guard x.object != nil else { fail(at, "must be an object."); continue }
                id(x["id"], at, &ids)
                if x["title"] == nil { fail(at, "needs a \"title\".") }
                plain(x["title"], "\(at).title", max: 200)
                if !states.contains(x["state"]?.string ?? "") { fail("\(at).state", "is \(Self.shown(x["state"]?.string ?? "")), which no filter of screen.json shows. Allowed: \(Self.list(states)).") }
            }
        }
        if let n = data["noun"], object(n, "\(at) noun", ["one*", "other*"]) != nil {
            plain(n["one"], "\(at) noun.one", max: 40); plain(n["other"], "\(at) noun.other", max: 40)
        }
        plain(data["status"], "\(at) status", max: 120, empty: true)
        if let n = data["notification"], n != .null, object(n, "\(at) notification", ["id*", "title*", "body*", "open"]) != nil {
            var none: Set<String> = []
            id(n["id"], "\(at) notification", &none)
            plain(n["title"], "\(at) notification.title", max: 80)
            plain(n["body"], "\(at) notification.body", max: 200)
            opens(n["open"], "\(at) notification.open")
        }
    }

    private func tooLong(_ v: WireValue, _ depth: Int) -> Bool {
        switch v {
        case .string(let s): s.count > Self.maxText
        case .array(let a): depth > 12 || a.contains { tooLong($0, depth + 1) }
        case .object(let o): depth > 12 || o.contains { $0.key.count > 100 || tooLong($0.value, depth + 1) }
        default: false
        }
    }

    /// What a tap opens: one item, a filter of the list, or the chat.
    private mutating func opens(_ v: WireValue?, _ at: String) {
        guard let v, v != .null, !anywhere else { return }
        guard let o = v.object, o.count == 1, let (k, x) = o.first else { return fail(at, "must be {\"item\": id}, {\"filter\": id} or {\"chat\": true}.") }
        switch k {
        case "item": if !(data["items"]?.array ?? []).contains(where: { $0["id"]?.string != nil && $0["id"] == x }) { fail(at, "names an item that is not in items.") }
        case "filter": if !filterIds.contains(x.string ?? "") { fail(at, "names no filter. Allowed: \(Self.list(filterIds)).") }
        case "chat": if x != .bool(true) { fail(at, "\"chat\" must be true.") }
        default: fail(at, "must be {\"item\": id}, {\"filter\": id} or {\"chat\": true}.")
        }
    }

    /// Where a Message or an EditableList reads: `{"@path": "/name"}`.
    private mutating func bound(_ v: WireValue?, _ at: String) -> (WireValue, String)? {
        guard let v else { return nil }
        guard let path = v["@path"]?.string, path.hasPrefix("/"), v.object?.count == 1 else { fail("\(at).value", "must be {\"@path\": \"/name\"}, a place in data.json."); return nil }
        guard let got = BotApp.value(v, data: data, item: nil), got != .null else { return nil }
        return (got, "\(BotAppFolder.data) \(BotApps.flat(path, 60))")
    }

    private mutating func message(_ v: WireValue?, _ at: String) {
        guard let (m, at) = bound(v, at), object(m, at, ["id*", "text*", "title", "icon", "tone", "open"]) != nil else { return }
        var none: Set<String> = []
        id(m["id"], at, &none)
        plain(m["text"], "\(at).text", max: 1000)
        plain(m["title"], "\(at).title", max: 120)
        word(m["icon"], "\(at).icon", Self.icons)
        word(m["tone"], "\(at).tone", Self.tones)
        opens(m["open"], "\(at).open")
    }

    private mutating func entries(_ v: WireValue?, _ at: String) {
        guard let (l, at) = bound(v, at), let a = array(l, at, 0...100) else { return }
        var ids: Set<String> = []
        for (i, e) in a.enumerated() where object(e, "\(at)[\(i)]", ["id*", "text*", "note"]) != nil {
            id(e["id"], "\(at)[\(i)]", &ids)
            plain(e["text"], "\(at)[\(i)].text", max: 500)
            plain(e["note"], "\(at)[\(i)].note", max: 120)
        }
    }
}
