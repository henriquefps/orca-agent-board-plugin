import SwiftUI
import AgentBoardCore

/// Settings in the kit's shape: a short list of grouped rows on the left, one screen per row on the right,
/// every screen and control saying what it changes. Preferences save on change.
enum SettingsScreen: String, CaseIterable, Identifiable {
    case appearance, board, profiles, switcher, connection, window, orca
    var id: String { rawValue }
    var title: String { switch self { case .appearance: L("Appearance"); case .board: L("Board"); case .profiles: L("Profiles"); case .switcher: L("Quick switcher"); case .connection: L("Connection"); case .window: L("Window"); case .orca: "Orca" } }
    var icon: PhosphorIcon { switch self { case .appearance: .circleHalf; case .board: .kanban; case .profiles: .folder; case .switcher: .keyboard; case .connection: .plugsConnected; case .window: .desktop; case .orca: .gitBranch } }
    var blurb: String {
        switch self {
        case .appearance: L("How Agent Board looks: light, dark, or the same as macOS.")
        case .board: L("What the board reads and shows.")
        case .profiles: L("Named sets of projects and bots. The picker at the top of the board shows one profile, or All; the quick switcher and the menu bar count always cover everything.")
        case .switcher: L("A shortcut that opens a search over every agent on every machine, from any app, and the board's own keys.")
        case .connection: L("How the board reaches each machine: OrcaLink, Orca's pairing protocol, or the Orca CLI.")
        case .window: L("The window's width, where it sits, and how a tiling window manager treats it.")
        case .orca: L("Where Agent Board finds Orca's command line, which it reads the agents from.")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var prefs: Prefs
    nonisolated(unsafe) static var initialScreen: SettingsScreen = .appearance
    /// The screen to show when the Settings window next appears ("Edit profiles…" before Settings is open).
    nonisolated(unsafe) static var pendingScreen: SettingsScreen?
    @State private var screen: SettingsScreen = SettingsView.initialScreen
    @ObservedObject private var connections = ConnectionsModel.shared

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                group(L("Preferences"), [.appearance, .board, .profiles, .switcher])
                group(L("App"), [.connection, .window, .orca])
                Spacer()
            }
            .padding(14).frame(width: 260).background(Theme.background)
            Hairline(axis: .vertical)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(screen.title).font(Theme.Fonts.windowTitle).accessibilityAddTraits(.isHeader)
                        Text(screen.blurb).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                    }
                    detail
                }
                .padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.background)
        }
        .frame(width: 800, height: 580)
        .onAppear {
            connections.reload()
            if let p = SettingsView.pendingScreen { screen = p; SettingsView.pendingScreen = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showSettingsScreen)) { n in
            if let s = (n.object as? String).flatMap(SettingsScreen.init(rawValue:)) { screen = s }
        }
        .agentBoardTheme()
        .background(Theme.background)
    }

    private func group(_ title: String, _ screens: [SettingsScreen]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(title).padding(.leading, 6)
            VStack(spacing: 0) {
                ForEach(Array(screens.enumerated()), id: \.element) { i, s in
                    if i > 0 { Hairline() }
                    Button { screen = s } label: {
                        HStack(spacing: 10) {
                            s.icon.image(18).foregroundStyle(Theme.mutedForeground)
                            Text(s.title).font(screen == s ? Theme.Fonts.bodyMedium : Theme.Fonts.body).lineLimit(1).fixedSize()
                            Spacer(minLength: 4)
                            Text(value(s)).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).lineLimit(1).fixedSize()
                            PhosphorIcon.caretRight.image(12).foregroundStyle(Theme.mutedForeground)
                        }
                        .padding(.horizontal, 10).frame(minHeight: 44)
                        .background(screen == s ? Theme.muted : Color.clear)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
        }
    }

    private func value(_ s: SettingsScreen) -> String {
        switch s {
        case .appearance: prefs.appearance.title
        case .board: prefs.defaultView.title
        case .profiles: prefs.activeProfileName ?? L("All")
        case .switcher: prefs.switcherEnabled ? GlobalHotKey.label(prefs.switcherShortcut) : L("Off")
        case .connection: "\(connections.linkedCount)/\(connections.rows.count)"
        case .window: "\(Int(prefs.minWidth))–\(Int(prefs.maxWidth))"
        case .orca: ""
        }
    }

    @ViewBuilder private var detail: some View {
        switch screen {
        case .appearance: AppearanceScreen()
        case .board: BoardScreen()
        case .profiles: ProfilesScreen()
        case .switcher: SwitcherScreen()
        case .connection: ConnectionScreen()
        case .window: WindowScreen()
        case .orca: OrcaScreen()
        }
    }
}

/// A card of rows. Each row: a control and a line saying what changes when you change it.
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct SettingRow<Control: View>: View {
    let title: String
    let help: String
    @ViewBuilder var control: Control
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(title).font(Theme.Fonts.bodyMedium)
                Spacer(minLength: 12)
                control
            }
            Text(help).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }
}

private func stepper(_ shown: String, _ value: Binding<Int>, _ range: ClosedRange<Int>, _ step: Int) -> some View {
    HStack(spacing: 8) { Text(shown).font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground); Stepper("", value: value, in: range, step: step).labelsHidden() }
}

struct AppearanceScreen: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        SettingsCard {
            SettingRow(title: L("Theme"), help: L("System follows the macOS appearance and changes with it. Light and Dark keep Agent Board that way whatever macOS does. Applies at once.")) {
                Picker(L("Theme"), selection: $prefs.appearance) {
                    ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
            }
        }
    }
}

struct BoardScreen: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        SettingsCard {
            SettingRow(title: L("Default view"), help: L("The view the board opens on at launch. You can still switch at any time with the List, Projects, Tree and Runs control.")) {
                Picker(L("Default view"), selection: $prefs.defaultView) {
                    ForEach(ViewName.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 130)
            }
            Hairline()
            SettingRow(title: L("Recent period"), help: L("How far back the Recent filter looks: it hides workspaces whose last activity is older. Workspaces that need you or run always show. The Recent pill on the board turns the filter on; right-click it to change the period there too.")) {
                Picker(L("Recent period"), selection: $prefs.filters.recentDays) {
                    ForEach(RECENT_PERIODS, id: \.self) { Text(recentPeriodLabel($0)).tag($0) }
                }.labelsHidden().frame(width: 130)
            }
            Hairline()
            SettingRow(title: L("Floating workspace chats"), help: L("Shows chats that Orca keeps outside any worktree. Off hides them from every view and from the menu bar count.")) {
                Toggle("", isOn: $prefs.floatingChats).labelsHidden().toggleStyle(.switch)
            }
            Hairline()
            SettingRow(title: L("Show bots board"), help: L("Pins one Bots group, with the chats of every bot on every machine, at the top of List, Projects and Tree, and takes those chats out of the rest of the board. Off shows Bots as a regular project.")) {
                Toggle("", isOn: $prefs.showBotsBoard).labelsHidden().toggleStyle(.switch)
            }
            Hairline()
            SettingRow(title: L("Bring Orca to the front after opening"), help: L("When you press a card, Orca's window comes forward as well as selecting the agent. Off selects the agent and leaves Orca where it is.")) {
                Toggle("", isOn: $prefs.bringOrcaToFront).labelsHidden().toggleStyle(.switch)
            }
        }
    }
}

struct WindowScreen: View {
    @EnvironmentObject var prefs: Prefs
    @State private var aero: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard {
                SettingRow(title: L("Minimum width"), help: L("The window cannot be made narrower than this.")) {
                    stepper("\(Int(prefs.minWidth)) pt", Binding(get: { Int(prefs.minWidth) }, set: { prefs.minWidth = Double($0) }), Int(Prefs.widthRange.lowerBound)...Int(Prefs.widthRange.upperBound), 20)
                }
                Hairline()
                SettingRow(title: L("Maximum width"), help: L("Dragging the window edge stops here. It is not a hard limit: full screen and tiling managers can go wider. Height is free.")) {
                    stepper("\(Int(prefs.maxWidth)) pt", Binding(get: { Int(prefs.maxWidth) }, set: { prefs.maxWidth = Double($0) }), Int(Prefs.widthRange.lowerBound)...Int(Prefs.widthRange.upperBound), 20)
                }
                Hairline()
                SettingRow(title: L("Always on top"), help: L("Keeps the board above other windows. It becomes a floating window, which tiling managers such as AeroSpace leave floating: keep it off to have the window tiled.")) {
                    Toggle("", isOn: $prefs.alwaysOnTop).labelsHidden().toggleStyle(.switch)
                }
            }
            Eyebrow("AeroSpace")
            SettingsCard {
                SettingRow(title: L("Width in AeroSpace"), help: aero == nil
                    ? L("AeroSpace was not found, so the window is a regular window and nothing else happens.")
                    : L("When AeroSpace tiles the window, Agent Board asks it for a width between the minimum and the maximum (aerospace resize) at launch and when you change them. Using %@.", aero ?? "")) {
                    Toggle("", isOn: $prefs.aeroWidth).labelsHidden().toggleStyle(.switch).disabled(aero == nil)
                }
                Hairline()
                SettingRow(title: L("AeroSpace path"), help: L("Empty looks in /opt/homebrew/bin and /usr/local/bin. Fill it in only if aerospace lives somewhere else.")) {
                    TextField("", text: $prefs.aeroPath, prompt: Text(AeroSpace.candidates[0])).textFieldStyle(.roundedBorder).frame(width: 240)
                }
            }
        }
        .onAppear { aero = AeroSpace.resolve(override: prefs.aeroPath) }
        .onChange(of: prefs.aeroPath) { _, v in aero = AeroSpace.resolve(override: v) }
    }
}

struct OrcaScreen: View {
    @EnvironmentObject var prefs: Prefs
    @State private var resolved: String?
    var body: some View {
        SettingsCard {
            SettingRow(title: L("Orca CLI path"), help: resolved.map { L("Using %@. Empty uses the command line inside Orca.app; fill it in to use another copy.", $0) } ?? L("Orca CLI not found: the board stays empty until this points at the orca command.")) {
                TextField("", text: $prefs.cliPath, prompt: Text(OrcaCLI.defaultPath)).textFieldStyle(.roundedBorder).frame(width: 260)
            }
        }
        .onAppear { resolved = OrcaCLI.resolve(override: prefs.cliPath) }
        .onChange(of: prefs.cliPath) { _, v in resolved = OrcaCLI.resolve(override: v) }
    }
}

struct SwitcherScreen: View {
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var hotKey = GlobalHotKey.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard {
                SettingRow(title: L("Global shortcut"), help: L("Opens the quick switcher from any app, even when the board window is hidden or on another workspace. Off frees the keys for other apps.")) {
                    Toggle("", isOn: $prefs.switcherEnabled).labelsHidden().toggleStyle(.switch)
                }
                Hairline()
                SettingRow(title: L("Shortcut"), help: shortcutHelp) {
                    HStack(spacing: 8) {
                        if prefs.switcherShortcut != .defaultSwitcher {
                            Button(L("Default")) { prefs.switcherShortcut = .defaultSwitcher }.buttonStyle(.plain)
                                .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                        }
                        ShortcutRecorder(shortcut: $prefs.switcherShortcut)
                    }
                    .disabled(!prefs.switcherEnabled)
                }
                Hairline()
                SettingRow(title: L("Notify when an agent needs you"), help: L("A macOS notification when an agent starts needing you; clicking it opens the switcher on that agent. The menu bar count is always there: clicking it opens the switcher on the first agent that needs you.")) {
                    Toggle("", isOn: $prefs.notifyNeedsYou).labelsHidden().toggleStyle(.switch)
                        .onChange(of: prefs.notifyNeedsYou) { _, on in if on { NeedsYouNotifier.shared.requestPermission() } }
                }
            }
            Eyebrow(L("In the switcher"))
            SettingsCard {
                keys([("↑ ↓", L("Move between rows")), ("↩", L("Open in Orca and close")), ("⌘↩", L("Open and bring Orca to the front, whatever the setting")),
                      ("⌘C", L("Copy the Orca session id")), ("⌘R", L("Reply: show the chat on the board with its reply field open")),
                      ("esc", L("Close (clicking elsewhere closes it too)"))])
            }
            Text(L("The switcher lists every agent on every machine: needs you first, then what you opened last (Recent), then running, then by last activity. Typing also finds projects (↩ opens the project's main workspace) and workspaces without a chat, and ranks everything by name, title, project, workspace, bot name and last message. It follows the board's host picker and the Floating workspace chats setting, not the filter pills."))
                .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).fixedSize(horizontal: false, vertical: true)
            Eyebrow(L("On the board"))
            SettingsCard {
                keys([("↑ ↓  j k", L("Move the selection between cards")), ("↩", L("Open the selected card")), ("R", L("Mark its workspace as read")),
                      (L("Space"), L("Reply to the selected chat")), ("← →", L("Collapse or expand a Projects group")), ("⌘F", L("Search")), ("esc", L("Clear the search, then the selection"))])
            }
            Eyebrow(L("In a reply"))
            SettingsCard {
                keys([("↩", L("Send")), ("⇧↩", L("New line")), ("esc", L("Cancel"))])
            }
        }
    }

    private var shortcutHelp: String {
        let k = GlobalHotKey.label(prefs.switcherShortcut)
        if case .failed(_, let status) = hotKey.state {
            return L("Another app already uses %@ (error %d): choose other keys.", k, Int(status))
        }
        if prefs.switcherEnabled && GlobalHotKey.systemConflict(prefs.switcherShortcut) {
            return L("macOS uses %@ for one of its own shortcuts (Keyboard settings), so it may never reach Agent Board: choose other keys.", k)
        }
        return L("Click it, then press the new keys, with ⌘, ⌥ or ⌃. Esc cancels. The default is ⌥Space: ⌘Space is Spotlight, and ⌃Space and ⌃⌥Space switch input sources.")
    }

    private func keys(_ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Hairline() }
                HStack(spacing: 12) {
                    Text(r.0).font(Theme.Fonts.bodyMedium).foregroundStyle(Theme.foreground).frame(width: 96, alignment: .leading)
                    Text(r.1).font(Theme.Fonts.body).foregroundStyle(Theme.mutedForeground)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
    }
}

/// Click, then press keys: the next key with ⌘, ⌥ or ⌃ (or a function key) becomes the shortcut. Esc cancels.
/// While it listens the global shortcut is off, so pressing the current one records it instead of opening the switcher.
struct ShortcutRecorder: View {
    @Binding var shortcut: KeyShortcut
    @State private var recording = false
    @State private var monitor: Any?
    @State private var hint: String?
    @State private var hover = false

    var body: some View {
        Button { recording ? stop() : start() } label: {
            Text(recording ? (hint ?? L("Press keys…")) : GlobalHotKey.label(shortcut))
                .font(recording ? Theme.Fonts.meta : Theme.Fonts.mono(13))
                .foregroundStyle(recording ? Theme.mutedForeground : Theme.foreground)
                .frame(minWidth: 120).padding(.horizontal, 12).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(recording ? Theme.accent : hover ? Theme.muted : Theme.background))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(recording ? Theme.primary.opacity(0.6) : Theme.input, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help(L("Click, then press the new shortcut"))
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        hint = nil
        GlobalHotKey.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let code = e.keyCode, mods = GlobalHotKey.carbonModifiers(e.modifierFlags)
            MainActor.assumeIsolated {
                if code == 53 && mods == 0 { stop(); return }
                let k = KeyShortcut(keyCode: UInt32(code), modifiers: mods)
                if k.isValid { shortcut = k; stop() } else { hint = L("Add ⌘, ⌥ or ⌃") }
            }
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        if recording { recording = false; HotKeyWiring.apply() }
    }
}

/// Profiles: the list (add, rename, reorder, delete) and the selected profile's projects and bots.
struct ProfilesScreen: View {
    @EnvironmentObject var prefs: Prefs
    @EnvironmentObject var store: BoardStore
    @State private var selected: String?

    private var current: Int? {
        let id = selected ?? prefs.profiles.first?.id
        return prefs.profiles.firstIndex { $0.id == id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Eyebrow(L("Profiles"))
                Spacer()
                QuietButton(title: L("Add profile")) { add() }
            }
            if prefs.profiles.isEmpty {
                SettingsCard {
                    Text(L("No profiles yet. Add one, pick its projects, then choose it from the picker at the top of the board (⌘1 to ⌘9)."))
                        .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).fixedSize(horizontal: false, vertical: true)
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                SettingsCard {
                    ForEach(Array(prefs.profiles.enumerated()), id: \.element.id) { i, p in
                        if i > 0 { Hairline() }
                        row(i, p)
                    }
                }
                if let i = current { members(i) }
            }
        }
        // The first name field would take the focus (its text selected) whenever the screen opens.
        .onAppear { DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) } }
    }

    private func row(_ i: Int, _ p: BoardProfile) -> some View {
        let on = current == i
        return HStack(spacing: 10) {
            Text(verbatim: i < 9 ? "⌘\(i + 1)" : "").font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground).frame(width: 28, alignment: .leading)
            TextField(L("Name"), text: Binding(get: { prefs.profiles[safe: i]?.name ?? "" }, set: { v in
                if prefs.profiles.indices.contains(i) { prefs.profiles[i].name = v }
            }))
            .textFieldStyle(.plain).font(on ? Theme.Fonts.bodyMedium : Theme.Fonts.body)
            Text(L("%d selected", p.members.count)).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).lineLimit(1).fixedSize()
            small(.arrowUp, L("Move up"), disabled: i == 0) { move(i, by: -1) }
            small(.arrowDown, L("Move down"), disabled: i == prefs.profiles.count - 1) { move(i, by: 1) }
            small(.trash, L("Delete profile")) { delete(i) }
        }
        .padding(.horizontal, 16).frame(minHeight: 44)
        .background(on ? Theme.muted : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { selected = p.id }
    }

    private func small(_ icon: PhosphorIcon, _ help: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon.image(14).foregroundStyle(Theme.mutedForeground).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(disabled).opacity(disabled ? 0.35 : 1).help(help).accessibilityLabel(help)
    }

    private func members(_ i: Int) -> some View {
        let p = prefs.profiles[i]
        let all = profileCandidates(store.snapshot, prefs.profiles)
        let projects = all.filter { $0.kind == .project }, bots = all.filter { $0.kind == .bot }
        return VStack(alignment: .leading, spacing: 10) {
            Eyebrow(L("In %@", p.name.isEmpty ? L("this profile") : p.name))
            SettingsCard {
                VStack(alignment: .leading, spacing: 0) {
                    checklist(L("Projects"), projects, i)
                    if !bots.isEmpty { Hairline(); checklist(L("Bots"), bots, i) }
                }
            }
            Text(L("A project counts on every machine it is on. Muted names are saved here but not on the board now; they stay until you untick them."))
                .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func checklist(_ title: String, _ items: [ProfileCandidate], _ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.Fonts.bodyMedium)
            if items.isEmpty {
                Text(L("Nothing on the board yet.")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
            }
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(items) { c in
                    Toggle(isOn: Binding(get: { prefs.profiles[safe: i]?.members.contains(c.key) ?? false }, set: { _ in
                        if prefs.profiles.indices.contains(i) { prefs.profiles[i] = toggleMember(prefs.profiles[i], c.key) }
                    })) {
                        Text(verbatim: c.name).font(Theme.Fonts.meta).foregroundStyle(c.seen ? Theme.foreground : Theme.mutedForeground).lineLimit(1)
                    }
                    .toggleStyle(.checkbox)
                    .help(c.seen ? c.key : L("%@: not on the board now", c.key))
                }
            }
        }
        .padding(16)
    }

    private func add() {
        let n = prefs.profiles.count + 1
        let p = BoardProfile(name: L("Profile %d", n))
        prefs.profiles.append(p)
        selected = p.id
    }

    private func move(_ i: Int, by d: Int) {
        let j = i + d
        guard prefs.profiles.indices.contains(i), prefs.profiles.indices.contains(j) else { return }
        prefs.profiles.swapAt(i, j)
    }

    private func delete(_ i: Int) {
        guard prefs.profiles.indices.contains(i) else { return }
        let id = prefs.profiles[i].id
        prefs.profiles.remove(at: i)
        if selected == id { selected = prefs.profiles.first?.id }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
