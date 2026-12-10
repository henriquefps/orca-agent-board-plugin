import SwiftUI
import AgentBoardCore

struct ContentView: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs

    var body: some View {
        VStack(spacing: 0) {
            Header()
            Divider().overlay(Theme.line)
            Board()
        }
        .background(Theme.panel)
        .overlay(alignment: .bottom) {
            if let t = store.toast { ToastView(toast: t).padding(.bottom, 14).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .frame(minWidth: prefs.minWidth, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
        .preferredColorScheme(.dark)
        .background(WindowConfigurator())
    }
}

struct ToastView: View {
    let toast: Toast
    var body: some View {
        Text(toast.text).font(.system(size: 12)).foregroundStyle(Theme.text)
            .multilineTextAlignment(.leading).lineLimit(4)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.hex(0x2d2d2d)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(toast.tone == .danger ? Theme.fail.opacity(0.7) : toast.tone == .success ? Theme.done.opacity(0.5) : Theme.hex(0x444444), lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
            .padding(.horizontal, 16)
    }
}

struct Header: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs

    var body: some View {
        let counts = filterCounts(store.snapshot, store.fam, store.query)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Agent Board").font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                Spacer()
                HostPicker()
                IconButton(symbol: "square.3.layers.3d", help: elementsTooltip(prefs.hidden), on: prefs.elementsOpen,
                           tint: prefs.hidden.isEmpty || prefs.elementsOpen ? nil : Theme.accent) {
                    withAnimation(.easeOut(duration: 0.18)) { prefs.elementsOpen.toggle() }
                }
                IconButton(symbol: "arrow.clockwise", help: "Refresh") { Task { await store.refresh() } }
            }
            if prefs.elementsOpen { ElementsPanel().transition(.opacity.combined(with: .move(edge: .top))) }
            SegmentedControl(items: [.list, .projects, .tree], selection: $store.view)
            SearchField(text: $store.search)
            FlowRow(spacing: 6) {
                FilterChip(label: "Needs me", symbol: "hand.raised.fill", tint: Theme.orange, count: counts.needsMe, on: prefs.filters.needsMe) { prefs.filters.needsMe.toggle() }
                FilterChip(label: "Running", symbol: "circle.dashed", tint: Theme.working, count: counts.running, on: prefs.filters.running) { prefs.filters.running.toggle() }
                FilterChip(label: "Unread", symbol: "bell.fill", tint: Theme.waiting, count: counts.unread, on: prefs.filters.unread) { prefs.filters.unread.toggle() }
                if store.view == .list { FilterChip(label: "Hide children", on: prefs.filters.hideChildren) { prefs.filters.hideChildren.toggle() } }
                FilterChip(label: "Hide idle", on: prefs.filters.hideIdle) { prefs.filters.hideIdle.toggle() }
            }
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
    }

    private var subtitle: String {
        if store.refreshing && !store.loaded { return "loading…" }
        if !store.loaded { return "" }
        return "updated \(ago(store.snapshot.at, now: store.now)) · \(store.snapshot.tookMs) ms"
    }
}

struct HostPicker: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        Menu {
            Button("All hosts") { prefs.host = "" }
            Divider()
            ForEach(store.snapshot.hosts, id: \.self) { h in
                Button { prefs.host = h } label: { if prefs.host == h { Label(h, systemImage: "checkmark") } else { Text(h) } }
            }
        } label: {
            HStack(spacing: 4) {
                Text(prefs.host.isEmpty ? "All hosts" : prefs.host).font(.system(size: 12)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8))
            }
            .foregroundStyle(Theme.text).padding(.horizontal, 7).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.raised))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
}

struct SearchField: View {
    @Binding var text: String
    @FocusState private var focus: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.faint)
            TextField("Search agents, projects or messages", text: $text)
                .textFieldStyle(.plain).font(.system(size: 13)).focused($focus)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.faint) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(focus ? Theme.hex(0x444444) : Theme.line, lineWidth: 1))
    }
}

struct ElementsPanel: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        let n = prefs.hidden.count
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Card elements\(n > 0 ? " · \(n) hidden" : "")").font(.system(size: 13, weight: .medium))
                Spacer()
                Button("Show all") { prefs.hidden = [] }.disabled(n == 0)
                Button("Done") { withAnimation { prefs.elementsOpen = false } }
            }
            .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.muted)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 4) {
                ForEach(CardElement.allCases, id: \.self) { e in
                    Toggle(isOn: Binding(get: { !prefs.hidden.contains(e) }, set: { on in if on { prefs.hidden.remove(e) } else { prefs.hidden.insert(e) } })) {
                        Text(e.label).font(.system(size: 12)).foregroundStyle(Theme.muted)
                    }.toggleStyle(.checkbox)
                }
            }
            Text("The status icon, the coloured bar and the title always show.").font(.system(size: 11.5)).foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
    }
}

struct Board: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs

    var body: some View {
        let snap = store.snapshot, f = store.fam
        let vis = visibleWorkspaces(snap, f, store.query)
        let count = vis.reduce(0) { $0 + $1.agents.count }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                ForEach(snap.notices, id: \.self) { Banner(text: $0, tone: Theme.waiting) }
                if !snap.errors.isEmpty { Banner(text: snap.errors.joined(separator: "\n"), tone: Theme.fail) }
                HStack {
                    Text("\(count) agents · \(vis.count) workspaces")
                    Spacer()
                    Text("last activity")
                }
                .font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 6)

                switch store.view {
                case .list:
                    VStack(spacing: 2) {
                        ForEach(listItems(vis)) { it in
                            AgentCard(agent: it.agent, ws: it.ws.ws, allAgents: it.ws.allAgents)
                        }
                    }.padding(.horizontal, 8)
                case .tree:
                    ForEach(treeOf(snap, f, vis)) { n in WorkspaceBlock(node: n, showProject: true) }
                case .projects:
                    ForEach(projectGroups(snap, f, vis)) { g in ProjectSection(group: g) }
                }
                if vis.isEmpty && store.loaded {
                    Text(snap.workspaces.isEmpty ? "Nothing to show yet." : "Nothing matches these filters.")
                        .foregroundStyle(Theme.faint).frame(maxWidth: .infinity).padding(.vertical, 30)
                }
            }
            .padding(.bottom, 40)
        }
        .background(Theme.panel)
        .overlay { if !store.loaded { ProgressView().controlSize(.small) } }
    }
}

struct Banner: View {
    let text: String
    let tone: Color
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(tone.opacity(0.95)).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(tone.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(tone.opacity(0.35), lineWidth: 1))
            .padding(.horizontal, 14).padding(.top, 8)
    }
}

struct ProjectSection: View {
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    let group: ProjectGroup
    @State private var hover = false

    var body: some View {
        let closed = prefs.closedGroups.contains(group.key)
        VStack(alignment: .leading, spacing: 0) {
            Divider().overlay(Theme.line)
            HStack(spacing: 8) {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.faint)
                    .rotationEffect(.degrees(closed ? -90 : 0)).frame(width: 10)
                Text(group.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                ForEach(group.hosts, id: \.self) { HostBadge(host: $0, hosts: store.snapshot.hosts) }
                Spacer(minLength: 4)
                if group.attention > 0 { Circle().fill(Theme.working).frame(width: 7, height: 7) }
                Text("\(group.nodes.count) ws · \(ago(group.lastAt, now: store.now))").font(.system(size: 12)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(hover ? Theme.hover : .clear)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if closed { prefs.closedGroups.remove(group.key) } else { prefs.closedGroups.insert(group.key) }
                }
            }
            if !closed {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(group.nodes) { WorkspaceBlock(node: $0, showProject: false) }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .clipped()
    }
}

/// A workspace header with its agent cards (Projects and Tree views).
struct WorkspaceBlock: View {
    @EnvironmentObject var store: BoardStore
    let node: TreeNode
    let showProject: Bool
    @State private var hover = false

    var body: some View {
        let w = node.ws.ws, snap = store.snapshot
        VStack(alignment: .leading, spacing: 0) {
            if let fp = node.foreignParent {
                Text("↳ child of \(fp)").font(.system(size: 11)).foregroundStyle(Theme.faint).padding(.bottom, 2)
            }
            HStack(spacing: 6) {
                if w.unread { Circle().fill(Theme.working).frame(width: 7, height: 7) }
                Image(systemName: w.isMain ? "house" : "arrow.triangle.branch").font(.system(size: 10.5))
                Text((showProject ? "\(snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo)/" : "") + w.name)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                HostBadge(host: w.host, hosts: snap.hosts)
                Spacer(minLength: 4)
                ForEach(w.prs, id: \.number) { pr in
                    Link("#\(pr.number)", destination: URL(string: pr.url) ?? URL(string: "https://github.com")!)
                        .font(.system(size: 11)).foregroundStyle(Theme.hex(0x9fc3ff)).padding(.horizontal, 5)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.line, lineWidth: 1))
                }
                if let k = w.kanban, k != "in-progress" { Tag(text: k, color: kanbanColor(k), border: Theme.line) }
                if w.pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Theme.faint) }
                Text(ago(w.lastAt, now: store.now)).font(.system(size: 12))
            }
            .font(.system(size: 12)).foregroundStyle(hover ? Theme.text : Theme.muted)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Theme.hover : .clear))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { Task { await store.open(w.agents.first, in: w) } }
            .help("Open workspace in Orca")
            if node.ws.agents.isEmpty {
                Text("no open agent").font(.system(size: 12)).foregroundStyle(Theme.faint).padding(.vertical, 2).padding(.leading, 2)
            } else {
                VStack(spacing: 2) {
                    ForEach(node.ws.agents) { AgentCard(agent: $0, ws: w, allAgents: node.ws.allAgents) }
                }.padding(.top, 2)
            }
        }
        .padding(.vertical, 6)
        .padding(.leading, 14 + CGFloat(node.depth) * 16).padding(.trailing, 14)
        .overlay(alignment: .leading) {
            if node.depth > 0 {
                Rectangle().fill(Theme.hex(0x333333)).frame(width: 1).padding(.leading, 6 + CGFloat(node.depth) * 16)
            }
        }
    }

    private func kanbanColor(_ k: String) -> Color {
        switch k { case "in-review": Theme.hex(0xc9a7ff); case "completed": Theme.done; default: Theme.muted }
    }
}
