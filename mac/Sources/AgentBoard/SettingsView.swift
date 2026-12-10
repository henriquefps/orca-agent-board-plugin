import SwiftUI
import AgentBoardCore

struct SettingsView: View {
    @EnvironmentObject var prefs: Prefs
    @State private var resolved: String?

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
                Text("The window cannot be dragged wider than the maximum; its height is free.").font(.caption).foregroundStyle(.secondary)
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
        .onAppear { resolved = OrcaCLI.resolve(override: prefs.cliPath) }
        .onChange(of: prefs.cliPath) { _, v in resolved = OrcaCLI.resolve(override: v) }
    }
}
