/// Browser-like zoom for the board window and the quick switcher: fixed steps, clamped at both ends, text never
/// under `minimumFontSize`.
public enum Zoom {
    /// Percent steps, as browsers have them.
    public static let steps = [80, 90, 100, 110, 125, 150, 175]
    public static let actualSize = 100
    /// The user's floor for text: at 80% the smallest text stays at 12 pt while the rest shrinks.
    public static let minimumFontSize: Double = 12

    public enum Action: Equatable { case zoomIn, zoomOut, actualSize }

    /// A stored or typed value on a step: the nearest one (ties go to the smaller).
    public static func clamp(_ percent: Int) -> Int {
        steps.min { abs($0 - percent) < abs($1 - percent) } ?? actualSize
    }

    /// The next step up, or the last.
    public static func zoomIn(_ percent: Int) -> Int { steps.first { $0 > percent } ?? steps.last! }
    /// The next step down, or the first.
    public static func zoomOut(_ percent: Int) -> Int { steps.last { $0 < percent } ?? steps.first! }

    public static func apply(_ a: Action, to percent: Int) -> Int {
        switch a {
        case .zoomIn: zoomIn(percent)
        case .zoomOut: zoomOut(percent)
        case .actualSize: actualSize
        }
    }

    public static func scale(_ percent: Int) -> Double { Double(percent) / 100 }

    /// A font's size at a scale, never under `minimumFontSize`.
    public static func fontSize(_ base: Double, scale: Double) -> Double { max(minimumFontSize, base * scale) }

    /// The zoom key a ⌘ key press means, from its characters (`charactersIgnoringModifiers`, so shift is applied).
    /// ⌘+, ⌘= and ⌘⇧= zoom in on every layout; ⌘- (and ⌘_ , the same key with shift) zoom out; ⌘0 is actual size.
    /// Nil for any other key, or with ⌥ or ⌃ held.
    public static func action(characters: String, command: Bool, option: Bool = false, control: Bool = false) -> Action? {
        guard command, !option, !control else { return nil }
        switch characters {
        case "+", "=": return .zoomIn
        case "-", "_", "−": return .zoomOut
        case "0": return .actualSize
        default: return nil
        }
    }
}
