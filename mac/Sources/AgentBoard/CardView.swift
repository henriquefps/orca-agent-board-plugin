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

    var body: some View {
        let snap = store.snapshot, f = store.fam, w = self.w
        let st = cardStatus(agent, w)
        let emphasis = cardEmphasis(f, agent, w)
        let loud = emphasis == .waiting
        let title = agent.title ?? agent.prompt ?? "(untitled)"
        let bold = st.status == .waiting || st.status == .unread || loud

        HStack(alignment: .top, spacing: 0) {
            RoundedRectangle(cornerRadius: 2).fill(emphasis == .done ? .clear : Theme.tint(emphasis)).frame(width: 3)
                .padding(.vertical, 8)
            VStack(alignment: .leading, spacing: 0) {
                if shows(.project) || shows(.host) {
                    HStack(spacing: 6) {
                        if shows(.project) { Tag(text: w.floating ? "Floating workspace" : "\(snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo)/\(w.name)", color: hex(0xcfcfcf), border: hex(0x3a3a3a)) }
                        if shows(.host) { HostBadge(host: w.host, hosts: snap.hosts) }
                    }.padding(.bottom, 5)
                }
                if shows(.parent), let p = parentRef(snap, f, w) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.branch").font(.system(size: 10))
                        Text(parentLineText(p)).lineLimit(1).truncationMode(.tail)
                    }
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted).padding(.bottom, 5)
                }
                HStack(spacing: 7) {
                    StatusIcon(status: st.status)
                    Text(title).font(.system(size: 13, weight: bold ? .semibold : (st.status == .done ? .regular : .medium)))
                        .foregroundStyle(bold ? .white : (st.status == .done ? hex(0xcfcfcf) : Theme.text)).lineLimit(1)
                    Spacer(minLength: 4)
                    CardMenu(agent: agent, ws: w)
                }
                if shows(.reply), let m = message {
                    (Text(m.label).foregroundColor(hex(0xbdbdbd)).fontWeight(.medium) + Text(" " + m.text))
                        .font(.system(size: 13)).foregroundStyle(st.status == .done ? hex(0x858585) : Theme.muted)
                        .lineLimit(2).padding(.top, 3).frame(maxWidth: .infinity, alignment: .leading)
                }
                meta(st: st, snap: snap, f: f, w: w)
            }
            .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 8)
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(loud ? (st.status == .waiting ? hex(0x2a1f17) : hex(0x241f16)) : (hover ? Theme.hover : .clear)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(loud ? (st.status == .waiting ? hex(0x4a3322) : hex(0x5a4a26)) : (hover ? Theme.line : .clear), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onHover { hover = $0 }
        .onTapGesture { Task { await store.open(agent, in: ws) } }
        .help("Open in Orca")
        .animation(.easeOut(duration: 0.12), value: hover)
    }

    private var message: (label: String, text: String)? {
        if let l = agent.last { return ("Agent:", l) }
        if let p = agent.prompt { return ("You:", p) }
        return nil
    }

    @ViewBuilder private func meta(st: (status: CardStatus, label: String), snap: BoardSnapshot, f: Family, w: BoardWorkspace) -> some View {
        let sum = childSummary(f, w)
        let tail: [String] = [
            shows(.agent) ? (agent.agent ?? "agent") : nil,
            shows(.time) ? ago(agent.updatedAt, now: store.now) : nil,
            shows(.subagents) && agent.subagents > 0 ? "\(agent.subagents) subagent\(agent.subagents > 1 ? "s" : "")" : nil,
            shows(.terminal) && agent.kind == .terminal ? "terminal" : nil,
        ].compactMap { $0 }
        let showChildren = shows(.children) && isLatest(agent, w) && sum.count > 0
        if shows(.status) || showChildren || !tail.isEmpty {
            FlowRow(spacing: 6) {
                if shows(.status) { StatusBadge(status: st.status, text: st.label) }
                if showChildren {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.triangle.branch").font(.system(size: 9.5))
                        Text("\(sum.count) \(sum.count > 1 ? "children" : "child")").font(.system(size: 11))
                    }
                    .foregroundStyle(Theme.muted).padding(.horizontal, 6)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(sum.waiting > 0 ? hex(0x5a4a26) : Theme.line, lineWidth: 1))
                    .help("\(sum.count) child workspaces: \(sum.working) running, \(sum.waiting) waiting, \(sum.failed) failed, \(sum.unread) unread")
                    if sum.waiting > 0 { StatusBadge(status: .waiting, text: "\(sum.waiting) \(sum.waiting > 1 ? "children need" : "child needs") you", symbol: "hand.raised.fill") }
                    if sum.failed > 0 { StatusBadge(status: .failed, text: "\(sum.failed) failed", symbol: "exclamationmark.circle") }
                    if sum.working > 0 { StatusBadge(status: .working, text: "\(sum.working) running", symbol: "circle.dashed") }
                    if sum.unread > 0 { StatusBadge(status: .unread, text: "\(sum.unread)", symbol: "bell.fill") }
                }
                if !tail.isEmpty { Text(tail.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(Theme.faint) }
            }.padding(.top, 5)
        }
    }

    private func hex(_ v: UInt32) -> Color { Theme.hex(v) }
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
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold))
                .foregroundStyle(hover ? Theme.text : Theme.faint)
                .frame(width: 24, height: 20)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Theme.hover : .clear))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .help("Actions")
    }
}

/// Wraps its children onto new lines, like a CSS flex-wrap row.
struct FlowRow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? 400, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in arrange(bounds.width, subviews).origins.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (origins: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        var out: [CGPoint] = []
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > width { x = 0; y += rowH + 4; rowH = 0 }
            out.append(CGPoint(x: x, y: y))
            x += sz.width + spacing; rowH = max(rowH, sz.height); maxX = max(maxX, x - spacing)
        }
        return (out, CGSize(width: maxX, height: y + rowH))
    }
}
