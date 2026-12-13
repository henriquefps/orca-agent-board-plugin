import AppKit
import AgentBoardCore

/// Settings: follow the system, or force light or dark (`AppearanceChoice` is in AgentBoardCore).
extension AppearanceChoice {
    var nsAppearance: NSAppearance? {
        switch self { case .system: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) }
    }
}
