import Foundation

// The global quick switcher's rules: which agents it lists, in what order, and how a query ranks them. Pure.

/// What a switcher row opens: an agent, a project's primary workspace on one host, or a workspace with no chat.
public enum SwitcherKind: String, Sendable, Equatable { case agent, project, workspace }

/// Where a row sits when there is no query: needs you, then Recent, then everything else (people-first).
public enum SwitcherSection: Sendable, Equatable { case needsYou, recent, rest }

/// One row of the switcher. For an agent, its workspace (with every agent of the workspace, so "latest" and the
/// child rules see what the board sees); for a project, its primary (`isMain`) workspace on that host; for a
/// workspace, itself.
public struct SwitcherEntry: Identifiable, Equatable, Sendable {
    public var kind: SwitcherKind
    /// The agent of an `.agent` row; nil for projects and workspaces.
    public var agent: BoardAgent?
    public var ws: BoardWorkspace
    /// The project's display name ("Payments API"), or the repo folder when it has none.
    public var project: String
    /// 0 when there is no query; higher ranks first.
    public var score: Int
    public var section: SwitcherSection = .rest
    /// The key the Recent list remembers: `agent:<agent id>`, `project:<host>|<project key>` or `ws:<workspace id>`.
    public var id: String {
        switch kind {
        case .agent: return recentKey(agent: agent?.id ?? "")
        case .project: return recentKey(project: ws.project, host: ws.host)
        case .workspace: return recentKey(workspace: ws.id)
        }
    }
}

public func recentKey(agent id: String) -> String { "agent:\(id)" }
public func recentKey(project key: String, host: String) -> String { "project:\(host)|\(key)" }
public func recentKey(workspace id: String) -> String { "ws:\(id)" }

/// How many opened items the Recent list keeps.
public let RECENT_OPENED_CAP = 20

/// The Recent list after opening `key`: moved (or added) to the front, without duplicates, at most `cap` long.
public func rememberOpened(_ list: [String], _ key: String, cap: Int = RECENT_OPENED_CAP) -> [String] {
    Array(([key] + list.filter { $0 != key }).prefix(cap))
}

/// The people-first rank before typing: needs you (0), then running (1), then everything else (2).
public func switcherTier(_ f: Family, _ a: BoardAgent, _ w: BoardWorkspace) -> Int {
    if agentNeedsMe(f, a, w) { return 0 }
    if agentRunning(f, a, w) { return 1 }
    return 2
}

/// Every agent the switcher can reach: all hosts, or only `host` when the board's host picker has one; the floating
/// workspace only when `floating` (Settings, Floating workspace chats). The board's pills are ignored on purpose.
/// Besides agents: one row per project and host (opens its primary workspace) and one per workspace with no chat.
///
/// Without a query: agents that need you, then the `recent` keys still on the board (newest first, projects and
/// workspaces included), then the other agents people-first (running, then by last activity). Projects and
/// workspaces that are not recent wait for a query. With a query: by `switcherScore`, a recent item first on a tie,
/// then the same people-first order; rows that do not match are left out.
public func switcherEntries(_ snap: BoardSnapshot, _ f: Family, host: String, floating: Bool, query: String,
                            recent: [String] = []) -> [SwitcherEntry] {
    let tokens = searchTokens(query)
    let recentRank = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
    var out: [(entry: SwitcherEntry, tier: Int, at: Int64)] = []
    var projectsSeen = Set<String>()
    func add(_ e: SwitcherEntry, fields: [SwitcherField], tier: Int, at: Int64, prefixBonus: Int = 1) {
        var e = e
        if !tokens.isEmpty {
            guard let s = switcherScore(tokens, fields: fields, prefixBonus: prefixBonus) else { return }
            e.score = s
        } else if e.kind != .agent && recentRank[e.id] == nil {
            return
        }
        out.append((e, tier, at))
    }
    for w in snap.workspaces {
        if !host.isEmpty && w.host != host { continue }
        if w.floating && !floating { continue }
        let project = w.floating ? L("Floating workspace") : (nonEmptyName(snap.projects[w.project]) ?? w.repo)
        for a in w.agents {
            add(SwitcherEntry(kind: .agent, agent: a, ws: w, project: project, score: 0),
                fields: switcherFields(a, w, project: project), tier: switcherTier(f, a, w), at: a.updatedAt)
        }
        if w.floating || w.isBot { continue }
        if w.isMain, projectsSeen.insert(recentKey(project: w.project, host: w.host)).inserted {
            // A project name typed in full or from its start beats its own chats (their project field matches too).
            add(SwitcherEntry(kind: .project, ws: w, project: project, score: 0),
                fields: [SwitcherField(project, weight: 6), SwitcherField(w.repo, weight: 4)], tier: 2, at: w.lastAt, prefixBonus: 2)
        }
        // A project's main workspace is already its project row.
        if !w.isMain, !w.agents.contains(where: { $0.kind == .chat }) {
            add(SwitcherEntry(kind: .workspace, ws: w, project: project, score: 0),
                fields: [SwitcherField(w.name, weight: 6), SwitcherField(project, weight: 4), SwitcherField(w.repo, weight: 3),
                         SwitcherField(shortBranch(w.branch), weight: 3)], tier: 2, at: w.lastAt)
        }
    }
    if tokens.isEmpty {
        for i in out.indices {
            out[i].entry.section = out[i].entry.kind == .agent && out[i].tier == 0 ? .needsYou : recentRank[out[i].entry.id] != nil ? .recent : .rest
        }
    }
    func order(_ s: SwitcherSection) -> Int { s == .needsYou ? 0 : s == .recent ? 1 : 2 }
    out.sort { x, y in
        if x.entry.score != y.entry.score { return x.entry.score > y.entry.score }
        if x.entry.section != y.entry.section { return order(x.entry.section) < order(y.entry.section) }
        let rx = recentRank[x.entry.id] ?? Int.max, ry = recentRank[y.entry.id] ?? Int.max
        if (x.entry.section == .recent || !tokens.isEmpty) && rx != ry { return rx < ry }
        if x.tier != y.tier { return x.tier < y.tier }
        if x.at != y.at { return x.at > y.at }
        return x.entry.id < y.entry.id
    }
    return out.map(\.entry)
}

/// `refs/heads/main` -> `main`.
public func shortBranch(_ b: String) -> String { b.hasPrefix("refs/heads/") ? String(b.dropFirst(11)) : b }

/// The first agent that needs you, in the switcher's order (what the menu-bar click selects).
public func firstNeedsYou(_ entries: [SwitcherEntry]) -> SwitcherEntry? { entries.first { $0.section == .needsYou } }

// MARK: Notifications

/// The agents that need you, by id (the agent's `SwitcherEntry.id`), host by host as the board reads them. A host
/// that is away keeps its last answer here, so its agents do not count as new when it comes back.
public func needsYouKeys(_ snap: BoardSnapshot, _ f: Family) -> [String] {
    snap.workspaces.flatMap { w in w.agents.filter { agentNeedsMe(f, $0, w) }.map { recentKey(agent: $0.id) } }
}

/// What started needing you since `before` (nil: the first read, which only sets the baseline), in `now`'s order.
public func newlyNeedingYou(before: Set<String>?, now: [String]) -> [String] {
    guard let before else { return [] }
    return now.filter { !before.contains($0) }
}

// MARK: Menu bar

public enum MenuBarAction: Equatable, Sendable { case menu, switcher, board }

/// A right click (or ⌃click) shows the menu; a left click opens the quick switcher on the first agent that needs
/// you when anything does, and the board otherwise (as before 0.10.1).
public func menuBarAction(rightClick: Bool, control: Bool, needsYou: Int) -> MenuBarAction {
    if rightClick || control { return .menu }
    return needsYou > 0 ? .switcher : .board
}

private func nonEmptyName(_ s: String?) -> String? { (s?.isEmpty ?? true) ? nil : s }

/// What a query is matched against, with weights: the title counts most; the project, workspace and bot name next;
/// the last message least, and only as a plain substring (a long reply would match almost any scattered letters).
public struct SwitcherField: Equatable, Sendable {
    public var text: String
    public var weight: Int
    public var fuzzy: Bool
    public init(_ text: String, weight: Int, fuzzy: Bool = true) { self.text = text; self.weight = weight; self.fuzzy = fuzzy }
}

public func switcherFields(_ a: BoardAgent, _ w: BoardWorkspace, project: String) -> [SwitcherField] {
    var out = [SwitcherField(a.title ?? a.prompt ?? "", weight: 6)]
    out.append(SwitcherField(project, weight: 4))
    if project != w.repo { out.append(SwitcherField(w.repo, weight: 3)) }
    out.append(SwitcherField(w.name, weight: 4))
    if let bot = w.bot { out.append(SwitcherField(bot, weight: 4)) }
    out.append(SwitcherField(a.last ?? "", weight: 1, fuzzy: false))
    if a.title != nil, let p = a.prompt { out.append(SwitcherField(p, weight: 1, fuzzy: false)) }
    return out
}

/// Lower case, accents folded, split on spaces: every token has to match some field.
public func searchTokens(_ query: String) -> [String] {
    fold(query).split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
}

func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased() }

/// The sum, over tokens, of each token's best weighted match; nil when a token matches nothing. A query that is
/// the start of the title, or the title itself, gets a bonus on top (`prefixBonus` times; a project's name doubles it).
public func switcherScore(_ tokens: [String], fields: [SwitcherField], prefixBonus: Int = 1) -> Int? {
    let folded = fields.map { (text: fold($0.text), field: $0) }
    var total = 0
    for t in tokens {
        var best: Int?
        for f in folded where !f.text.isEmpty {
            guard let s = fuzzyScore(t, f.text, fuzzy: f.field.fuzzy) else { continue }
            best = max(best ?? 0, s * f.field.weight)
        }
        guard let b = best else { return nil }
        total += b
    }
    if let title = folded.first?.text, !title.isEmpty {
        let whole = tokens.joined(separator: " ")
        if title == whole { total += 400 * prefixBonus } else if title.hasPrefix(whole) { total += 200 * prefixBonus }
    }
    return total
}

/// How well `needle` matches `hay` (both already folded): nil for no match.
/// A substring scores 100 and up (more at a word start and at the very start, less the later it begins); a scattered
/// subsequence (`fuzzy`) scores below that, more for consecutive letters and letters at word starts, less for letters
/// skipped inside words, and is refused when it skips more than three such letters per letter of the needle.
public func fuzzyScore(_ needle: String, _ hay: String, fuzzy: Bool = true) -> Int? {
    if needle.isEmpty { return 0 }
    let h = Array(hay), n = Array(needle)
    if let r = hay.range(of: needle) {
        let pos = hay.distance(from: hay.startIndex, to: r.lowerBound)
        var s = 100
        if pos == 0 { s += 40 } else if isWordStart(h, pos) { s += 25 }
        if n.count == h.count { s += 30 }
        s -= min(pos, 20)
        return s
    }
    guard fuzzy, n.count >= 2 else { return nil }
    // Two alignments, the better one wins: plain left-to-right, and one that jumps to word starts ("rps" = Rewrite
    // Product Search). A jump to a word start costs nothing; letters skipped to reach a mid-word letter do.
    let scores = [subsequence(n, h, preferWordStarts: false), subsequence(n, h, preferWordStarts: true)].compactMap { $0 }
    return scores.max()
}

private func subsequence(_ n: [Character], _ h: [Character], preferWordStarts: Bool) -> Int? {
    var score = 0, pos = 0, prev = -2, skipped = 0
    for c in n {
        var pick: Int?
        if prev >= 0, prev + 1 < h.count, h[prev + 1] == c { pick = prev + 1 }
        if pick == nil, preferWordStarts {
            var i = pos
            while i < h.count { if h[i] == c && isWordStart(h, i) { pick = i; break }; i += 1 }
        }
        if pick == nil {
            var i = pos
            while i < h.count { if h[i] == c { pick = i; break }; i += 1 }
        }
        guard let i = pick else { return nil }
        let start = isWordStart(h, i)
        if prev >= 0 && i > prev + 1 && !start { skipped += i - prev - 1 }
        score += 1
        if i == prev + 1 { score += 5 }
        if start { score += 8 }
        prev = i
        pos = i + 1
    }
    if skipped > n.count * 3 { return nil }
    return min(90, max(1, score - skipped))
}

private func isWordStart(_ h: [Character], _ i: Int) -> Bool {
    if i == 0 { return true }
    let p = h[i - 1]
    return !(p.isLetter || p.isNumber)
}

// MARK: Keyboard navigation on the board

/// A place the board's keyboard selection can rest: a card, or a Projects group header (←/→ collapse and expand it).
public enum NavStop: Hashable, Sendable {
    case group(String)
    case card(agent: String, ws: String)
    public var id: String {
        switch self { case .group(let k): "group:\(k)"; case .card(let a, _): "card:\(a)" }
    }
    public var isGroup: Bool { if case .group = self { return true } else { return false } }
}

/// The stops of the current view, top to bottom, exactly as drawn: the pinned Bots group (header, then its chats
/// unless collapsed), then the List's cards, the Tree's cards, or each Projects header followed by its cards when
/// open. Bot blocks keep their "Show N more" limit (`botChats`).
public func navStops(_ content: BoardContent, view: ViewName, f: Family, closed: Set<String>, expandedBots: Set<String>,
                     searching: Bool) -> [NavStop] {
    var out: [NavStop] = []
    func group(_ g: ProjectGroup) {
        out.append(.group(g.key))
        if closed.contains(g.key) { return }
        for n in g.nodes {
            let shown = g.key == BOTS_PROJECT
                ? botChats(f, n.ws, expanded: expandedBots.contains(botKey(n.ws.ws)), searching: searching).shown
                : n.ws.agents
            out += shown.map { .card(agent: $0.id, ws: n.ws.ws.id) }
        }
    }
    if let p = content.pinned { group(p) }
    switch view {
    case .list: out += content.list.map { .card(agent: $0.agent.id, ws: $0.ws.ws.id) }
    case .tree: for n in content.tree { out += n.ws.agents.map { .card(agent: $0.id, ws: n.ws.ws.id) } }
    case .projects: content.projects.forEach(group)
    case .runs: break
    }
    return out
}

/// The stop `delta` steps from `current` (↓ is +1). Without a current stop (or one that is gone), ↓ starts at the
/// top and ↑ at the bottom. Stays at the ends instead of wrapping.
public func moveSelection(_ stops: [NavStop], from current: NavStop?, by delta: Int) -> NavStop? {
    if stops.isEmpty { return nil }
    guard let c = current, let i = stops.firstIndex(of: c) else { return delta >= 0 ? stops.first : stops.last }
    return stops[min(stops.count - 1, max(0, i + delta))]
}

/// The Projects group a stop belongs to: itself for a header, the nearest header above for a card.
public func groupOf(_ stop: NavStop, in stops: [NavStop]) -> String? {
    if case .group(let k) = stop { return k }
    guard let i = stops.firstIndex(of: stop) else { return nil }
    for s in stops[..<i].reversed() { if case .group(let k) = s { return k } }
    return nil
}

// MARK: Global shortcut

/// A key and its modifiers, in Carbon's terms (what `RegisterEventHotKey` takes): a virtual key code and
/// `cmdKey | shiftKey | optionKey | controlKey`.
public struct KeyShortcut: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public init(keyCode: UInt32, modifiers: UInt32) { self.keyCode = keyCode; self.modifiers = modifiers }

    public static let command: UInt32 = 0x0100, shift: UInt32 = 0x0200, option: UInt32 = 0x0800, control: UInt32 = 0x1000
    public static let spaceKey: UInt32 = 49
    /// ⌥Space. On this kind of setup ⌃⌥Space and ⌃Space are macOS's input-source shortcuts and ⌘Space is Spotlight.
    public static let defaultSwitcher = KeyShortcut(keyCode: spaceKey, modifiers: option)

    /// A global shortcut needs ⌘, ⌥ or ⌃ (Shift alone would eat a capital letter), except on function keys.
    public var isValid: Bool { modifiers & (Self.command | Self.option | Self.control) != 0 || Self.functionKeys[keyCode] != nil }

    /// "⌃⌥⇧⌘Space", in macOS's modifier order.
    public var display: String {
        var s = ""
        if modifiers & Self.control != 0 { s += "⌃" }
        if modifiers & Self.option != 0 { s += "⌥" }
        if modifiers & Self.shift != 0 { s += "⇧" }
        if modifiers & Self.command != 0 { s += "⌘" }
        return s + Self.keyName(keyCode)
    }

    public static func keyName(_ code: UInt32) -> String {
        if let n = named[code] { return n }
        if let n = functionKeys[code] { return n }
        if let c = ansi[code] { return c }
        return "#\(code)"
    }

    static let named: [UInt32: String] = [
        49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 76: "⌤",
    ]
    static let functionKeys: [UInt32: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
    /// The ANSI (U.S.) key positions, for the label; the app may show the current layout's letter instead.
    static let ansi: [UInt32: String] = [
        0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H", 34: "I", 38: "J", 40: "K", 37: "L", 46: "M",
        45: "N", 31: "O", 35: "P", 12: "Q", 15: "R", 1: "S", 17: "T", 32: "U", 9: "V", 13: "W", 7: "X", 16: "Y", 6: "Z",
        29: "0", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9",
        27: "-", 24: "=", 33: "[", 30: "]", 42: "\\", 41: ";", 39: "'", 43: ",", 47: ".", 44: "/", 50: "`",
    ]
}
