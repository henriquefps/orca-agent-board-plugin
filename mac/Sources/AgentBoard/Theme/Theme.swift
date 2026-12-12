import AppKit
import CoreText
import AgentBoardCore
import SwiftUI

/// The hfps kit's macOS structure (dynamic colours, Inter, Phosphor, hairlines, one card per item) with Orca's
/// own colours (Orca 1.4.304 theme tokens, dark and light). Views read colours, fonts and icons only from here.
enum Theme {
    // MARK: Colours

    static func rgb(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: a)
    }
    /// A colour that resolves per appearance (aqua or darkAqua).
    static func dyn(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }

    enum Palette {
        // Dark: Orca's `.dark` tokens. Light: Orca's `:root` tokens, with a background a step darker than the card.
        static let background = dyn(light: rgb(0xf5f5f5), dark: rgb(0x0a0a0a))
        static let card = dyn(light: rgb(0xffffff), dark: rgb(0x171717))
        static let cardHover = dyn(light: rgb(0xfafafa), dark: rgb(0x1f1f1f))
        static let muted = dyn(light: rgb(0xebebeb), dark: rgb(0x262626))
        static let accent = dyn(light: rgb(0xe5e5e5), dark: rgb(0x404040))
        static let foreground = dyn(light: rgb(0x0a0a0a), dark: rgb(0xf0f0f0))
        static let mutedForeground = dyn(light: rgb(0x606060), dark: rgb(0xacacac))
        static let border = dyn(light: rgb(0xe5e5e5), dark: rgb(0xffffff, 0.07))
        static let input = dyn(light: rgb(0xd4d4d4), dark: rgb(0xffffff, 0.15))
        static let primary = dyn(light: rgb(0x171717), dark: rgb(0xe5e5e5))
        static let primaryForeground = dyn(light: rgb(0xfafafa), dark: rgb(0x171717))
        // Status text and icons (Orca: yellow working, orange needs you, blue unread, red failed).
        static let working = dyn(light: rgb(0x8a5300), dark: rgb(0xfacc15))
        static let waiting = dyn(light: rgb(0xb23a0a), dark: rgb(0xfdba74))
        static let unread = dyn(light: rgb(0x1d4ed8), dark: rgb(0x60a5fa))
        static let failed = dyn(light: rgb(0xb91c1c), dark: rgb(0xf87171))
        // Pull requests: merged in Orca's purple (Tailwind purple-700 / purple-400 in its stylesheet), passing checks
        // and approvals in its emerald (800 / 400), dark enough in light mode for text contrast.
        static let merged = dyn(light: rgb(0x8200da), dark: rgb(0xc07eff))
        static let passing = dyn(light: rgb(0x006045), dark: rgb(0x00d294))
    }

    static let background = Color(nsColor: Palette.background)
    static let card = Color(nsColor: Palette.card)
    static let cardHover = Color(nsColor: Palette.cardHover)
    static let muted = Color(nsColor: Palette.muted)
    static let accent = Color(nsColor: Palette.accent)
    static let foreground = Color(nsColor: Palette.foreground)
    static let mutedForeground = Color(nsColor: Palette.mutedForeground)
    static let border = Color(nsColor: Palette.border)
    static let input = Color(nsColor: Palette.input)
    static let primary = Color(nsColor: Palette.primary)
    static let primaryForeground = Color(nsColor: Palette.primaryForeground)
    static let working = Color(nsColor: Palette.working)
    static let waiting = Color(nsColor: Palette.waiting)
    static let unread = Color(nsColor: Palette.unread)
    static let failed = Color(nsColor: Palette.failed)
    static let merged = Color(nsColor: Palette.merged)
    static let passing = Color(nsColor: Palette.passing)

    static func tint(_ s: AgentBoardStatus) -> Color {
        switch s { case .waiting: waiting; case .failed: failed; case .working: working; case .unread: unread; case .done: mutedForeground }
    }

    enum Radius { static let card: CGFloat = 12, control: CGFloat = 10, small: CGFloat = 6 }
    static let hairline: CGFloat = 1

    // MARK: Fonts

    /// Fonts are tokens: `.font(Theme.Fonts.meta)` resolves them at the view's zoom (`\.zoom`), never under 12 pt.
    enum Fonts {
        enum Weight: String, CaseIterable { case regular = "Inter-Regular", medium = "Inter-Medium", semibold = "Inter-SemiBold" }
        static let minimumSize = CGFloat(Zoom.minimumFontSize)
        static func inter(_ size: CGFloat, _ weight: Weight = .regular) -> ThemeFont { ThemeFont(size: size, weight: weight) }
        static func mono(_ size: CGFloat = 12) -> ThemeFont { ThemeFont(size: size, weight: nil) }

        static let windowTitle = inter(16, .semibold)
        static let cardTitle = inter(14, .semibold)
        static let cardTitleCalm = inter(14, .medium)
        static let reply = inter(13)
        static let meta = inter(12)
        static let metaMedium = inter(12, .medium)
        static let body = inter(13)
        static let bodyMedium = inter(13, .medium)
        static let headline = inter(14, .semibold)
        static let eyebrow = inter(12, .medium)
        static let eyebrowTracking: CGFloat = 0.96

        /// Registers the bundled Inter files for this process only. From the app bundle's Resources/Fonts,
        /// or `mac/resources/Fonts` when run from the source tree (`swift run`).
        static func register() { _ = registration }
        private static let registration: Void = {
            let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("resources/Fonts")
            let dirs = [Bundle.main.resourceURL?.appendingPathComponent("Fonts"), dev].compactMap { $0 }
            for w in Weight.allCases {
                guard let url = dirs.map({ $0.appendingPathComponent(w.rawValue + ".ttf") }).first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
                    NSLog("agent-board: missing bundled font \(w.rawValue).ttf"); continue
                }
                var err: Unmanaged<CFError>?
                if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &err) {
                    NSLog("agent-board: could not register \(w.rawValue): \(err?.takeRetainedValue().localizedDescription ?? "unknown")")
                }
            }
        }()
    }

    // MARK: Contrast (used by tests)

    static func luminance(_ c: NSColor) -> Double {
        let s = c.usingColorSpace(.sRGB) ?? c
        func f(_ v: CGFloat) -> Double { let x = Double(v); return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(s.redComponent) + 0.7152 * f(s.greenComponent) + 0.0722 * f(s.blueComponent)
    }
    /// Contrast of `fg` over `bg` once `fg`'s alpha is composited onto `bg`.
    static func contrast(_ fg: NSColor, on bg: NSColor) -> Double {
        let f = fg.usingColorSpace(.sRGB)!, b = bg.usingColorSpace(.sRGB)!, a = f.alphaComponent
        let mixed = NSColor(srgbRed: f.redComponent * a + b.redComponent * (1 - a), green: f.greenComponent * a + b.greenComponent * (1 - a), blue: f.blueComponent * a + b.blueComponent * (1 - a), alpha: 1)
        let l1 = luminance(mixed), l2 = luminance(b)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }
}

// MARK: Components

struct Hairline: View {
    var axis: Axis = .horizontal
    var body: some View {
        Rectangle().fill(Theme.border).frame(width: axis == .vertical ? Theme.hairline : nil, height: axis == .horizontal ? Theme.hairline : nil)
    }
}

struct Eyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).tracking(Theme.Fonts.eyebrowTracking).font(Theme.Fonts.eyebrow)
            .foregroundStyle(Theme.mutedForeground).accessibilityLabel(text).accessibilityAddTraits(.isHeader)
    }
}

// MARK: Zoom

private struct ZoomKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
    /// The board window's and the quick switcher's zoom (1 is 100%). Settings never set it, so they stay at 100%.
    var zoom: CGFloat { get { self[ZoomKey.self] } set { self[ZoomKey.self] = newValue } }
}

/// An Inter face (or the system mono with no weight) at a 100% size.
struct ThemeFont: Equatable {
    let size: CGFloat
    let weight: Theme.Fonts.Weight?
    /// The size at a zoom, never under 12 pt.
    func size(_ zoom: CGFloat) -> CGFloat { CGFloat(Zoom.fontSize(Double(size), scale: Double(zoom))) }
    /// The line height at a zoom. A text field's height, set explicitly: AppKit's field keeps its old height when only
    /// the font changes, which clipped the text after a zoom change.
    func lineHeight(_ zoom: CGFloat) -> CGFloat {
        let s = size(zoom)
        let f = weight.flatMap { NSFont(name: $0.rawValue, size: s) } ?? .monospacedSystemFont(ofSize: s, weight: .regular)
        return ceil(NSLayoutManager().defaultLineHeight(for: f))
    }
    func font(_ zoom: CGFloat) -> Font {
        if let weight { return .custom(weight.rawValue, fixedSize: size(zoom)) }
        return .system(size: size(zoom), design: .monospaced)
    }
}

private struct ZoomedFont: ViewModifier {
    let font: ThemeFont
    @Environment(\.zoom) private var zoom
    func body(content: Content) -> some View { content.font(font.font(zoom)) }
}

extension View {
    func font(_ f: ThemeFont) -> some View { modifier(ZoomedFont(font: f)) }

    func agentBoardTheme() -> some View {
        self.font(Theme.Fonts.body).foregroundStyle(Theme.foreground).tint(Theme.primary)
    }
}
