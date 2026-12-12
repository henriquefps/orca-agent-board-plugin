import SwiftUI
import AgentBoardCore

/// Settings and remembered UI state, in UserDefaults.
@MainActor
final class Prefs: ObservableObject {
    static let shared = Prefs()
    /// Demo mode keeps its own settings, so screenshots start from the defaults and never touch the real ones.
    private static let store = BoardStore.demo ? UserDefaults(suiteName: "dev.hfps.agent-board.demo")! : UserDefaults.standard
    private let d = Prefs.store

    @Published var defaultView: ViewName { didSet { d.set(defaultView.rawValue, forKey: "defaultView") } }
    @Published var floatingChats: Bool { didSet { d.set(floatingChats, forKey: "floatingChats") } }
    @Published var minWidth: Double { didSet { d.set(minWidth, forKey: "minWidth"); if maxWidth < minWidth { maxWidth = minWidth } } }
    @Published var maxWidth: Double { didSet { d.set(maxWidth, forKey: "maxWidth"); if minWidth > maxWidth { minWidth = maxWidth } } }
    @Published var alwaysOnTop: Bool { didSet { d.set(alwaysOnTop, forKey: "alwaysOnTop") } }
    @Published var aeroWidth: Bool { didSet { d.set(aeroWidth, forKey: "aeroWidth") } }
    @Published var aeroPath: String { didSet { d.set(aeroPath, forKey: "aeroPath") } }
    @Published var appearance: AppearanceChoice { didSet { d.set(appearance.rawValue, forKey: "appearance") } }
    @Published var cliPath: String { didSet { d.set(cliPath, forKey: "cliPath") } }
    @Published var bringOrcaToFront: Bool { didSet { d.set(bringOrcaToFront, forKey: "bringOrcaToFront") } }
    /// Pins the Bots group on top of every view (and takes it out of the regular content). Off by default.
    @Published var showBotsBoard: Bool { didSet { d.set(showBotsBoard, forKey: "showBotsBoard") } }
    /// The global quick switcher shortcut: on by default, ⌥Space by default.
    @Published var switcherEnabled: Bool { didSet { d.set(switcherEnabled, forKey: "switcherEnabled") } }
    @Published var switcherShortcut: KeyShortcut { didSet { if let e = try? JSONEncoder().encode(switcherShortcut) { d.set(e, forKey: "switcherShortcut") } } }

    /// The SSH login (`user@host`) used to pair each paired server, by its environment id: servers only run pairing
    /// commands from a shell on the server.
    @Published var pairLogins: [String: String] { didSet { d.set(pairLogins, forKey: "pairLogins") } }

    // Remembered board state.
    @Published var host: String { didSet { d.set(host, forKey: "host") } }
    @Published var filters: Filters { didSet { if let e = try? JSONEncoder().encode(filters) { d.set(e, forKey: "filters") } } }
    @Published var hidden: HiddenElements { didSet { d.set(hidden.map(\.rawValue).sorted(), forKey: "hiddenElements") } }
    @Published var closedGroups: Set<String> { didSet { d.set(closedGroups.sorted(), forKey: "closedGroups") } }
    @Published var elementsOpen: Bool { didSet { d.set(elementsOpen, forKey: "elementsOpen") } }
    /// The board window's and the quick switcher's zoom, in percent (one of `Zoom.steps`).
    @Published var zoom: Int { didSet { d.set(zoom, forKey: "zoom") } }
    var zoomScale: CGFloat { CGFloat(Zoom.scale(zoom)) }
    func zoom(_ a: Zoom.Action) { zoom = Zoom.apply(a, to: zoom) }
    /// A macOS notification when an agent starts needing you. Off by default.
    @Published var notifyNeedsYou: Bool { didSet { d.set(notifyNeedsYou, forKey: "notifyNeedsYou") } }
    /// What was last opened from the switcher or the board (`SwitcherEntry.id` keys), newest first, at most 20.
    @Published var recentOpened: [String] { didSet { d.set(recentOpened, forKey: "recentOpened") } }
    func rememberOpen(_ key: String) { let n = rememberOpened(recentOpened, key); if n != recentOpened { recentOpened = n } }
    /// Bot blocks showing all their chats, by `botKey` (host and bot name).
    @Published var expandedBots: Set<String> { didSet { d.set(expandedBots.sorted(), forKey: "expandedBots") } }
    /// Profiles (0.10.2), in their order, and the active one's id ("" is All).
    @Published var profiles: [BoardProfile] {
        didSet {
            if let e = try? JSONEncoder().encode(profiles) { d.set(e, forKey: "profiles") }
            if !activeProfile.isEmpty && !profiles.contains(where: { $0.id == activeProfile }) { activeProfile = "" }
        }
    }
    @Published var activeProfile: String { didSet { d.set(activeProfile, forKey: "activeProfile") } }
    /// The active profile's members, or nil for All.
    var profileScope: Set<String>? { AgentBoardCore.profileScope(profiles, active: activeProfile) }
    var activeProfileName: String? { profiles.first { $0.id == activeProfile }?.name }

    static let widthRange: ClosedRange<Double> = 300...1400

    init() {
        let d = Prefs.store
        defaultView = ViewName(rawValue: d.string(forKey: "defaultView") ?? "") ?? .list
        // 0.9.1 dropped the refresh interval and the suggested-replies switch (fixed poll, suggestions always on).
        for gone in ["refreshSeconds", "suggestedReplies"] { d.removeObject(forKey: gone) }
        floatingChats = d.object(forKey: "floatingChats") as? Bool ?? true
        let lo = d.object(forKey: "minWidth") as? Double ?? 380
        let hi = d.object(forKey: "maxWidth") as? Double ?? 520
        minWidth = min(lo, hi); maxWidth = max(lo, hi)
        alwaysOnTop = d.bool(forKey: "alwaysOnTop")
        aeroWidth = d.object(forKey: "aeroWidth") as? Bool ?? true
        aeroPath = d.string(forKey: "aeroPath") ?? ""
        appearance = AppearanceChoice(rawValue: d.string(forKey: "appearance") ?? "") ?? .system
        cliPath = d.string(forKey: "cliPath") ?? ""
        bringOrcaToFront = d.object(forKey: "bringOrcaToFront") as? Bool ?? true
        showBotsBoard = d.bool(forKey: "showBotsBoard")
        switcherEnabled = d.object(forKey: "switcherEnabled") as? Bool ?? true
        switcherShortcut = (d.data(forKey: "switcherShortcut").flatMap { try? JSONDecoder().decode(KeyShortcut.self, from: $0) }) ?? .defaultSwitcher
        pairLogins = d.dictionary(forKey: "pairLogins") as? [String: String] ?? [:]
        host = d.string(forKey: "host") ?? ""
        filters = (d.data(forKey: "filters").flatMap { try? JSONDecoder().decode(Filters.self, from: $0) }) ?? Filters()
        hidden = Set((d.stringArray(forKey: "hiddenElements") ?? []).compactMap(CardElement.init(rawValue:)))
        closedGroups = Set(d.stringArray(forKey: "closedGroups") ?? [])
        elementsOpen = d.bool(forKey: "elementsOpen")
        expandedBots = Set(d.stringArray(forKey: "expandedBots") ?? [])
        notifyNeedsYou = d.bool(forKey: "notifyNeedsYou")
        recentOpened = d.stringArray(forKey: "recentOpened") ?? []
        zoom = Zoom.clamp(d.object(forKey: "zoom") as? Int ?? Zoom.actualSize)
        // Before 0.10.2 there were no profiles: the board is "All". Demo mode starts with the demo profiles.
        let ps = BoardStore.demo && d.data(forKey: "profiles") == nil ? demoProfiles() : decodeProfiles(d.data(forKey: "profiles"))
        let active = d.string(forKey: "activeProfile") ?? ""
        profiles = ps
        activeProfile = ps.contains { $0.id == active } ? active : ""
    }
}
