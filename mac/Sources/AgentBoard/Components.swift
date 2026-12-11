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
    var body: some View {
        // Two different views, so a working -> unread -> working cycle never reuses the spinner's state:
        // the rotation lives only in `SpinningIcon`, which exists only while the status is working.
        Group {
            if status == .working {
                SpinningIcon(icon: statusIcon(status), size: size).foregroundStyle(Theme.tint(status))
            } else {
                statusIcon(status).image(size).foregroundStyle(Theme.tint(status))
            }
        }
        .frame(width: 20, height: 20)
    }
}

/// Rotates from the angle of the current time, so it needs no state to start or stop.
struct SpinningIcon: View {
    let icon: PhosphorIcon
    let size: CGFloat
    var body: some View {
        TimelineView(.animation) { ctx in
            icon.image(size).rotationEffect(.degrees(SpinningIcon.angle(at: ctx.date)))
        }
    }
    static func angle(at date: Date, period: Double = 1.1) -> Double {
        (date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)) / period * 360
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
    let host: String
    /// `Theme.accent` on a surface that is already `Theme.muted` (the switcher's selected row).
    var fill: Color = Theme.muted
    var body: some View {
        Text(host).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground).lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(fill))
    }
}

struct Tag: View {
    let text: String
    var color: Color = Theme.mutedForeground
    var body: some View {
        Text(text).font(Theme.Fonts.meta).foregroundStyle(color).lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct SegmentedControl: View {
    let items: [ViewName]
    @Binding var selection: ViewName
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                Button { withAnimation(.easeOut(duration: 0.15)) { selection = item } } label: {
                    Text(item.title)
                        .font(selection == item ? Theme.Fonts.bodyMedium : Theme.Fonts.body)
                        .foregroundStyle(selection == item ? Theme.foreground : Theme.mutedForeground)
                        .padding(.horizontal, 12).padding(.vertical, 5)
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
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.muted))
    }
}

struct FilterPill: View {
    let label: String
    var icon: PhosphorIcon?
    var tint: Color = Theme.mutedForeground
    var count: Int?
    let on: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { icon.image(14).foregroundStyle(on ? Theme.primaryForeground : tint) }
                Text(label).font(on ? Theme.Fonts.metaMedium : Theme.Fonts.meta)
                if let count { Text("\(count)").font(Theme.Fonts.mono(12)).foregroundStyle(on ? Theme.primaryForeground : Theme.mutedForeground) }
            }
            .foregroundStyle(on ? Theme.primaryForeground : Theme.foreground)
            .padding(.horizontal, 11).padding(.vertical, 4)
            .background(Capsule().fill(on ? Theme.primary : (hover ? Theme.accent : Color.clear)))
            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.input, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct IconButton: View {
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
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Theme.accent : (hover ? Theme.muted : Color.clear)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(help)
    }
}
