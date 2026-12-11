import AppKit
import Testing
@testable import AgentBoard

/// WCAG AA on every text pair the views rely on, in light and dark.
@Suite struct ThemeContrastTests {
    private func resolve(_ c: NSColor, dark: Bool) -> NSColor {
        var out = c
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { out = c.usingColorSpace(.sRGB)! }
        return out
    }
    @Test(arguments: [false, true]) func textPairsPassAA(dark: Bool) {
        let P = Theme.Palette.self
        let surfaces = [("background", P.background), ("card", P.card), ("cardHover", P.cardHover), ("muted", P.muted)]
        let texts = [("foreground", P.foreground), ("mutedForeground", P.mutedForeground), ("working", P.working),
                     ("waiting", P.waiting), ("unread", P.unread), ("failed", P.failed),
                     ("merged", P.merged), ("passing", P.passing)]
        for (sn, s) in surfaces { for (tn, t) in texts {
            let r = Theme.contrast(resolve(t, dark: dark), on: resolve(s, dark: dark))
            #expect(r >= 4.5, "\(tn) on \(sn) \(dark ? "dark" : "light") = \(r)")
        } }
        let pr = Theme.contrast(resolve(P.primaryForeground, dark: dark), on: resolve(P.primary, dark: dark))
        #expect(pr >= 4.5, "primaryForeground on primary = \(pr)")
    }
    @Test func spinnerAngleCycles() {
        #expect(SpinningIcon.angle(at: Date(timeIntervalSinceReferenceDate: 0.55), period: 1.1) == 180)
    }
}
