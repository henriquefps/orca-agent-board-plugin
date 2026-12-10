import SwiftUI
import AgentBoardCore

// Small building blocks: badges, chips, the segmented control, icons.

func statusSymbol(_ s: CardStatus) -> String {
    switch s {
    case .waiting: "hand.raised.fill"
    case .failed: "exclamationmark.circle"
    case .working: "circle.dashed"
    case .unread: "bell.fill"
    case .done: "checkmark.circle"
    }
}

struct StatusIcon: View {
    let status: CardStatus
    var size: CGFloat = 13
    var body: some View {
        // Two different views, so a working -> unread -> working cycle never reuses the spinner's state:
        // the rotation lives only in `SpinningSymbol`, which exists only while the status is working.
        Group {
            if status == .working {
                SpinningSymbol(name: statusSymbol(status), size: size).foregroundStyle(Theme.tint(status))
            } else {
                Image(systemName: statusSymbol(status))
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(Theme.tint(status))
            }
        }
        .frame(width: 16)
    }
}

/// Rotates from the angle of the current time, so it needs no state to start or stop.
struct SpinningSymbol: View {
    let name: String
    let size: CGFloat
    var body: some View {
        TimelineView(.animation) { ctx in
            Image(systemName: name)
                .font(.system(size: size, weight: .semibold))
                .rotationEffect(.degrees(SpinningSymbol.angle(at: ctx.date)))
        }
    }
    static func angle(at date: Date, period: Double = 1.4) -> Double {
        (date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)) / period * 360
    }
}

struct StatusBadge: View {
    let status: CardStatus
    let text: String
    var symbol: String?
    var body: some View {
        let c = Theme.badge(status)
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)) }
            Text(text).font(.system(size: 11.5, weight: status == .done ? .regular : .semibold))
        }
        .foregroundStyle(c.fg)
        .padding(.horizontal, status == .done ? 0 : 8).padding(.vertical, 1)
        .background(Capsule().fill(c.bg))
    }
}

struct HostBadge: View {
    let host: String
    let hosts: [String]
    var body: some View {
        let c = Theme.host(hosts.firstIndex(of: host) ?? 0)
        Text(host)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(c.fg)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(c.bg))
            .lineLimit(1)
    }
}

struct Tag: View {
    let text: String
    var color: Color = Theme.faint
    var border: Color = Theme.line
    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(color).lineLimit(1)
            .padding(.horizontal, 5)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(border, lineWidth: 1))
    }
}

struct SegmentedControl: View {
    let items: [ViewName]
    @Binding var selection: ViewName
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                Button { withAnimation(.easeOut(duration: 0.15)) { selection = item } } label: {
                    Text(item.title)
                        .font(.system(size: 13))
                        .foregroundStyle(selection == item ? Theme.text : Theme.muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 5)
                        .background {
                            if selection == item { RoundedRectangle(cornerRadius: 6).fill(Theme.selected).matchedGeometryEffect(id: "seg", in: ns) }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
    }
}

struct FilterChip: View {
    let label: String
    var symbol: String?
    var tint: Color = Theme.muted
    var count: Int?
    let on: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(on ? Theme.bg : tint) }
                Text(label).font(.system(size: 12, weight: on ? .semibold : .regular))
                if let count { Text("\(count)").font(.system(size: 12)).foregroundStyle(on ? hex(0x555555) : Theme.faint) }
            }
            .foregroundStyle(on ? Theme.bg : Theme.muted)
            .padding(.horizontal, 9).padding(.vertical, 2)
            .background(Capsule().fill(on ? Theme.text : (hover ? Theme.hover : .clear)))
            .overlay(Capsule().stroke(on ? Theme.text : Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
    private func hex(_ v: UInt32) -> Color { Theme.hex(v) }
}

struct IconButton: View {
    let symbol: String
    var help: String
    var on = false
    var tint: Color? = nil
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(tint ?? (on || hover ? Theme.text : Theme.muted))
                .frame(width: 26, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.selected : (hover ? Theme.hover : .clear)))
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(help)
    }
}
