import SwiftUI
import AgentBoardCore
import AgentBoardLink
import OrcaLink

/// What Settings › Connection shows: every host's OrcaLink state, and Pair / Unpair.
@MainActor
final class ConnectionsModel: ObservableObject {
    static let shared = ConnectionsModel()

    struct Note: Equatable { var text: String; var tone: Toast.Tone }

    @Published private(set) var rows: [LinkStatus] = []
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var notes: [String: Note] = [:]

    var unpairedCount: Int { rows.filter { !$0.paired }.count }
    var linkedCount: Int { rows.filter { $0.source == .link }.count }

    func reload() {
        rows = BoardStore.demo ? Self.demoRows : BoardStore.shared.links.all
    }

    /// The SSH login used to pair a server when the person has not set one: this Mac's user at the server's
    /// endpoint host.
    func defaultLogin(_ r: LinkStatus) -> String {
        if BoardStore.demo { return "dev@\(r.label.lowercased().replacingOccurrences(of: " ", with: "-")).local" }
        return r.address.map { "\(NSUserName())@\($0)" } ?? ""
    }

    func login(_ r: LinkStatus) -> String {
        let v = Prefs.shared.pairLogins[r.key]?.trimmingCharacters(in: .whitespaces) ?? ""
        return v.isEmpty ? defaultLogin(r) : v
    }

    private func runner() -> PairingRunner? {
        OrcaCLI.resolve(override: Prefs.shared.cliPath).map { PairingRunner(cli: CliRunner(command: $0, limit: 2)) }
    }

    func pair(_ key: String) async {
        guard !busy.contains(key), let r = rows.first(where: { $0.key == key }) else { return }
        busy.insert(key)
        notes[key] = nil
        defer { busy.remove(key); reload() }
        if BoardStore.demo {
            try? await Task.sleep(for: .milliseconds(700))
            Self.demoPaired.insert(key)
            notes[key] = Note(text: L("Paired: this Mac is device %@ on %@.", "3f9c21ab", r.label), tone: .success)
            return
        }
        guard let run = runner() else { notes[key] = Note(text: L("Orca CLI not found"), tone: .danger); return }
        do {
            let out = try await BoardStore.shared.links.pair(key, runner: run, sshLogin: r.isLocal ? nil : login(r))
            let device = String((out.deviceId ?? "-").prefix(8))
            let how: String
            switch out.route {
            case .ssh(let l): how = L("Paired over SSH as %@: this Mac is device %@ on %@.", l, device, out.label)
            default: how = L("Paired: this Mac is device %@ on %@.", device, out.label)
            }
            notes[key] = Note(text: how, tone: .success)
            BoardLog.note("paired \(out.label) (device \(device))")
        } catch {
            notes[key] = Note(text: L("Could not pair %@: %@", r.label, PairingRunner.scrub(String(describing: error))), tone: .danger)
        }
    }

    func unpair(_ key: String) async {
        guard !busy.contains(key), let r = rows.first(where: { $0.key == key }) else { return }
        busy.insert(key)
        notes[key] = nil
        defer { busy.remove(key); reload() }
        if BoardStore.demo {
            try? await Task.sleep(for: .milliseconds(500))
            Self.demoPaired.remove(key)
            return
        }
        guard let run = runner() else { notes[key] = Note(text: L("Orca CLI not found"), tone: .danger); return }
        let out = await BoardStore.shared.links.unpair(key, runner: run, sshLogin: r.isLocal ? nil : login(r))
        let device = String((out.deviceId ?? "-").prefix(8))
        if let e = out.revokeError {
            notes[key] = Note(text: L("Unpaired here, but %@ still lists device %@ (%@). Revoke it there with orca pair revoke.", r.label, device, PairingRunner.scrub(e)), tone: .warning)
        } else {
            notes[key] = Note(text: L("Unpaired: device %@ revoked on %@. The board reads it through the CLI.", device, r.label), tone: .info)
        }
        BoardLog.note("unpaired \(r.label) (device \(device))")
        await BoardStore.shared.refresh(only: [r.label])
    }

    func pairAll() async {
        for r in rows where !r.paired { await pair(r.key) }
    }

    // MARK: Demo (screenshots)

    static var demoPaired: Set<String> = ["local", "env-1"]
    static var demoRows: [LinkStatus] {
        [("local", LOCAL_HOST), ("env-1", "Build server"), ("env-2", "Home server")].map { k, l -> LinkStatus in
            var r = LinkStatus(key: k, label: l, address: k == "local" ? "127.0.0.1" : "\(l.lowercased().replacingOccurrences(of: " ", with: "-")).local",
                               phase: demoPaired.contains(k) ? .connected : .unpaired)
            r.suggestions = demoPaired.contains(k)
            return r
        }
    }
}

// MARK: State text

extension LinkStatus {
    var stateText: String {
        switch phase {
        case .unpaired: return L("CLI only: not paired")
        case .stopped: return L("CLI only")
        case .connecting(let a): return a > 1 ? L("Paired · reconnecting · CLI meanwhile") : L("Paired · connecting…")
        case .connected:
            if unsupported { return L("Paired · this host lacks a read the board needs · CLI") }
            return push ? L("Paired · connected · live updates") : L("Paired · connected · polling")
        case .waiting(_, let ms, let why): return L("Paired · reconnecting in %@ (%@) · CLI meanwhile", ageText(Int64(ms)), why)
        case .refused(let why, _): return L("Paired · refused (%@) · CLI meanwhile. Pair again.", why)
        }
    }

    var icon: PhosphorIcon {
        switch phase {
        case .connected: return unsupported ? .linkBreak : .plugsConnected
        case .unpaired, .stopped: return .plug
        default: return .linkBreak
        }
    }

    var tint: Color {
        switch phase {
        case .connected: return unsupported ? Theme.tint(.waiting) : Theme.passing
        case .unpaired, .stopped: return Theme.mutedForeground
        case .connecting(let a): return a > 1 ? Theme.tint(.waiting) : Theme.mutedForeground
        default: return Theme.tint(.waiting)
        }
    }
}

// MARK: Settings › Connection

struct ConnectionScreen: View {
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var model = ConnectionsModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("%d of %d machines on OrcaLink", model.linkedCount, model.rows.count)).font(Theme.Fonts.bodyMedium)
                        Text(L("A paired machine streams its agents' changes to the board over Orca's pairing protocol, end-to-end encrypted. The others are read with the Orca CLI, as before. If a connection drops, the board reads that machine through the CLI until it is back."))
                            .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if model.unpairedCount > 0 {
                        KitButton(title: L("Pair all"), icon: .plugsConnected, primary: true, busy: !model.busy.isEmpty) {
                            Task { await model.pairAll() }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
            }
            SuggestionsCard()
            Eyebrow(L("Machines"))
            SettingsCard {
                ForEach(Array(model.rows.enumerated()), id: \.element.key) { i, r in
                    if i > 0 { Hairline() }
                    ConnectionRow(row: r)
                }
            }
            Text(L("Pairing runs orca pair on the machine (in an SSH shell for a paired server) and keeps this Mac's device credential in the Keychain only. Unpair revokes the device on the machine and deletes the credential. Opening agents, replies and closing worktrees still go through the CLI."))
                .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { model.reload() }
    }
}

/// Settings › Connection: the "Suggested replies" switch, what it costs, and which machines can give suggestions.
struct SuggestionsCard: View {
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var model = ConnectionsModel.shared

    var body: some View {
        SettingsCard {
            SettingRow(title: L("Suggested replies"), help: L("Shows Orca's own suggested next reply on chat cards and in the reply field (Tab accepts it; nothing is sent until you press Send). To get it, the board becomes a reader of the chats it watches: working chats, and chats that need you or finished unread, at most 12, only while the board or the quick switcher shows. Each turn that ends while the board reads a chat costs one small model request on that chat's model (Claude: a cache-warm request; Codex: a low-effort sample). Off by default.")) {
                Toggle("", isOn: $prefs.suggestedReplies).labelsHidden().toggleStyle(.switch)
            }
            Hairline()
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PhosphorIcon.plugsConnected.image(14).foregroundStyle(Theme.mutedForeground)
                Text(supportText).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
    }

    /// One line: which machines give suggestions now, and which don't.
    private var supportText: String {
        let yes = model.rows.filter(\.suggestionsReady).map(\.label)
        let no = model.rows.filter { !$0.suggestionsReady }.map(\.label)
        if model.rows.isEmpty { return L("No machines yet.") }
        if no.isEmpty { return L("Suggestions come from: %@.", yes.joined(separator: ", ")) }
        if yes.isEmpty { return L("No machine gives suggestions now: they need a machine on OrcaLink that offers them (%@).", no.joined(separator: ", ")) }
        return L("Suggestions come from: %@. Not from: %@ (not on OrcaLink, or its Orca doesn't offer them).", yes.joined(separator: ", "), no.joined(separator: ", "))
    }
}

struct ConnectionRow: View {
    let row: LinkStatus
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var model = ConnectionsModel.shared

    var body: some View {
        let busy = model.busy.contains(row.key)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                row.icon.image(20).foregroundStyle(row.tint).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.isLocal ? L("%@ (this Mac)", row.label) : row.label).font(Theme.Fonts.bodyMedium)
                    Text(row.stateText).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                if row.paired {
                    KitButton(title: L("Unpair"), icon: .linkBreak, primary: false, busy: busy) { Task { await model.unpair(row.key) } }
                } else {
                    KitButton(title: L("Pair"), icon: .plugsConnected, primary: true, busy: busy) { Task { await model.pair(row.key) } }
                }
            }
            if !row.isLocal {
                HStack(spacing: 10) {
                    Text(L("SSH login")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).frame(width: 96, alignment: .leading)
                    TextField("", text: Binding(get: { prefs.pairLogins[row.key] ?? "" }, set: { prefs.pairLogins[row.key] = $0 }),
                              prompt: Text(model.defaultLogin(row)))
                        .textFieldStyle(.roundedBorder).font(Theme.Fonts.meta).frame(maxWidth: 260)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 36)
                .help(L("Pair and Unpair run orca pair in an SSH shell on this server (key-based SSH, no password prompt). Empty uses this Mac's user at the server's address."))
            }
            if let n = model.notes[row.key] {
                Text(n.text).font(Theme.Fonts.meta).foregroundStyle(noteColor(n.tone))
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 36)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private func noteColor(_ t: Toast.Tone) -> Color {
        switch t {
        case .success: Theme.passing
        case .warning: Theme.tint(.waiting)
        case .danger: Theme.failed
        case .info: Theme.mutedForeground
        }
    }
}

/// A compact button in the kit's two styles: filled primary, or an outlined secondary.
struct KitButton: View {
    let title: String
    let icon: PhosphorIcon
    var primary = true
    var busy = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.mini).tint(primary ? Theme.primaryForeground : Theme.foreground) }
                else { icon.image(14) }
                Text(title).font(Theme.Fonts.metaMedium)
            }
            .foregroundStyle(primary ? Theme.primaryForeground : Theme.foreground)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(primary ? Theme.primary.opacity(hover ? 0.88 : 1) : (hover ? Theme.muted : Theme.card)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(primary ? Color.clear : Theme.input, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(busy).onHover { hover = $0 }
        .fixedSize()
    }
}
