import SwiftUI
import AgentBoardCore

/// Settings in the kit's shape: a short list of grouped rows on the left, one screen per row on the right,
/// every screen and control saying what it changes. Preferences save on change.
enum SettingsScreen: String, CaseIterable, Identifiable {
    case appearance, board, window, orca
    var id: String { rawValue }
    var title: String { switch self { case .appearance: L("Appearance"); case .board: L("Board"); case .window: L("Window"); case .orca: "Orca" } }
    var icon: PhosphorIcon { switch self { case .appearance: .circleHalf; case .board: .kanban; case .window: .desktop; case .orca: .gitBranch } }
    var blurb: String {
        switch self {
        case .appearance: L("How Agent Board looks: light, dark, or the same as macOS.")
        case .board: L("What the board reads and how often it refreshes.")
        case .window: L("The window's width, where it sits, and how a tiling window manager treats it.")
        case .orca: L("Where Agent Board finds Orca's command line, which it reads the agents from.")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var prefs: Prefs
    nonisolated(unsafe) static var initialScreen: SettingsScreen = .appearance
    @State private var screen: SettingsScreen = SettingsView.initialScreen

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                group(L("Preferences"), [.appearance, .board])
                group(L("App"), [.window, .orca])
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
        .frame(width: 800, height: 540)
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
                            Spacer()
                            Text(value(s)).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).lineLimit(1)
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
        case .board: "\(prefs.refreshSeconds) s"
        case .window: "\(Int(prefs.minWidth))–\(Int(prefs.maxWidth))"
        case .orca: ""
        }
    }

    @ViewBuilder private var detail: some View {
        switch screen {
        case .appearance: AppearanceScreen()
        case .board: BoardScreen()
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
            SettingRow(title: L("Default view"), help: L("The view the board opens on at launch. You can still switch at any time with the List, Projects and Tree control.")) {
                Picker(L("Default view"), selection: $prefs.defaultView) {
                    ForEach(ViewName.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 130)
            }
            Hairline()
            SettingRow(title: L("Refresh every"), help: L("How often the board asks Orca for the agents of every machine. Shorter is fresher and asks Orca more often.")) {
                stepper("\(prefs.refreshSeconds) s", $prefs.refreshSeconds, 5...600, 5)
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
