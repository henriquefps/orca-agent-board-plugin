import SwiftUI
import AgentBoardCore

struct SettingsView: View {
    @EnvironmentObject var prefs: Prefs
    @State private var resolved: String?
    @State private var aero: String?

    private func numeric<T: Strideable>(_ title: String, _ shown: String, _ value: Binding<T>, _ range: ClosedRange<T>, _ step: T.Stride) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(shown).monospacedDigit().foregroundStyle(.secondary)
                Stepper(title, value: value, in: range, step: step).labelsHidden()
            }
        }
    }

    var body: some View {
        Form {
            Section("Board") {
                Picker("Default view", selection: $prefs.defaultView) {
                    ForEach(ViewName.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                numeric("Refresh every", "\(prefs.refreshSeconds) s", $prefs.refreshSeconds, 5...600, 5)
                Toggle("Floating workspace chats", isOn: $prefs.floatingChats)
                Toggle("Bring Orca to the front after opening", isOn: $prefs.bringOrcaToFront)
            }
            Section("Window") {
                numeric("Minimum width", "\(Int(prefs.minWidth)) pt", $prefs.minWidth, Prefs.widthRange, 20)
                numeric("Maximum width", "\(Int(prefs.maxWidth)) pt", $prefs.maxWidth, Prefs.widthRange, 20)
                Toggle("Always on top", isOn: $prefs.alwaysOnTop)
                Text("Dragging the window edge stops at the maximum width; its height is free. Always on top uses a floating window, which a tiling window manager such as AeroSpace leaves floating: keep it off to have the window tiled.").font(.caption).foregroundStyle(.secondary)
            }
            Section("AeroSpace") {
                Toggle("Width in AeroSpace", isOn: $prefs.aeroWidth).disabled(aero == nil)
                VStack(alignment: .leading, spacing: 6) {
                    Text("AeroSpace path (empty: /opt/homebrew/bin or /usr/local/bin)")
                    TextField("AeroSpace path", text: $prefs.aeroPath, prompt: Text(AeroSpace.candidates[0])).labelsHidden()
                    Text(aero.map { "Using \($0). A tiled window gets the preferred width (the current width kept between the minimum and maximum) with aerospace resize." } ?? "AeroSpace not found: the window is a regular window and nothing else happens.")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            Section("Orca") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Orca CLI path (empty: the one inside Orca.app)")
                    TextField("Orca CLI path", text: $prefs.cliPath, prompt: Text(OrcaCLI.defaultPath)).labelsHidden()
                    Text(resolved.map { "Using \($0)" } ?? "Orca CLI not found")
                        .font(.caption).foregroundStyle(resolved == nil ? Color.red : Color.secondary).textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
        .onAppear { resolved = OrcaCLI.resolve(override: prefs.cliPath); aero = AeroSpace.resolve(override: prefs.aeroPath) }
        .onChange(of: prefs.aeroPath) { _, v in aero = AeroSpace.resolve(override: v) }
        .onChange(of: prefs.cliPath) { _, v in resolved = OrcaCLI.resolve(override: v) }
    }
}
