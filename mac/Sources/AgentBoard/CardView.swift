import SwiftUI
import AgentBoardCore

struct AgentCard: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let agent: BoardAgent
    let ws: BoardWorkspace
    /// The workspace's own agents, newest first (the card is "latest" when it is first).
    let allAgents: [BoardAgent]
    @State private var hover = false

    private var w: BoardWorkspace { var x = ws; x.agents = allAgents; return x }
    private func shows(_ e: CardElement) -> Bool { !prefs.hidden.contains(e) }
    private static let indent: CGFloat = 30

    var body: some View {
        let snap = store.snapshot, f = store.fam, w = self.w
        let st = cardStatus(agent, w)
        let title = agent.title ?? agent.prompt ?? "(untitled)"
        let strong = st.status == .waiting || st.status == .unread || st.status == .failed

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                StatusIcon(status: st.status)
                Text(title).font(strong || st.status == .working ? Theme.Fonts.cardTitle : Theme.Fonts.cardTitleCalm)
                    .foregroundStyle(st.status == .done ? Theme.mutedForeground : Theme.foreground).lineLimit(1)
                Spacer(minLength: 6)
                if shows(.time) { Text(ago(agent.updatedAt, now: store.now)).font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground) }
                CardMenu(agent: agent, ws: w)
            }
            if shows(.reply), let m = message {
                Text(m).font(Theme.Fonts.reply).foregroundStyle(Theme.mutedForeground).lineSpacing(3)
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, Self.indent)
            }
            meta(st: st, snap: snap, f: f, w: w).padding(.leading, Self.indent)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(hover ? Theme.cardHover : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .onHover { hover = $0 }
        .onTapGesture { Task { await store.open(agent, in: ws) } }
        .help("Open in Orca")
        .animation(.easeOut(duration: 0.12), value: hover)
    }

    private var message: String? { agent.last ?? agent.prompt }

    @ViewBuilder private func meta(st: (status: CardStatus, label: String), snap: BoardSnapshot, f: Family, w: BoardWorkspace) -> some View {
        let sum = childSummary(f, w)
        let showChildren = shows(.children) && isLatest(agent, w) && sum.count > 0
        let tail: [String] = [
            shows(.agent) ? (agent.agent ?? "agent") : nil,
            shows(.subagents) && agent.subagents > 0 ? "\(agent.subagents) subagent\(agent.subagents > 1 ? "s" : "")" : nil,
            shows(.terminal) && agent.kind == .terminal ? "terminal" : nil,
        ].compactMap { $0 }
        let parent = shows(.parent) ? parentRef(snap, f, w) : nil
        let hasRow = shows(.project) || shows(.host) || shows(.status) || showChildren || !tail.isEmpty
        if hasRow || parent != nil {
            VStack(alignment: .leading, spacing: 4) {
                if hasRow {
                    FlowRow(spacing: 10) {
                        if shows(.project) {
                            Text(w.floating ? "Floating workspace" : "\(snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo) / \(w.name)")
                                .font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                        if shows(.host) { HostBadge(host: w.host) }
                        if showChildren { ChildrenSummary(sum: sum) }
                        if shows(.status) { StateLabel(status: st.status, text: st.label) }
                        if !tail.isEmpty { Text(tail.joined(separator: " · ")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground) }
                    }
                }
                if let p = parent {
                    HStack(spacing: 5) {
                        PhosphorIcon.gitBranch.image(14)
                        Text(parentLineText(p)).lineLimit(1).truncationMode(.tail)
                    }.font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                }
            }
        }
    }
}

/// "3 children · 1 needs you": a child that needs the person shows here, in the status colour, and nowhere else.
struct ChildrenSummary: View {
    let sum: ChildSummary
    var body: some View {
        let parts: [(CardStatus, String)] = [
            sum.waiting > 0 ? (.waiting, "\(sum.waiting) need\(sum.waiting > 1 ? "" : "s") you") : nil,
            sum.failed > 0 ? (.failed, "\(sum.failed) failed") : nil,
            sum.working > 0 ? (.working, "\(sum.working) running") : nil,
            sum.unread > 0 ? (.unread, "\(sum.unread) unread") : nil,
        ].compactMap { $0 }
        HStack(spacing: 5) {
            PhosphorIcon.gitBranch.image(14).foregroundStyle(Theme.mutedForeground)
            Text("\(sum.count) \(sum.count > 1 ? "children" : "child")").font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
            ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                Text("· \(p.1)").font(Theme.Fonts.metaMedium).foregroundStyle(Theme.tint(p.0))
            }
        }
        .lineLimit(1)
        .help("\(sum.count) child workspaces: \(sum.working) running, \(sum.waiting) waiting, \(sum.failed) failed, \(sum.unread) unread")
    }
}

/// The ⋯ menu: copy the Orca session id, mark the workspace read, copy its path.
struct CardMenu: View {
    @EnvironmentObject var store: BoardStore
    let agent: BoardAgent
    let ws: BoardWorkspace
    @State private var hover = false

    var body: some View {
        let ref = orcaSessionRef(agent)
        Menu {
            Button("Copy Orca session id") { if let ref { store.copy(ref, what: ref) } }
                .disabled(ref == nil)
            if canMarkRead(agent, ws) {
                Button("Mark workspace as read") { Task { await store.markRead(ws) } }
            }
            if canCopyPath(ws) { Button("Copy workspace path") { store.copy(ws.path, what: "workspace path") } }
            if ref == nil { Text(NO_ORCA_SESSION) }
        } label: {
            PhosphorIcon.dotsThree.image(18)
                .foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
                .frame(width: 28, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Theme.muted : Color.clear))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .help("Actions")
    }
}

/// Wraps its children onto new lines, like a CSS flex-wrap row.
struct FlowRow: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? 400, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in arrange(bounds.width, subviews).origins.enumerated() {
            let w = min(subviews[i].sizeThatFits(.unspecified).width, bounds.width)
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(width: w, height: nil))
        }
    }
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (origins: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        var out: [CGPoint] = []
        for s in subviews {
            var sz = s.sizeThatFits(.unspecified)
            if sz.width > width { sz.width = width }
            if x > 0 && x + sz.width > width { x = 0; y += rowH + lineSpacing; rowH = 0 }
            out.append(CGPoint(x: x, y: y))
            x += sz.width + spacing; rowH = max(rowH, sz.height); maxX = max(maxX, x - spacing)
        }
        return (out, CGSize(width: maxX, height: y + rowH))
    }
}
