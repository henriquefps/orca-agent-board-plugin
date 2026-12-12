import SwiftUI
import AgentBoardCore

/// The confirmation for "Close merged worktrees": every eligible worktree with a checkbox (all checked), the ones
/// that can't be verified (unchecked, disabled, with the reason), then progress and a summary. Nothing is removed
/// before "Close" is pressed, and only the checked rows are sent.
struct CloseMergedSheet: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @Environment(\.dismiss) private var dismiss
    let request: CloseSheetRequest
    @State private var selected: Set<String>

    init(request: CloseSheetRequest) {
        self.request = request
        _selected = State(initialValue: Set(request.rows.filter(\.eligible).map(\.id)))
    }

    private var eligible: [CloseRow] { request.rows.filter(\.eligible) }
    private var blocked: [CloseRow] { request.rows.filter { !$0.eligible } }
    private var run: ClosingRun? { store.closing }
    private var started: Bool { run != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16 * z) {
            VStack(alignment: .leading, spacing: 6 * z) {
                Text(request.single ? L("Close worktree") : L("Close merged worktrees")).font(Theme.Fonts.inter(16, .semibold))
                Text(L("Every linked pull request is merged and there are no uncommitted changes. Closing runs orca worktree rm --force on the worktree's host; its local branch stays."))
                    .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14 * z) {
                    if !eligible.isEmpty {
                        VStack(alignment: .leading, spacing: 6 * z) {
                            Eyebrow(L("Ready to close · %d", eligible.count))
                            ForEach(eligible) { row($0) }
                        }
                    }
                    if !blocked.isEmpty {
                        VStack(alignment: .leading, spacing: 6 * z) {
                            Eyebrow(L("Can't verify · %d", blocked.count))
                            ForEach(blocked) { row($0) }
                        }
                    }
                }
                .padding(.vertical, 2 * z)
            }
            .frame(maxHeight: 440)
            .fixedSize(horizontal: false, vertical: request.rows.count < 8)
            Hairline()
            footer
        }
        .padding(22 * z)
        .frame(width: 520)
        .background(Theme.background)
        .interactiveDismissDisabled(started && run?.finished != true)
    }

    @ViewBuilder private func row(_ r: CloseRow) -> some View {
        let snap = store.snapshot
        let on = Binding(get: { r.eligible && selected.contains(r.id) },
                         set: { v in if v { selected.insert(r.id) } else { selected.remove(r.id) } })
        HStack(alignment: .top, spacing: 10 * z) {
            Toggle("", isOn: on).toggleStyle(.checkbox).labelsHidden()
                .disabled(!r.eligible || started)
            VStack(alignment: .leading, spacing: 3 * z) {
                HStack(spacing: 8 * z) {
                    Text("\(snap.projects[r.ws.project].flatMap { $0.isEmpty ? nil : $0 } ?? r.ws.repo) / \(r.ws.name)")
                        .font(Theme.Fonts.mono(12)).foregroundStyle(r.eligible ? Theme.foreground : Theme.mutedForeground)
                        .lineLimit(1).truncationMode(.middle)
                    HostBadge(host: r.ws.host)
                    Spacer(minLength: 4 * z)
                    Text(r.prNumbers.map { "#\($0)" }.joined(separator: " ")).font(Theme.Fonts.mono(12))
                        .foregroundStyle(Theme.merged).lineLimit(1).fixedSize()
                    outcomeIcon(r.id).frame(width: 16 * z)
                }
                if let why = r.blocker {
                    Text(why).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                }
                if let o = run?.outcomes[r.id] {
                    switch o {
                    case .closed: EmptyView()
                    case .skipped(let why): Text(L("Skipped: %@", why)).font(Theme.Fonts.meta).foregroundStyle(Theme.waiting)
                    case .failed(let why): Text(why).font(Theme.Fonts.meta).foregroundStyle(Theme.failed).lineLimit(3)
                    }
                }
            }
        }
        .padding(.horizontal, 12 * z).padding(.vertical, 9 * z)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
        .opacity(r.eligible ? 1 : 0.75)
    }

    @ViewBuilder private func outcomeIcon(_ id: String) -> some View {
        if run?.current == id {
            ProgressView().controlSize(.small).scaleEffect(0.7)
        } else if let o = run?.outcomes[id] {
            switch o {
            case .closed: PhosphorIcon.checkCircle.image(16).foregroundStyle(Theme.passing)
            case .skipped: PhosphorIcon.warningCircle.image(16).foregroundStyle(Theme.waiting)
            case .failed: PhosphorIcon.xCircle.image(16).foregroundStyle(Theme.failed)
            }
        } else {
            Color.clear.frame(width: 16 * z, height: 16 * z)
        }
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: 10 * z) {
            if let run, run.finished {
                Text(run.summary).font(Theme.Fonts.bodyMedium)
                Spacer()
                Button(L("Done")) { store.closeSheet = nil; dismiss() }.keyboardShortcut(.defaultAction)
            } else if let run {
                ProgressView().controlSize(.small)
                Text(progressText(run)).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                Spacer()
            } else {
                Text(L("%d of %d selected", selected.count, eligible.count)).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                Spacer()
                Button(L("Cancel")) { store.closeSheet = nil; dismiss() }.keyboardShortcut(.cancelAction)
                Button(L(selected.count == 1 ? "Close %d worktree" : "Close %d worktrees", selected.count)) {
                    // Only the checked, eligible rows of this sheet, in the order shown.
                    let ids = eligible.map(\.id).filter { selected.contains($0) }
                    Task { await store.closeConfirmed(ids) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty)
            }
        }
        .font(Theme.Fonts.body)
    }

    private func progressText(_ run: ClosingRun) -> String {
        if let id = run.current, let r = request.rows.first(where: { $0.id == id }) {
            return L("Closing %@ (%d of %d)…", r.ws.name, run.outcomes.count + 1, run.ids.count)
        }
        return L("Checking again for uncommitted changes…")
    }
}
