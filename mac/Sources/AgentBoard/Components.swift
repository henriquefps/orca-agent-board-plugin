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

/// The header's controls (pills, the machines chip, the view control, the gear) share one height, at 100%.
let HEADER_CONTROL_HEIGHT: CGFloat = 28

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
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 11 * z).frame(maxHeight: .infinity)
                        .background {
                            if selection == item {
                                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.card)
                                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(2 * z)
        .frame(height: HEADER_CONTROL_HEIGHT * z)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.muted))
    }
}

/// A small floating label under a control while the pointer is on it: at once (`.help` waits about a second), drawn
/// over what is below, so nothing moves. `detail` is an optional second, muted line. For controls of the header's height.
struct HoverLabel: ViewModifier {
    @Environment(\.zoom) private var z
    let title: String
    var detail: String?
    let shown: Bool
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if shown {
                VStack(spacing: 2 * z) {
                    Text(title).font(Theme.Fonts.metaMedium).foregroundStyle(Theme.foreground)
                    if let detail, !detail.isEmpty {
                        Text(detail).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).multilineTextAlignment(.center)
                    }
                }
                .lineLimit(2).fixedSize()
                .padding(.horizontal, 8 * z).padding(.vertical, 4 * z)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.input, lineWidth: 1))
                .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
                .offset(y: (HEADER_CONTROL_HEIGHT + 6) * z)
                .allowsHitTesting(false)
                .transition(.opacity)
                .accessibilityHidden(true)
            }
        }
        .zIndex(shown ? 10 : 0)
    }
}

extension View {
    func hoverLabel(_ title: String, detail: String? = nil, shown: Bool) -> some View {
        modifier(HoverLabel(title: title, detail: detail, shown: shown))
    }
}

/// A filter pill: its icon and, for the status pills, its count. The name shows in a floating label on hover.
/// On, it is filled; off, it is outlined with the icon in its status colour.
struct FilterPill<Icon: View>: View {
    @Environment(\.zoom) private var z
    let label: String
    var count: Int?
    /// Text after the icon that is not a count (Recent's period).
    var text: String?
    let on: Bool
    /// A second line in the hover label.
    var detail: String?
    /// For VoiceOver: what the pill does (the long explanation).
    var hint: String?
    @ViewBuilder let icon: (_ on: Bool) -> Icon
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5 * z) {
                icon(on)
                if let count { Text(verbatim: "\(count)").font(Theme.Fonts.mono(12)).foregroundStyle(on ? Theme.primaryForeground : Theme.mutedForeground) }
                if let text { Text(verbatim: text).font(on ? Theme.Fonts.metaMedium : Theme.Fonts.meta).foregroundStyle(on ? Theme.primaryForeground : Theme.foreground) }
            }
            .lineLimit(1).fixedSize()
            .padding(.horizontal, (count == nil && text == nil ? 7 : 10) * z)
            .frame(minWidth: HEADER_CONTROL_HEIGHT * z, minHeight: HEADER_CONTROL_HEIGHT * z, maxHeight: HEADER_CONTROL_HEIGHT * z)
            .background(Capsule().fill(on ? Theme.primary : (hover ? Theme.accent : Color.clear)))
            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.input, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        // A menu (Recent's right-click) takes the pointer: the label goes, rather than staying under the menu.
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in hover = false }
        .hoverLabel(label, detail: detail, shown: hover)
        .accessibilityLabel(pillAccessibilityLabel(label, count: count, text: text))
        .accessibilityValue(on ? L("On") : L("Off"))
        .accessibilityHint(hint ?? "")
    }
}

func pillAccessibilityLabel(_ label: String, count: Int?, text: String?) -> String {
    [label, count.map(String.init), text].compactMap { $0 }.joined(separator: ", ")
}

extension FilterPill where Icon == PillIcon {
    init(label: String, icon: PhosphorIcon, tint: Color = Theme.mutedForeground, count: Int? = nil, text: String? = nil, on: Bool,
         detail: String? = nil, hint: String? = nil, slashed: Bool = false, action: @escaping () -> Void) {
        self.init(label: label, count: count, text: text, on: on, detail: detail, hint: hint,
                  icon: { on in PillIcon(icon: icon, color: on ? Theme.primaryForeground : tint, slashed: slashed) }, action: action)
    }
}

/// A pill's 14 pt icon, optionally crossed by a slash (Hide children: the branch icon, struck through).
struct PillIcon: View {
    @Environment(\.zoom) private var z
    let icon: PhosphorIcon
    let color: Color
    var slashed = false
    var body: some View {
        let s = 14 * z
        if slashed {
            icon.image(14)
                .overlay(Slash().stroke(style: StrokeStyle(lineWidth: 4 * z, lineCap: .round)).blendMode(.destinationOut))
                .compositingGroup()
                .overlay(Slash().stroke(style: StrokeStyle(lineWidth: 1.5 * z, lineCap: .round)))
                .frame(width: s, height: s)
                .foregroundStyle(color)
        } else {
            icon.image(14).foregroundStyle(color)
        }
    }
    /// Top left to bottom right, inset a little.
    struct Slash: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX + r.width * 0.12, y: r.minY + r.height * 0.12))
            p.addLine(to: CGPoint(x: r.maxX - r.width * 0.12, y: r.maxY - r.height * 0.12))
            return p
        }
    }
}

/// The thin line between the status pills and the scope pills.
struct PillDivider: View {
    @Environment(\.zoom) private var z
    var body: some View {
        Rectangle().fill(Theme.input).frame(width: 1, height: 16 * z).frame(height: HEADER_CONTROL_HEIGHT * z).padding(.horizontal, 2 * z)
            .accessibilityHidden(true)
    }
}

struct IconButton: View {
    @Environment(\.zoom) private var z
    let icon: PhosphorIcon
    var help: String
    var on = false
    var tint: Color? = nil
    var size: CGFloat = 32
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            icon.image(16)
                .foregroundStyle(tint ?? (on || hover ? Theme.foreground : Theme.mutedForeground))
                .frame(width: size * z, height: size * z)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Theme.accent : (hover ? Theme.muted : Color.clear)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(help).accessibilityLabel(help)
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

// MARK: Machines chip

/// `● 4` in the title row: every machine's health in one dot, and the host picker. A click opens the machine menu
/// (All machines, then each machine with its dot, state and how the board reads it); with one machine picked it
/// shows that machine's name. Hover for each machine's last fetch, error and timing.
struct MachinesChipView: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    @EnvironmentObject var prefs: Prefs
    @State private var hover = false

    static func color(_ s: HostState) -> Color {
        switch s {
        case .online: Theme.passing
        case .degraded: Theme.tint(.waiting)
        case .offline: Theme.failed
        case .unknown: Theme.mutedForeground.opacity(0.5)
        }
    }

    static func color(_ t: MachinesChip.Tone) -> Color {
        switch t {
        case .ok: Theme.passing
        case .warning: Theme.working
        case .error: Theme.failed
        case .unknown: Theme.mutedForeground.opacity(0.5)
        }
    }

    /// A coloured dot for a menu item (menus draw template images in one colour, so this one is not a template).
    static func menuDot(_ s: HostState) -> NSImage {
        let img = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in
            NSColor(color(s)).setFill()
            NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        img.isTemplate = false
        return img
    }

    private func line(_ h: HostHealth) -> String {
        let state = h.statusText(now: store.now)
        let via = h.via.map { $0 == .link ? "OrcaLink" : "CLI" }
        return ([h.host, state.isEmpty ? nil : state, via].compactMap { $0 }).joined(separator: " · ")
    }

    private var tooltip: String {
        var t = store.snapshot.health.map { $0.tooltip(now: store.now) }.joined(separator: "\n\n")
        let stale = Set(store.snapshot.workspaces.filter { $0.staleSince != nil }.map(\.host))
        if !stale.isEmpty { t += "\n\n" + L("Its cards show the last data seen, dimmed.") }
        return t
    }

    var body: some View {
        // Every machine the board reads, even before its health is known (demo data has none).
        let known = store.snapshot.health
        let hs = known + store.snapshot.hosts.filter { h in !known.contains { $0.host == h } }.map(HostHealth.init(host:))
        let chip = machinesChip(hs, picked: prefs.host)
        Menu {
            Button { prefs.host = "" } label: { Text(verbatim: (prefs.host.isEmpty ? "✓ " : "") + L("All machines")) }
            Divider()
            ForEach(hs) { h in
                Button { prefs.host = h.host } label: {
                    Label { Text(verbatim: (prefs.host == h.host ? "✓ " : "") + line(h)) } icon: { Image(nsImage: Self.menuDot(h.state)) }
                }
            }
        } label: {
            HStack(spacing: 6 * z) {
                Circle().fill(Self.color(chip.tone)).frame(width: 8 * z, height: 8 * z)
                Text(verbatim: chip.text).font(chip.picked ? Theme.Fonts.metaMedium : Theme.Fonts.mono(12))
                    .foregroundStyle(chip.picked || chip.tone != .ok ? Theme.foreground : Theme.mutedForeground)
                    .lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 10 * z)
            .frame(height: HEADER_CONTROL_HEIGHT * z)
            .background(Capsule().fill(chip.picked ? Theme.accent : (hover ? Theme.muted : Color.clear)))
            .overlay(Capsule().strokeBorder(Theme.input, lineWidth: 1))
            .contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .help(tooltip)
        .accessibilityLabel(chip.picked ? L("Machine: %@", chip.text) : L("Machines: %@ online", chip.text))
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
