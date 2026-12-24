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

    @Published var model: BoardPrefs { didSet { if !reading { model.save(changedFrom: oldValue, to: store) } } }
    /// `model` is taking what another process saved: nothing to write back.
    private var reading = false
    private var watch: DefaultsWatch?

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

    init(_ own: UserDefaults? = nil) {
        let defaults = own ?? Prefs.defaults
        let s = UserDefaultsPrefs(defaults)
        store = s
        // Demo mode starts with the demo profiles.
        model = BoardPrefs.load(s, demoProfiles: BoardStore.demo ? demoProfiles() : nil)
        alwaysOnTop = s.bool("alwaysOnTop") ?? false
        aeroWidth = s.bool("aeroWidth") ?? true
        aeroPath = s.string("aeroPath") ?? ""
        switcherShortcut = (s.data("switcherShortcut").flatMap { try? JSONDecoder().decode(KeyShortcut.self, from: $0) }) ?? .defaultSwitcher
        watch = DefaultsWatch(defaults, key: PrefKey.profiles) { [weak self] in Task { @MainActor in self?.readProfiles() } }
    }

    /// The phone's engine on this Mac files projects and bots into the same profiles.
    private func readProfiles() {
        guard let saved = store.data(PrefKey.profiles) else { return }
        let fresh = decodeProfiles(saved)
        guard fresh != profiles else { return }
        reading = true
        profiles = fresh
        reading = false
    }
}

/// Calls `then` when the key changes, from this process or another.
private final class DefaultsWatch: NSObject {
    private let d: UserDefaults, key: String, then: () -> Void
    init(_ d: UserDefaults, key: String, then: @escaping () -> Void) {
        self.d = d; self.key = key; self.then = then
        super.init()
        d.addObserver(self, forKeyPath: key, context: nil)
    }
    deinit { d.removeObserver(self, forKeyPath: key) }
    override func observeValue(forKeyPath: String?, of: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) { then() }
}
