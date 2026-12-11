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
    @Published var refreshSeconds: Int { didSet { d.set(refreshSeconds, forKey: "refreshSeconds") } }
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
    /// Suggested replies (0.9.0): the board reads Orca's suggested next reply of the chats it watches, which makes it a
    /// reader of those chats (one small model request per finished turn). Off by default.
    /// `AGENTBOARD_SUGGESTIONS=1|0` sets it for this launch only, without saving it.
    @Published var suggestedReplies: Bool { didSet { if !Prefs.suggestionsOverride { d.set(suggestedReplies, forKey: "suggestedReplies") } } }
    private static let suggestionsOverride = ProcessInfo.processInfo.environment["AGENTBOARD_SUGGESTIONS"] != nil

    // Remembered board state.
    @Published var host: String { didSet { d.set(host, forKey: "host") } }
    @Published var filters: Filters { didSet { if let e = try? JSONEncoder().encode(filters) { d.set(e, forKey: "filters") } } }
    @Published var hidden: HiddenElements { didSet { d.set(hidden.map(\.rawValue).sorted(), forKey: "hiddenElements") } }
    @Published var closedGroups: Set<String> { didSet { d.set(closedGroups.sorted(), forKey: "closedGroups") } }
    @Published var elementsOpen: Bool { didSet { d.set(elementsOpen, forKey: "elementsOpen") } }
    /// Bot blocks showing all their chats, by `botKey` (host and bot name).
    @Published var expandedBots: Set<String> { didSet { d.set(expandedBots.sorted(), forKey: "expandedBots") } }

    static let widthRange: ClosedRange<Double> = 300...1400

    init() {
        let d = Prefs.store
        defaultView = ViewName(rawValue: d.string(forKey: "defaultView") ?? "") ?? .list
        let r = d.integer(forKey: "refreshSeconds")
        refreshSeconds = r == 0 ? 15 : min(600, max(5, r))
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
        suggestedReplies = ProcessInfo.processInfo.environment["AGENTBOARD_SUGGESTIONS"].map { $0 == "1" } ?? d.bool(forKey: "suggestedReplies")
        host = d.string(forKey: "host") ?? ""
        filters = (d.data(forKey: "filters").flatMap { try? JSONDecoder().decode(Filters.self, from: $0) }) ?? Filters()
        hidden = Set((d.stringArray(forKey: "hiddenElements") ?? []).compactMap(CardElement.init(rawValue:)))
        closedGroups = Set(d.stringArray(forKey: "closedGroups") ?? [])
        elementsOpen = d.bool(forKey: "elementsOpen")
        expandedBots = Set(d.stringArray(forKey: "expandedBots") ?? [])
    }
}
