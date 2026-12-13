import SwiftUI
import AgentBoardCore

/// Settings and remembered UI state: the shared model (`BoardPrefs`, keys and codecs in AgentBoardCore) kept in
/// UserDefaults, plus the settings only the Mac has (always on top, AeroSpace, the Carbon switcher shortcut).
@MainActor
final class Prefs: ObservableObject {
    static let shared = Prefs()
    /// Demo mode keeps its own settings, so screenshots start from the defaults and never touch the real ones.
    private static let defaults = BoardStore.demo ? UserDefaults(suiteName: "dev.hfps.agent-board.demo")! : UserDefaults.standard
    private let store: PrefsStorage

    @Published var model: BoardPrefs { didSet { model.save(changedFrom: oldValue, to: store) } }

    var defaultView: ViewName { get { model.defaultView } set { model.defaultView = newValue } }
    var floatingChats: Bool { get { model.floatingChats } set { model.floatingChats = newValue } }
    var minWidth: Double { get { model.minWidth } set { model.minWidth = newValue } }
    var maxWidth: Double { get { model.maxWidth } set { model.maxWidth = newValue } }
    var appearance: AppearanceChoice { get { model.appearance } set { model.appearance = newValue } }
    var cliPath: String { get { model.cliPath } set { model.cliPath = newValue } }
    var bringOrcaToFront: Bool { get { model.bringOrcaToFront } set { model.bringOrcaToFront = newValue } }
    var showBotsBoard: Bool { get { model.showBotsBoard } set { model.showBotsBoard = newValue } }
    var switcherEnabled: Bool { get { model.switcherEnabled } set { model.switcherEnabled = newValue } }
    var pairLogins: [String: String] { get { model.pairLogins } set { model.pairLogins = newValue } }
    var host: String { get { model.host } set { model.host = newValue } }
    var filters: Filters { get { model.filters } set { model.filters = newValue } }
    var hidden: HiddenElements { get { model.hidden } set { model.hidden = newValue } }
    var closedGroups: Set<String> { get { model.closedGroups } set { model.closedGroups = newValue } }
    var elementsOpen: Bool { get { model.elementsOpen } set { model.elementsOpen = newValue } }
    var zoom: Int { get { model.zoom } set { model.zoom = newValue } }
    var notifyNeedsYou: Bool { get { model.notifyNeedsYou } set { model.notifyNeedsYou = newValue } }
    var recentOpened: [String] { get { model.recentOpened } set { model.recentOpened = newValue } }
    var expandedBots: Set<String> { get { model.expandedBots } set { model.expandedBots = newValue } }
    var profiles: [BoardProfile] { get { model.profiles } set { model.profiles = newValue } }
    var activeProfile: String { get { model.activeProfile } set { model.activeProfile = newValue } }

    var zoomScale: CGFloat { CGFloat(Zoom.scale(zoom)) }
    func zoom(_ a: Zoom.Action) { model.zoom(a) }
    func rememberOpen(_ key: String) { model.rememberOpen(key) }
    var profileScope: Set<String>? { model.profileScope }
    var activeProfileName: String? { model.activeProfileName }

    // Mac only.
    @Published var alwaysOnTop: Bool { didSet { store.set("alwaysOnTop", .bool(alwaysOnTop)) } }
    @Published var aeroWidth: Bool { didSet { store.set("aeroWidth", .bool(aeroWidth)) } }
    @Published var aeroPath: String { didSet { store.set("aeroPath", .string(aeroPath)) } }
    /// The global quick switcher shortcut, ⌥Space by default (Carbon key codes).
    @Published var switcherShortcut: KeyShortcut {
        didSet { if let e = try? JSONEncoder().encode(switcherShortcut) { store.set("switcherShortcut", .data(e)) } }
    }

    static let widthRange = BoardPrefs.widthRange

    init() {
        let s = UserDefaultsPrefs(Prefs.defaults)
        store = s
        // Demo mode starts with the demo profiles.
        model = BoardPrefs.load(s, demoProfiles: BoardStore.demo ? demoProfiles() : nil)
        alwaysOnTop = s.bool("alwaysOnTop") ?? false
        aeroWidth = s.bool("aeroWidth") ?? true
        aeroPath = s.string("aeroPath") ?? ""
        switcherShortcut = (s.data("switcherShortcut").flatMap { try? JSONDecoder().decode(KeyShortcut.self, from: $0) }) ?? .defaultSwitcher
    }
}

/// `PrefsStorage` in UserDefaults.
final class UserDefaultsPrefs: PrefsStorage {
    private let d: UserDefaults
    init(_ d: UserDefaults) { self.d = d }
    func bool(_ key: String) -> Bool? { d.object(forKey: key) as? Bool }
    func int(_ key: String) -> Int? { d.object(forKey: key) as? Int }
    func double(_ key: String) -> Double? { d.object(forKey: key) as? Double }
    func string(_ key: String) -> String? { d.string(forKey: key) }
    func strings(_ key: String) -> [String]? { d.stringArray(forKey: key) }
    func map(_ key: String) -> [String: String]? { d.dictionary(forKey: key) as? [String: String] }
    func data(_ key: String) -> Data? { d.data(forKey: key) }
    func set(_ key: String, _ value: PrefValue?) {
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
