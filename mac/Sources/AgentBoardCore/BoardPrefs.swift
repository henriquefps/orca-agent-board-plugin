import Foundation

// The board's settings and remembered state as a platform-neutral model: the keys, the defaults, the codecs (filters
// and profiles as JSON) and the rules between values. Where they are kept is a protocol: UserDefaults on the Mac, a
// JSON file under $XDG_CONFIG_HOME on Linux (the phone's engine reads the same). Settings only one app has (always on top, AeroSpace, the Carbon
// shortcut) stay in that app.

/// One stored value.
public enum PrefValue: Equatable, Sendable {
    case bool(Bool), int(Int), double(Double), string(String), strings([String]), map([String: String]), data(Data)
}

/// Where the settings live. Each getter answers nil when the key is missing (or holds another type).
public protocol PrefsStorage: AnyObject {
    func bool(_ key: String) -> Bool?
    func int(_ key: String) -> Int?
    func double(_ key: String) -> Double?
    func string(_ key: String) -> String?
    func strings(_ key: String) -> [String]?
    func map(_ key: String) -> [String: String]?
    func data(_ key: String) -> Data?
    /// Stores the value; nil removes the key.
    func set(_ key: String, _ value: PrefValue?)
}

/// Settings in memory: tests, and the base of a file-backed store.
public final class MemoryPrefsStorage: PrefsStorage, @unchecked Sendable {
    public private(set) var values: [String: PrefValue]
    public init(_ values: [String: PrefValue] = [:]) { self.values = values }
    public func bool(_ key: String) -> Bool? { if case .bool(let v) = values[key] { v } else { nil } }
    public func int(_ key: String) -> Int? { if case .int(let v) = values[key] { v } else { nil } }
    public func double(_ key: String) -> Double? {
        switch values[key] { case .double(let v): v; case .int(let v): Double(v); default: nil }
    }
    public func string(_ key: String) -> String? { if case .string(let v) = values[key] { v } else { nil } }
    public func strings(_ key: String) -> [String]? { if case .strings(let v) = values[key] { v } else { nil } }
    public func map(_ key: String) -> [String: String]? { if case .map(let v) = values[key] { v } else { nil } }
    public func data(_ key: String) -> Data? { if case .data(let v) = values[key] { v } else { nil } }
    public func set(_ key: String, _ value: PrefValue?) { values[key] = value }
}

#if canImport(Darwin)
/// `PrefsStorage` in UserDefaults.
open class UserDefaultsPrefs: PrefsStorage {
    private let d: UserDefaults
    public init(_ d: UserDefaults) { self.d = d }
    public func bool(_ key: String) -> Bool? { d.object(forKey: key) as? Bool }
    public func int(_ key: String) -> Int? { d.object(forKey: key) as? Int }
    public func double(_ key: String) -> Double? { d.object(forKey: key) as? Double }
    public func string(_ key: String) -> String? { d.string(forKey: key) }
    public func strings(_ key: String) -> [String]? { d.stringArray(forKey: key) }
    public func map(_ key: String) -> [String: String]? { d.dictionary(forKey: key) as? [String: String] }
    public func data(_ key: String) -> Data? { d.data(forKey: key) }
    open func set(_ key: String, _ value: PrefValue?) {
        switch value {
        case nil: d.removeObject(forKey: key)
        case .bool(let v): d.set(v, forKey: key)
        case .int(let v): d.set(v, forKey: key)
        case .double(let v): d.set(v, forKey: key)
        case .string(let v): d.set(v, forKey: key)
        case .strings(let v): d.set(v, forKey: key)
        case .map(let v): d.set(v, forKey: key)
        case .data(let v): d.set(v, forKey: key)
        }
    }
}
#endif

/// Settings: follow the system, or force light or dark.
public enum AppearanceChoice: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    public var id: String { rawValue }
    public var title: String { switch self { case .system: L("System"); case .light: L("Light"); case .dark: L("Dark") } }
}

/// The stored keys. Their names are the Mac app's UserDefaults keys since 0.1, so nothing is lost on update.
public enum PrefKey {
    public static let defaultView = "defaultView"
    public static let floatingChats = "floatingChats"
    public static let minWidth = "minWidth"
    public static let maxWidth = "maxWidth"
    public static let appearance = "appearance"
    public static let cliPath = "cliPath"
    public static let bringOrcaToFront = "bringOrcaToFront"
    public static let showBotsBoard = "showBotsBoard"
    public static let switcherEnabled = "switcherEnabled"
    public static let pairLogins = "pairLogins"
    public static let host = "host"
    public static let filters = "filters"
    public static let hidden = "hiddenElements"
    public static let closedGroups = "closedGroups"
    public static let elementsOpen = "elementsOpen"
    public static let zoom = "zoom"
    public static let notifyNeedsYou = "notifyNeedsYou"
    public static let recentOpened = "recentOpened"
    public static let expandedBots = "expandedBots"
    public static let profiles = "profiles"
    public static let activeProfile = "activeProfile"
    /// Dropped in 0.9.1 (fixed poll, suggestions always on): removed on load.
    public static let gone = ["refreshSeconds", "suggestedReplies"]
}

/// The board's settings and remembered state.
public struct BoardPrefs: Equatable, Sendable {
    public static let widthRange: ClosedRange<Double> = 300...1400

    public var defaultView: ViewName = .list
    public var floatingChats = true
    /// The window's width limits; each keeps the other on its side.
    public var minWidth: Double = 380 { didSet { if maxWidth < minWidth { maxWidth = minWidth } } }
    public var maxWidth: Double = 520 { didSet { if minWidth > maxWidth { minWidth = maxWidth } } }
    public var appearance: AppearanceChoice = .system
    public var cliPath = ""
    public var bringOrcaToFront = true
    /// Pins the Bots group on top of every view (and takes it out of the regular content). Off by default.
    public var showBotsBoard = false
    /// The global quick switcher shortcut: on by default.
    public var switcherEnabled = true
    /// A notification when an agent starts needing you. Off by default.
    public var notifyNeedsYou = false
    /// The SSH login (`user@host`) used to pair each paired server, by its environment id: servers only run pairing
    /// commands from a shell on the server.
    public var pairLogins: [String: String] = [:]

    // Remembered board state.
    public var host = ""
    public var filters = Filters()
    public var hidden: HiddenElements = []
    public var closedGroups: Set<String> = []
    public var elementsOpen = false
    /// The board window's and the quick switcher's zoom, in percent (one of `Zoom.steps`).
    public var zoom = Zoom.actualSize
    /// What was last opened from the switcher or the board (`SwitcherEntry.id` keys), newest first, at most 20.
    public var recentOpened: [String] = []
    /// Bot blocks showing all their chats, by `botKey` (host and bot name).
    public var expandedBots: Set<String> = []
    /// Profiles (0.10.2), in their order, and the active one's id ("" is All). Deleting the active one picks All.
    public var profiles: [BoardProfile] = [] {
        didSet {
            if !activeProfile.isEmpty && !hasProfile(activeProfile) { activeProfile = "" }
        }
    }
    /// The id can be the active one: a saved profile's, or `NO_PROFILE` while there is one.
    public func hasProfile(_ id: String) -> Bool { profiles.contains { $0.id == id } || id == NO_PROFILE && !profiles.isEmpty }
    /// `NO_PROFILE` lasts until the app quits: the next start shows All.
    public var activeProfile = ""

    public init() {}

    /// The active profile's members, or nil for All.
    public var profileScope: Set<String>? { AgentBoardCore.profileScope(profiles, active: activeProfile) }
    public var activeProfileName: String? { activeProfile == NO_PROFILE ? L("No profile") : profiles.first { $0.id == activeProfile }?.name }

    public mutating func zoom(_ a: Zoom.Action) { zoom = Zoom.apply(a, to: zoom) }
    public mutating func rememberOpen(_ key: String) { let n = rememberOpened(recentOpened, key); if n != recentOpened { recentOpened = n } }
    /// Opens or closes a collapsible group (a project, a bot, a Run).
    public mutating func setGroup(_ key: String, open: Bool) { if open { closedGroups.remove(key) } else { closedGroups.insert(key) } }

    /// Reads the settings; a missing or unreadable value takes its default. `demoProfiles` seeds the profiles when
    /// none were ever saved (demo mode).
    public static func load(_ s: PrefsStorage, demoProfiles: [BoardProfile]? = nil) -> BoardPrefs {
        for gone in PrefKey.gone { s.set(gone, nil) }
        var p = BoardPrefs()
        p.defaultView = ViewName(rawValue: s.string(PrefKey.defaultView) ?? "") ?? .list
        p.floatingChats = s.bool(PrefKey.floatingChats) ?? true
        let lo = s.double(PrefKey.minWidth) ?? 380, hi = s.double(PrefKey.maxWidth) ?? 520
        p.maxWidth = max(lo, hi); p.minWidth = min(lo, hi)
        p.appearance = AppearanceChoice(rawValue: s.string(PrefKey.appearance) ?? "") ?? .system
        p.cliPath = s.string(PrefKey.cliPath) ?? ""
        p.bringOrcaToFront = s.bool(PrefKey.bringOrcaToFront) ?? true
        p.showBotsBoard = s.bool(PrefKey.showBotsBoard) ?? false
        p.switcherEnabled = s.bool(PrefKey.switcherEnabled) ?? true
        p.pairLogins = s.map(PrefKey.pairLogins) ?? [:]
        p.host = s.string(PrefKey.host) ?? ""
        p.filters = decodeFilters(s.data(PrefKey.filters))
        p.hidden = Set((s.strings(PrefKey.hidden) ?? []).compactMap(CardElement.init(rawValue:)))
        p.closedGroups = Set(s.strings(PrefKey.closedGroups) ?? [])
        p.elementsOpen = s.bool(PrefKey.elementsOpen) ?? false
        p.expandedBots = Set(s.strings(PrefKey.expandedBots) ?? [])
        p.notifyNeedsYou = s.bool(PrefKey.notifyNeedsYou) ?? false
        p.recentOpened = s.strings(PrefKey.recentOpened) ?? []
        p.zoom = Zoom.clamp(s.int(PrefKey.zoom) ?? Zoom.actualSize)
        // Before 0.10.2 there were no profiles: the board is "All".
        let saved = s.data(PrefKey.profiles)
        let ps = saved == nil ? demoProfiles ?? [] : decodeProfiles(saved)
        let active = s.string(PrefKey.activeProfile) ?? ""
        p.profiles = ps
        p.activeProfile = ps.contains { $0.id == active } ? active : ""
        return p
    }

    /// Writes the values that differ from `old`.
    public func save(changedFrom old: BoardPrefs, to s: PrefsStorage) {
        func put<T: Equatable>(_ k: KeyPath<BoardPrefs, T>, _ key: String, _ v: (T) -> PrefValue?) {
            if self[keyPath: k] != old[keyPath: k], let value = v(self[keyPath: k]) { s.set(key, value) }
        }
        put(\.defaultView, PrefKey.defaultView) { .string($0.rawValue) }
        put(\.floatingChats, PrefKey.floatingChats) { .bool($0) }
        put(\.minWidth, PrefKey.minWidth) { .double($0) }
        put(\.maxWidth, PrefKey.maxWidth) { .double($0) }
        put(\.appearance, PrefKey.appearance) { .string($0.rawValue) }
        put(\.cliPath, PrefKey.cliPath) { .string($0) }
        put(\.bringOrcaToFront, PrefKey.bringOrcaToFront) { .bool($0) }
        put(\.showBotsBoard, PrefKey.showBotsBoard) { .bool($0) }
        put(\.switcherEnabled, PrefKey.switcherEnabled) { .bool($0) }
        put(\.notifyNeedsYou, PrefKey.notifyNeedsYou) { .bool($0) }
        put(\.pairLogins, PrefKey.pairLogins) { .map($0) }
        put(\.host, PrefKey.host) { .string($0) }
        put(\.filters, PrefKey.filters) { (try? JSONEncoder().encode($0)).map(PrefValue.data) }
        put(\.hidden, PrefKey.hidden) { .strings($0.map(\.rawValue).sorted()) }
        put(\.closedGroups, PrefKey.closedGroups) { .strings($0.sorted()) }
        put(\.elementsOpen, PrefKey.elementsOpen) { .bool($0) }
        put(\.zoom, PrefKey.zoom) { .int($0) }
        put(\.recentOpened, PrefKey.recentOpened) { .strings($0) }
        put(\.expandedBots, PrefKey.expandedBots) { .strings($0.sorted()) }
        put(\.profiles, PrefKey.profiles) { (try? JSONEncoder().encode($0)).map(PrefValue.data) }
        put(\.activeProfile, PrefKey.activeProfile) { .string($0) }
    }
}

/// The saved pills: the defaults when there is nothing saved or it cannot be read (each missing key takes its own
/// default, see `Filters.init(from:)`).
public func decodeFilters(_ data: Data?) -> Filters {
    data.flatMap { try? JSONDecoder().decode(Filters.self, from: $0) } ?? Filters()
}

extension BoardPrefs {
    /// The board's query for a view: the host picker, the pills and the profile, with the search text. "No profile"
    /// needs the board (`snap`); without it, it shows everything.
    public func query(view: ViewName, search: String, now: Int64, in snap: BoardSnapshot? = nil) -> BoardQuery {
        BoardQuery(view: view, host: host, q: search, filters: filters, now: now,
                   profile: AgentBoardCore.profileScope(profiles, active: activeProfile, in: snap))
    }
}
