import SwiftUI
import AgentBoardCore

// Small building blocks: status icon, state label, host badge, pills, the segmented control, icon buttons.

func statusIcon(_ s: CardStatus) -> PhosphorIcon {
    switch s {
    case .waiting: .handPalm
    case .failed: .warningCircle
    case .working: .circleNotch
    case .unread: .bellSimple
    case .done: .checkCircle
    }
}

struct StatusIcon: View {
    let status: CardStatus
    var size: CGFloat = 16
    @Environment(\.zoom) private var z
    var body: some View {
        // Two different views, so a working -> unread -> working cycle never reuses the spinner's state:
        // the rotation lives only in `SpinningIcon`, which exists only while the status is working.
        Group {
            if status == .working {
                SpinningIcon(icon: statusIcon(status), size: size, color: Theme.tint(status))
            } else {
                statusIcon(status).image(size).foregroundStyle(Theme.tint(status))
            }
        }
        .frame(width: 20 * z, height: 20 * z)
    }
}

/// A spinning icon turned by Core Animation, off the main thread. (A `TimelineView(.animation)` re-renders the whole
/// board 60 times a second for every running card; the board is a plain stack, so that is every card.)
/// `size` is at 100%: the view follows the zoom like `PhosphorIcon.image`.
struct SpinningIcon: NSViewRepresentable {
    let icon: PhosphorIcon
    let size: CGFloat
    let color: Color
    static let period = 1.1

    private func points(_ context: Context) -> CGFloat { (size * context.environment.zoom).rounded() }
    func makeNSView(context: Context) -> SpinnerView { SpinnerView(icon: icon, size: points(context)) }
    func updateNSView(_ v: SpinnerView, context: Context) { v.color = NSColor(color); v.size = points(context) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SpinnerView, context: Context) -> CGSize? {
        let s = points(context)
        return CGSize(width: s, height: s)
    }
}

final class SpinnerView: NSView {
    private let shape = CAShapeLayer()
    private let icon: PhosphorIcon
    var size: CGFloat { didSet { if size != oldValue { layoutShape(); invalidateIntrinsicContentSize() } } }
    var color: NSColor = .labelColor { didSet { applyColor() } }

    init(icon: PhosphorIcon, size: CGFloat) {
        self.icon = icon
        self.size = size
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        let root = CALayer()
        layer = root
        wantsLayer = true
        shape.fillRule = .nonZero
        root.addSublayer(shape)
        layoutShape()
    }
    required init?(coder: NSCoder) { nil }

    /// The outline at `size`, centred; the spin animation turns it around its position, so it keeps turning.
    private func layoutShape() {
        let k = size / 256
        var t = CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: 0, ty: size)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.path = icon.cgPath.copy(using: &t)
        shape.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        shape.position = CGPoint(x: size / 2, y: size / 2)
        CATransaction.commit()
    }

    override var intrinsicContentSize: NSSize { NSSize(width: size, height: size) }
    override func viewDidChangeEffectiveAppearance() { applyColor() }
    override func viewDidMoveToWindow() { if window != nil { spin() } }
    override func viewDidChangeBackingProperties() { shape.contentsScale = window?.backingScaleFactor ?? 2 }

    private func applyColor() { effectiveAppearance.performAsCurrentDrawingAppearance { shape.fillColor = color.cgColor } }

    private func spin() {
        guard shape.animation(forKey: "spin") == nil else { return }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = 0; a.toValue = -2 * Double.pi
        a.duration = SpinningIcon.period; a.repeatCount = .infinity
        shape.add(a, forKey: "spin")
    }
}

/// Small state text in the status colour ("needs you", "running"): the only status emphasis besides the icon.
struct StateLabel: View {
    let status: CardStatus
    let text: String
    var body: some View {
        Text(text).font(Theme.Fonts.metaMedium).foregroundStyle(Theme.tint(status)).lineLimit(1)
    }
}

/// Neutral host badge: raised background, muted text (never a colour per host).
struct HostBadge: View {
    @Environment(\.zoom) private var z
    let host: String
    /// `Theme.accent` on a surface that is already `Theme.muted` (the switcher's selected row).
    var fill: Color = Theme.muted
    /// The host is away and what shows is its last good answer: a small offline mark before the name.
    var stale = false
    var body: some View {
        HStack(spacing: 4 * z) {
            if stale { PhosphorIcon.wifiSlash.image(12).foregroundStyle(Theme.failed) }
            Text(host).lineLimit(1)
        }
        .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
            .padding(.horizontal, 7 * z).padding(.vertical, 1 * z)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(fill))
    }
}

struct Tag: View {
    @Environment(\.zoom) private var z
    let text: String
    var color: Color = Theme.mutedForeground
    var body: some View {
        Text(text).font(Theme.Fonts.meta).foregroundStyle(color).lineLimit(1)
            .padding(.horizontal, 6 * z).padding(.vertical, 1 * z)
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct SegmentedControl: View {
    @Environment(\.zoom) private var z
    let items: [ViewName]
    @Binding var selection: ViewName
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2 * z) {
            ForEach(items, id: \.self) { item in
                Button { withAnimation(.easeOut(duration: 0.15)) { selection = item } } label: {
                    Text(item.title)
                        .font(selection == item ? Theme.Fonts.bodyMedium : Theme.Fonts.body)
                        .foregroundStyle(selection == item ? Theme.foreground : Theme.mutedForeground)
                        .padding(.horizontal, 12 * z).padding(.vertical, 5 * z)
                        .background {
                            if selection == item {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.card)
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(3 * z)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.muted))
    }
}

struct FilterPill: View {
    @Environment(\.zoom) private var z
    let label: String
    var icon: PhosphorIcon?
    var tint: Color = Theme.mutedForeground
    var count: Int?
    let on: Bool
    var help: String? = nil
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5 * z) {
                if let icon { icon.image(14).foregroundStyle(on ? Theme.primaryForeground : tint) }
                Text(label).font(on ? Theme.Fonts.metaMedium : Theme.Fonts.meta)
                if let count { Text("\(count)").font(Theme.Fonts.mono(12)).foregroundStyle(on ? Theme.primaryForeground : Theme.mutedForeground) }
            }
            .foregroundStyle(on ? Theme.primaryForeground : Theme.foreground)
            .padding(.horizontal, 11 * z).padding(.vertical, 4 * z)
            .background(Capsule().fill(on ? Theme.primary : (hover ? Theme.accent : Color.clear)))
            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.input, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help ?? "")
    }
}

struct IconButton: View {
    @Environment(\.zoom) private var z
    let icon: PhosphorIcon
    var help: String
    var on = false
    var tint: Color? = nil
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            icon.image(16)
                .foregroundStyle(tint ?? (on || hover ? Theme.foreground : Theme.mutedForeground))
                .frame(width: 32 * z, height: 32 * z)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Theme.accent : (hover ? Theme.muted : Color.clear)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(help)
    }
}

// MARK: Pull requests

/// `[icon] #42 [checks] [review]`: a PR's state, CI rollup and review decision, opening the PR on click.
/// Merged and closed PRs show only their state. Without an answer from `gh` it is the plain `#42` link.
struct PrBadge: View {
    @Environment(\.zoom) private var z
    let pr: BoardPr
    let status: PrStatus?

    var body: some View {
        let url = URL(string: pr.url) ?? URL(string: "https://github.com")!
        Link(destination: url) {
            HStack(spacing: 3 * z) {
                if let s = status {
                    stateIcon(s.state).image(14).foregroundStyle(stateColor(s.state))
                }
                Text(verbatim: "#\(pr.number)").strikethrough(status?.state == .closed).font(Theme.Fonts.mono(12))
                    .foregroundStyle(status.map { numberColor($0.state) } ?? Theme.unread)
                if let s = status, !s.state.isFinal {
                    if let ci = ciIcon(s.ci) { ci.icon.image(14).foregroundStyle(ci.color).padding(.leading, 2 * z) }
                    if let rv = reviewIcon(s.review) { rv.icon.image(14).foregroundStyle(rv.color) }
                }
            }
            .lineLimit(1).fixedSize()
        }
        .buttonStyle(.plain)
        .help(status.map { "#\(pr.number) · \(prSummaryText($0))" } ?? pr.url)
        .accessibilityLabel(status.map { L("Pull request %d: %@", pr.number, prSummaryText($0)) } ?? L("Pull request %d", pr.number))
    }

    private func stateIcon(_ s: PrState) -> PhosphorIcon {
        switch s { case .open: .gitPullRequest; case .draft: .circleDashed; case .merged: .gitMerge; case .closed: .gitPullRequest }
    }
    private func stateColor(_ s: PrState) -> Color {
        switch s { case .open: Theme.unread; case .draft, .closed: Theme.mutedForeground; case .merged: Theme.merged }
    }
    private func numberColor(_ s: PrState) -> Color { stateColor(s) }
    private func ciIcon(_ c: CiRollup) -> (icon: PhosphorIcon, color: Color)? {
        switch c { case .passing: (.check, Theme.passing); case .failing: (.x, Theme.failed); case .pending: (.clock, Theme.working); case .none: nil }
    }
    private func reviewIcon(_ r: ReviewState) -> (icon: PhosphorIcon, color: Color)? {
        switch r {
        case .approved: (.sealCheck, Theme.passing)
        case .changesRequested: (.chatCircleDots, Theme.waiting)
        case .reviewRequired: (.eye, Theme.mutedForeground)
        case .none: nil
        }
    }
}

/// Every PR of a workspace, with its status from the store.
struct PrBadges: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    let prs: [BoardPr]
    var body: some View {
        HStack(spacing: 8 * z) {
            ForEach(prs, id: \.url) { PrBadge(pr: $0, status: store.prStatus($0)) }
        }
    }
}

// MARK: Machine health strip

/// One quiet row under the filter pills: a dot per machine. All online: the dots and "3 machines online". Otherwise
/// each machine by name, with a short reason and age when it is not online. A click sets the host picker to that
/// machine, another click clears it.
struct HealthStrip: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs

    static func color(_ s: HostState) -> Color {
        switch s {
        case .online: Theme.passing
        case .degraded: Theme.tint(.waiting)
        case .offline: Theme.failed
        case .unknown: Theme.mutedForeground.opacity(0.5)
        }
    }

    var body: some View {
        let hs = store.snapshot.health
        let allOnline = hs.allSatisfy { $0.state == .online || $0.state == .unknown }
        if hs.count > 1 || !allOnline {
            if allOnline {
                HStack(spacing: 6 * z) {
                    ForEach(hs) { h in dot(h) }
                    Text(L("%d machines online", hs.count)).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                }
            } else {
                FlowRow(spacing: 6 * z, lineSpacing: 4 * z) {
                    ForEach(hs) { h in item(h) }
                }
            }
        }
    }

    private func pick(_ h: HostHealth) { prefs.host = prefs.host == h.host ? "" : h.host }

    private func help(_ h: HostHealth) -> String {
        var t = h.tooltip(now: store.now)
        if store.snapshot.workspaces.contains(where: { $0.host == h.host && $0.staleSince != nil }) {
            t += "\n" + L("Its cards show the last data seen, dimmed.")
        }
        return t + "\n" + (prefs.host == h.host ? L("Click to show all machines") : L("Click to show only this machine"))
    }

    private func dot(_ h: HostHealth) -> some View {
        Button { pick(h) } label: {
            Circle().fill(Self.color(h.state)).frame(width: 8 * z, height: 8 * z)
                .padding(5 * z).background(Circle().fill(prefs.host == h.host ? Theme.accent : Color.clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).help(help(h))
    }

    private func item(_ h: HostHealth) -> some View {
        let text = h.statusText(now: store.now)
        let on = prefs.host == h.host
        return Button { pick(h) } label: {
            HStack(spacing: 6 * z) {
                Circle().fill(Self.color(h.state)).frame(width: 8 * z, height: 8 * z)
                Text(h.host).font(h.state == .online ? Theme.Fonts.meta : Theme.Fonts.metaMedium)
                    .foregroundStyle(h.state == .online ? Theme.mutedForeground : Theme.foreground)
                if !text.isEmpty { Text(text).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground) }
            }
            .lineLimit(1)
            .padding(.horizontal, 8 * z).padding(.vertical, 3 * z)
            .background(Capsule().fill(on ? Theme.accent : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).help(help(h))
    }
}

/// A bot's picture: the image Orca serves, the emoji picked in Orca, or a circle with the bot's initial in an Orca
/// colour picked from its name. `size` is at 100%: it follows the zoom.
struct BotAvatarView: View {
    @Environment(\.zoom) private var z
    let avatar: BotAvatar
    let name: String
    var size: CGFloat = 24

    private static let images = NSCache<NSString, NSImage>()
    private static let tints = [Theme.unread, Theme.merged, Theme.passing, Theme.working, Theme.waiting, Theme.failed]

    /// Decoded once per picture version, then cached.
    static func image(key: String, png: Data) -> NSImage? {
        if let hit = images.object(forKey: key as NSString) { return hit }
        guard let img = NSImage(data: png) else { return nil }
        images.setObject(img, forKey: key as NSString)
        return img
    }

    var body: some View {
        let d = size * z
        Group {
            if case .image(let key, let png) = avatar, let img = Self.image(key: key, png: png) {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .frame(width: d, height: d).clipShape(Circle())
            } else if case .emoji(let e) = avatar {
                Text(verbatim: e).font(Theme.Fonts.inter(max(12, size * 0.62)))
                    .frame(width: d, height: d).background(Circle().fill(Theme.muted))
            } else {
                let tint = Self.tints[avatarColorIndex(name, count: Self.tints.count)]
                Text(verbatim: botInitial(name)).font(Theme.Fonts.inter(max(12, size * 0.55), .semibold)).foregroundStyle(tint)
                    .lineLimit(1)
                    .frame(width: d, height: d).background(Circle().fill(tint.opacity(0.18)))
            }
        }
        .accessibilityHidden(true)
    }
}
