import AppKit
import AgentBoardCore

/// Settings: follow the system, or force light or dark.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { switch self { case .system: L("System"); case .light: L("Light"); case .dark: L("Dark") } }
    var nsAppearance: NSAppearance? {
        switch self { case .system: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) }
    }
}
