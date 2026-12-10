import SwiftUI
import AppKit

/// The prototype's dark palette (`prototype/index.html` `:root`) and the few state colours it adds.
enum Theme {
    static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
    }
    static let bg = hex(0x141414), panel = hex(0x1b1b1b), raised = hex(0x232323), hover = hex(0x262626), line = hex(0x2c2c2c)
    static let text = hex(0xe8e8e8), muted = hex(0x9b9b9b), faint = hex(0x6e6e6e), accent = hex(0xd97757)
    static let working = hex(0x6aa9ff), waiting = hex(0xf2b84b), done = hex(0x5fb878), fail = hex(0xe5645a)
    static let orange = hex(0xff8a3d)
    static let selected = hex(0x333333)

    static func tint(_ s: AgentBoardStatus) -> Color {
        switch s { case .waiting: orange; case .failed: fail; case .working: working; case .unread: waiting; case .done: faint }
    }

    /// Badge text and fill per status (the prototype's `.badge.*`).
    static func badge(_ s: AgentBoardStatus) -> (fg: Color, bg: Color) {
        switch s {
        case .waiting: (hex(0x1b1206), orange)
        case .failed: (.white, hex(0xb8433a))
        case .working: (hex(0xcfe2ff), hex(0x1f3a63))
        case .unread: (hex(0x241a05), waiting)
        case .done: (faint, .clear)
        }
    }

    /// Host badge colours h0…h4, by the host's place in the list (this computer first).
    static func host(_ index: Int) -> (fg: Color, bg: Color) {
        let all: [(UInt32, UInt32)] = [(0xa9c1ea, 0x2a2f3a), (0x9fd3a9, 0x2c3a2f), (0xe6c48f, 0x3a332a), (0xd6b0e6, 0x36293a), (0x9fd0d6, 0x2a3638)]
        let p = all[((index % all.count) + all.count) % all.count]
        return (hex(p.0), hex(p.1))
    }
}
