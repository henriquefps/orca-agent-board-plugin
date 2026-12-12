import SwiftUI
import AgentBoardCore

// The Runs view: one section per orchestration Run (its objective, hosts, age and task counts), with the
// coordinator's chat first and then one card per task and its worker.

/// The icon of a Run item: the board's status icons, plus a gate, a question and a queued task.
func runItemIcon(_ s: RunItemState) -> PhosphorIcon {
    switch s {
    case .gate: .signpost
    case .question: .question
    case .queued, .blocked: .circleDashed
    case .review: .checkCircle
    default: statusIcon(runItemStatus(s))
    }
}

/// The quiet "Review" mark: a worker finished and its pull request waits for the person. Link blue, never the
/// needs-you orange.
struct ReviewTag: View {
    @Environment(\.zoom) private var z
    var count: Int?
    var body: some View {
        HStack(spacing: 4 * z) {
            PhosphorIcon.eye.image(14)
            Text(count.map { L("%d to review", $0) } ?? L("Review")).font(Theme.Fonts.metaMedium)
        }
        .foregroundStyle(Theme.unread).lineLimit(1).fixedSize()
        .help(L("Finished with an open pull request: waiting for you to review or merge it"))
    }
}

struct RunSection: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let group: RunGroup
    @State private var hover = false

    private var stop: NavStop { .group(group.key) }

    private func countsRow(hosts: Bool) -> some View {
        HStack(spacing: 8 * z) {
            if hosts { ForEach(group.hosts, id: \.self) { HostBadge(host: $0) } }
            HStack(spacing: 6 * z) {
                ForEach(group.counts.shown, id: \.status) { RunCountPair(status: $0.status, count: $0.count) }
            }
            if group.counts.review > 0 { ReviewTag(count: group.counts.review) }
            Spacer(minLength: 4 * z)
            Text(ago(group.lastAt, now: store.now)).font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
        }
    }

    var body: some View {
        let closed = prefs.closedGroups.contains(group.key)
        let selected = store.selection == stop
        VStack(alignment: .leading, spacing: 10 * z) {
            HStack(alignment: .top, spacing: 8 * z) {
                (closed ? PhosphorIcon.caretRight : PhosphorIcon.caretDown).image(14).foregroundStyle(Theme.mutedForeground)
                    .frame(width: 14 * z, height: 20 * z)
                VStack(alignment: .leading, spacing: 4 * z) {
                    Text(group.run.run.objective.isEmpty ? group.run.run.id : group.run.run.objective)
                        .font(Theme.Fonts.headline).foregroundStyle(Theme.foreground)
                        .lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    ViewThatFits(in: .horizontal) {
                        countsRow(hosts: true)
                        countsRow(hosts: false)
                    }
                }
            }
            .padding(.horizontal, 4 * z).padding(.vertical, 6 * z)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover || selected ? Theme.muted : Color.clear))
            .modifier(SelectionRing(selected: selected, radius: 8))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture {
                store.selection = stop
                withAnimation(.easeInOut(duration: 0.2)) {
                    if closed { prefs.closedGroups.remove(group.key) } else { prefs.closedGroups.insert(group.key) }
                }
            }
            .contextMenu {
                Button(L("Copy Run id")) { store.copy(group.run.run.id, what: group.run.run.id) }
            }
            .help(group.run.run.objective)
            .id(stop.id)
            if !closed {
                VStack(alignment: .leading, spacing: 10 * z) {
                    if let c = group.coordinator {
                        Eyebrow(L("Coordinator")).padding(.leading, 4 * z).padding(.top, 2 * z)
                        AgentCard(agent: c.agent, ws: c.ws, allAgents: c.ws.agents)
                    }
                    if !group.items.isEmpty {
                        let expanded = store.expandedRuns.contains(group.key)
                        let shown = runShownItems(group, expanded: expanded, searching: store.searching)
                        Eyebrow(L(group.items.count == 1 ? "%d task" : "%d tasks", group.items.count)).padding(.leading, 4 * z).padding(.top, 2 * z)
                        ForEach(shown.shown) { RunItemCard(item: $0) }
                        if shown.hidden > 0 {
                            ShowMoreButton(text: expanded ? L("Show less") : L("Show %d more", shown.hidden), expanded: expanded) {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    if expanded { store.expandedRuns.remove(group.key) } else { store.expandedRuns.insert(group.key) }
                                }
                            }
                        }
                    } else if group.coordinator == nil {
                        Text(L("No tasks yet.")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).padding(.leading, 6 * z)
                    }
                }
                .padding(.leading, 22 * z)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.bottom, 8 * z)
        .clipped()
    }
}

/// "2 Runs · 8 tasks", with singulars.
func runsCountText(_ runs: Int, _ tasks: Int) -> String {
    L(runs == 1 ? "%d Run" : "%d Runs", runs) + " · " + L(tasks == 1 ? "%d task" : "%d tasks", tasks)
}

/// "2 [icon]" in a Run header: tasks in one state. Waiting (a gate, a question or a prompt) has an hourglass, not the
/// needs-you hand: only a worker's own prompt is "needs you".
struct RunCountPair: View {
    @Environment(\.zoom) private var z
    let status: CardStatus
    let count: Int
    private var label: String {
        switch status {
        case .working: L("%d running", count)
        case .waiting: L("%d waiting (gate, question or a prompt)", count)
        case .failed: L("%d failed", count)
        case .unread: L("%d unread", count)
        case .done: L("%d finished", count)
        }
    }
    var body: some View {
        HStack(spacing: 3 * z) {
            Text("\(count)").font(Theme.Fonts.metaMedium)
            (status == .waiting ? PhosphorIcon.hourglassMedium : statusIcon(status)).image(14)
        }
        .foregroundStyle(Theme.tint(status)).lineLimit(1).fixedSize()
        .help(label).accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}

/// One task of a Run and its worker: the task title, where the worker runs, its state, its agent and model, its PR.
struct RunItemCard: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let item: RunItem
    @State private var hover = false
    private static let indent: CGFloat = 30

    var body: some View {
        let status = runItemStatus(item.state)
        let tint = item.state == .queued || item.state == .blocked ? Theme.mutedForeground : Theme.tint(status)
        let strong = [.needsYou, .gate, .question, .failed, .running, .review].contains(item.state)
        let stop: NavStop? = item.agent.flatMap { a in item.ws.map { NavStop.card(agent: a.id, ws: $0.id) } }
        let selected = stop != nil && store.selection == stop
        let snap = store.snapshot

        VStack(alignment: .leading, spacing: 6 * z) {
            HStack(alignment: .top, spacing: 10 * z) {
                Group {
                    if item.state == .running { SpinningIcon(icon: .circleNotch, size: 16, color: tint) } else { runItemIcon(item.state).image(16) }
                }
                .foregroundStyle(tint).frame(width: 20 * z, height: 20 * z)
                Text(item.title).font(strong ? Theme.Fonts.cardTitle : Theme.Fonts.cardTitleCalm)
                    .foregroundStyle([.done, .queued, .blocked].contains(item.state) ? Theme.mutedForeground : Theme.foreground)
                    .lineLimit(2).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(ago(item.at, now: store.now)).font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground).frame(height: 20 * z)
            }
            VStack(alignment: .leading, spacing: 4 * z) {
                if let note = note {
                    Text(note).font(Theme.Fonts.reply).foregroundStyle(Theme.mutedForeground).lineSpacing(3 * z)
                        .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                }
                if let w = item.ws {
                    HStack(spacing: 8 * z) {
                        Text("\(snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo) / \(w.name)")
                            .font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground)
                            .lineLimit(1).truncationMode(.middle).layoutPriority(0)
                        HostBadge(host: w.host, stale: w.staleSince != nil).layoutPriority(1)
                        if !w.prs.isEmpty { PrBadges(prs: w.prs).layoutPriority(1) }
                    }
                } else if let d = item.dispatch, d.host != LOCAL_HOST || d.workspaceId != nil {
                    HStack(spacing: 8 * z) {
                        Text(L("workspace not on the board")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        HostBadge(host: d.host)
                    }
                }
                FlowRow(spacing: 10 * z) {
                    StateText(text: item.label, color: tint)
                    if let m = agentModelLabel(item.dispatch, agent: item.agent) {
                        Text(m).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                    }
                    if item.state == .review { ReviewTag() }
                }
            }
            .padding(.leading, Self.indent * z)
        }
        .padding(.horizontal, 16 * z).padding(.vertical, 14 * z)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(hover || selected ? Theme.cardHover : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
        .modifier(SelectionRing(selected: selected, radius: Theme.Radius.card))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .onHover { hover = $0 }
        .onTapGesture {
            if let stop { store.selection = stop }
            Task { await store.open(item) }
        }
        .contextMenu { menu }
        .help(item.ws.flatMap { w in w.staleSince.map { staleTooltip(host: w.host, since: $0) } }
              ?? (item.ws == nil ? L("Task %@", item.task.id) : L("Open the worker's chat in Orca")))
        .opacity(item.ws?.staleSince != nil ? 0.7 : 1)
        .animation(.easeOut(duration: 0.12), value: hover)
        .modifier(StopId(stop: stop))
    }

    /// The line under the title: the gate's or the question's text, else the worker's last reply, else its report.
    private var note: String? {
        if let g = item.gate, !g.question.isEmpty { return g.question }
        if let q = item.question, !q.text.isEmpty { return q.text }
        if prefs.hidden.contains(.reply) { return nil }
        return item.agent?.last ?? item.task.subject
    }

    @ViewBuilder private var menu: some View {
        if let a = item.agent, let ref = orcaSessionRef(a) { Button(L("Copy Orca session id")) { store.copy(ref, what: ref) } }
        Button(L("Copy task id")) { store.copy(item.task.id, what: item.task.id) }
        if let d = item.dispatch { Button(L("Copy dispatch id")) { store.copy(d.id, what: d.id) } }
        if let w = item.ws, canCopyPath(w) { Button(L("Copy workspace path")) { store.copy(w.path, what: L("workspace path")) } }
    }
}

/// The state text in a given colour (a Run item's state can be a gate or a question, which have no card status).
struct StateText: View {
    let text: String
    let color: Color
    var body: some View { Text(text).font(Theme.Fonts.metaMedium).foregroundStyle(color).lineLimit(1) }
}

/// The scroll id and realized-ids bookkeeping of a stop, when the card has one.
struct StopId: ViewModifier {
    let stop: NavStop?
    func body(content: Content) -> some View {
        if let stop {
            content.id(stop.id)
        } else {
            content
        }
    }
}

/// "Show 3 older Runs" / "Hide older Runs" at the end of the Runs view.
struct ShowOlderRow: View {
    @EnvironmentObject var store: BoardStore
    let older: Int
    var body: some View {
        if store.showOlderRuns {
            ShowMoreButton(text: L("Hide older Runs"), expanded: true) { store.showOlderRuns = false }
        } else if older > 0 {
            ShowMoreButton(text: L(older == 1 ? "Show %d older Run" : "Show %d older Runs", older), expanded: false) { store.showOlderRuns = true }
        }
    }
}
