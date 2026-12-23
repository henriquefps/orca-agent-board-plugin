import SwiftUI
import AgentBoardCore

/// Where a card is drawn: the grouped views already show the project, the workspace and the parent in their headers.
enum CardContext { case list, grouped }
private struct CardContextKey: EnvironmentKey { static let defaultValue = CardContext.list }
extension EnvironmentValues { var cardContext: CardContext { get { self[CardContextKey.self] } set { self[CardContextKey.self] = newValue } } }

struct AgentCard: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    @Environment(\.cardContext) private var context
    let agent: BoardAgent
    let ws: BoardWorkspace
    /// The workspace's own agents, newest first (the card is "latest" when it is first).
    let allAgents: [BoardAgent]
    @State private var hover = false

    private var w: BoardWorkspace { var x = ws; x.agents = allAgents; return x }
    private static let indent: CGFloat = 30

    var body: some View {
        let w = self.w
        // What the card shows (Core's `cardModel`); here only how it looks.
        let m = cardModel(agent, w, store.snapshot, store.fam, hidden: prefs.hidden, grouped: context == .grouped,
                          title: store.cardTitle(agent), now: store.now)
        let st = (status: m.status, label: m.statusLabel)
        let strong = m.strong
        let stop = NavStop.card(agent: agent.id, ws: ws.id)
        let selected = store.selection == stop

        VStack(alignment: .leading, spacing: 6 * z) {
            HStack(alignment: .top, spacing: 10 * z) {
                StatusIcon(status: st.status)
                HStack(alignment: .top, spacing: 6 * z) {
                    if m.homeChat {
                        PhosphorIcon.house.image(14).foregroundStyle(Theme.mutedForeground).frame(height: 20 * z)
                            .help(L("Home Chat")).accessibilityLabel(L("Home Chat"))
                    }
                    if m.forked {
                        PhosphorIcon.gitFork.image(14).foregroundStyle(Theme.mutedForeground).frame(height: 20 * z)
                            .help(L("Forked chat")).accessibilityLabel(L("Forked chat"))
                    }
                    if let d = store.renaming, d.agentId == agent.id {
                        RenameField(text: Binding(get: { store.renaming?.text ?? "" }, set: { store.renaming?.text = $0 }),
                                    onSubmit: { store.commitRename() }, onCancel: { store.cancelRename() })
                            .frame(height: Theme.Fonts.cardTitle.lineHeight(z))
                            .padding(.horizontal, 6 * z).padding(.vertical, 1 * z)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.background))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(Theme.primary.opacity(0.6), lineWidth: 1))
                            .help(L("Enter saves, Esc cancels"))
                    } else {
                        Text(m.title).font(strong || st.status == .working ? Theme.Fonts.cardTitle : Theme.Fonts.cardTitleCalm)
                            .foregroundStyle(st.status == .done ? Theme.mutedForeground : Theme.foreground)
                            .lineLimit(2).multilineTextAlignment(.leading)
                            .opacity(store.pendingTitles[agent.id] != nil ? 0.7 : 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let time = m.time { Text(time).font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground).frame(height: 20 * z) }
                NoProfileMark(key: profileMemberKey(ws))
                CardMenu(agent: agent, ws: w).frame(height: 20 * z)
            }
            if let msg = m.message {
                Text(msg).font(Theme.Fonts.reply).foregroundStyle(Theme.mutedForeground).lineSpacing(3 * z)
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, Self.indent * z)
            }
            meta(m, w: w).padding(.leading, Self.indent * z)
            if let s = store.suggestion(for: agent), showsSuggestionLine(agent, w, suggestion: s, replyOpen: store.replies[agent.id] != nil) {
                SuggestionLine(text: s.text) {
                    store.selection = stop
                    store.openReply(agent, prefill: s)
                }
                .padding(.leading, Self.indent * z)
            }
            if store.replies[agent.id] != nil {
                ReplyBox(agent: agent, ws: w).padding(.leading, Self.indent * z).padding(.top, 4 * z)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 16 * z).padding(.vertical, 14 * z)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(hover || selected ? Theme.cardHover : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
        .modifier(SelectionRing(selected: selected, radius: Theme.Radius.card))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .onHover { hover = $0 }
        .onTapGesture { store.selection = stop; Task { await store.open(agent, in: ws) } }
        .contextMenu { CardActions(agent: agent, ws: w) }
        .help(ws.staleSince.map { staleTooltip(host: ws.host, since: $0) } ?? L("Open in Orca"))
        .opacity(ws.staleSince != nil ? 0.7 : 1)
        .animation(.easeOut(duration: 0.12), value: hover)
        .id(stop.id)
    }

    /// Two lines at most: where it is (project / workspace and host), then how it is (state, agent, children).
    /// The parent line only in the flat list, and only if its switch is on.
    @ViewBuilder private func meta(_ m: CardModel, w: BoardWorkspace) -> some View {
        let parent = m.parent, fork = m.fork
        let whereRow = m.whereRow
        let mark = store.replyMark(agent.id)
        let action = store.replies[agent.id] == nil && mark == nil ? replyAffordance(agent, w) : .none
        let quiet = action == .reply || action == .answerInOrca
        let stateRow = m.showStatus || m.children != nil || m.tail != nil || mark != nil || quiet
        if whereRow || stateRow || parent != nil || fork != nil {
            VStack(alignment: .leading, spacing: 4 * z) {
                if whereRow {
                    HStack(spacing: 8 * z) {
                        if let line = m.projectLine {
                            if w.isBot { BotAvatarView(avatar: w.avatar, name: w.bot ?? w.name, size: 16) }
                            Text(line)
                                .font(Theme.Fonts.mono(12)).foregroundStyle(Theme.mutedForeground)
                                .lineLimit(1).truncationMode(.middle).layoutPriority(0)
                        }
                        if m.showHost { HostBadge(host: w.host, stale: ws.staleSince != nil).layoutPriority(1) }
                        if m.showPrs { PrBadges(prs: w.prs).layoutPriority(1) }
                    }
                }
                if stateRow {
                    FlowRow(spacing: 10 * z) {
                        if m.showStatus { StateLabel(status: m.status, text: m.statusLabel) }
                        if let tail = m.tail { Text(tail).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground) }
                        if let sum = m.children { ChildrenSummary(sum: sum) }
                        if let mark { ReplyMarkLabel(mark: mark) }
                        if action == .reply {
                            ReplyAction(icon: .arrowBendUpLeft, title: L("Reply"), help: L("Reply to this chat (Space)")) { store.openReply(agent) }
                        } else if action == .answerInOrca {
                            ReplyAction(icon: .arrowUpRight, title: L("Answer in Orca"),
                                        help: L("The chat waits on a prompt (a question or a permission): answer it in Orca. A typed reply would only queue.")) {
                                store.selection = .card(agent: agent.id, ws: ws.id)
                                Task { await store.open(agent, in: ws) }
                            }
                        }
                    }
                }
                if let p = parent {
                    HStack(spacing: 5 * z) {
                        PhosphorIcon.gitBranch.image(14)
                        if p.parent.isBot {
                            let parts = parentLineParts(p)
                            Text(parts.before).lineLimit(1).fixedSize()
                            BotAvatarView(avatar: p.parent.avatar, name: p.parent.bot ?? p.parent.name, size: 16)
                            Text(parts.label + parts.after).lineLimit(1).truncationMode(.tail)
                        } else {
                            Text(parentLineText(p)).lineLimit(1).truncationMode(.tail)
                        }
                    }.font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                }
                if let fork {
                    HStack(spacing: 5 * z) {
                        PhosphorIcon.gitFork.image(14)
                        Text(forkLineText(fork, now: store.now)).lineLimit(1).truncationMode(.tail)
                    }.font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                }
            }
        }
    }
}

/// "↳ suggestion": Orca's suggested reply, one quiet line in muted italics, truncated, the full text in the tooltip.
struct SuggestionText: View {
    @Environment(\.zoom) private var z
    let text: String
    var color = Theme.mutedForeground
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6 * z) {
            Text(verbatim: "↳").font(Theme.Fonts.reply)
            Text(verbatim: text.replacingOccurrences(of: "\n", with: " ")).italic().font(Theme.Fonts.reply)
                .lineLimit(1).truncationMode(.tail)
        }
        .foregroundStyle(color)
    }
}

/// The card's suggestion line: a click opens the reply field with the text, selected so typing replaces it.
struct SuggestionLine: View {
    let text: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            SuggestionText(text: text, color: hover ? Theme.foreground : Theme.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help(L("Orca's suggested reply: %@. Click to reply with it; you can edit it before sending.", text))
        .accessibilityLabel(L("Suggested reply: %@", text))
        .accessibilityHint(L("Opens the reply field with this text, selected. Nothing is sent until you press Send."))
    }
}

/// "3 children · 1 needs you": a child that needs the person shows here, in the status colour, and nowhere else.
struct ChildrenSummary: View {
    @Environment(\.zoom) private var z
    let sum: ChildSummary
    var body: some View {
        let parts: [(CardStatus, String)] = [
            sum.waiting > 0 ? (.waiting, L(sum.waiting > 1 ? "%d need you" : "%d needs you", sum.waiting)) : nil,
            sum.failed > 0 ? (.failed, L("%d failed", sum.failed)) : nil,
            sum.working > 0 ? (.working, L("%d running", sum.working)) : nil,
            sum.unread > 0 ? (.unread, L("%d unread", sum.unread)) : nil,
        ].compactMap { $0 }
        HStack(spacing: 5 * z) {
            PhosphorIcon.gitBranch.image(14).foregroundStyle(Theme.mutedForeground)
            Text(L(sum.count > 1 ? "%d children" : "%d child", sum.count)).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
            ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                Text("· \(p.1)").font(Theme.Fonts.metaMedium).foregroundStyle(Theme.tint(p.0))
            }
        }
        .lineLimit(1)
        .help(L("%d child workspaces: %d running, %d waiting, %d failed, %d unread", sum.count, sum.working, sum.waiting, sum.failed, sum.unread))
    }
}

/// The card's actions, one list for the ⋯ button and the right-click menu so they cannot drift apart:
/// copy the Orca session id, mark the workspace read, copy its path.
struct CardActions: View {
    @EnvironmentObject var store: BoardStore
    let agent: BoardAgent
    let ws: BoardWorkspace

    var body: some View {
        let ref = orcaSessionRef(agent)
        if canReply(agent) {
            Button(L("Reply…")) { store.selection = .card(agent: agent.id, ws: ws.id); store.openReply(agent) }
            Divider()
        }
        let rename = store.renameAvailability(agent, ws)
        if rename != .notAChat {
            Button(L("Rename…")) { store.startRename(agent, in: ws) }
                .disabled(rename != .available)
                .help(renameHelp(rename))
            if rename != .available { Text(verbatim: renameHelp(rename)) }
        }
        Button(L("Copy Orca session id")) { if let ref { store.copy(ref, what: ref) } }
            .disabled(ref == nil)
        if canMarkRead(agent, ws) {
            Button(L("Mark workspace as read")) { Task { await store.markRead(ws) } }
        }
        if canCopyPath(ws) { Button(L("Copy workspace path")) { store.copy(ws.path, what: L("workspace path")) } }
        if ref == nil { Text(verbatim: NO_ORCA_SESSION) }
        if !Prefs.shared.profiles.isEmpty {
            Divider()
            ProfilesSubmenu(key: profileMemberKey(ws))
        }
    }
}

/// The ⋯ button. A SwiftUI `Menu` with the borderless style draws its label through AppKit, which dims a custom
/// colour; the `.button` menu style with a plain button style keeps the label as drawn here.
struct CardMenu: View {
    @Environment(\.zoom) private var z
    let agent: BoardAgent
    let ws: BoardWorkspace
    @State private var hover = false

    var body: some View {
        Menu {
            CardActions(agent: agent, ws: ws)
        } label: {
            PhosphorIcon.dotsThree.image(18)
                .foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
                .frame(width: 28 * z, height: 24 * z)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Theme.muted : Color.clear))
                .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .help(L("Actions"))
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
            if x > 0 && x + sz.width > width + 0.5 { x = 0; y += rowH + lineSpacing; rowH = 0 }
            out.append(CGPoint(x: x, y: y))
            x += sz.width + spacing; rowH = max(rowH, sz.height); maxX = max(maxX, x - spacing)
        }
        return (out, CGSize(width: maxX, height: y + rowH))
    }
}
