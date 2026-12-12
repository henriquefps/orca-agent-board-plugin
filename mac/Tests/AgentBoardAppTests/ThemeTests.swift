import AppKit
import Testing
@testable import AgentBoard
import AgentBoardCore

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
}

/// Every font token at every zoom step: never under 12 pt, and 100% is the token's own size.
@Suite struct ThemeZoomTests {
    @Test func fontTokensNeverGoUnderTwelve() {
        let F = Theme.Fonts.self
        let tokens = [F.windowTitle, F.cardTitle, F.cardTitleCalm, F.reply, F.meta, F.metaMedium, F.body, F.bodyMedium,
                      F.headline, F.eyebrow, F.mono(12), F.mono(10), F.inter(18)]
        for p in Zoom.steps { for t in tokens {
            #expect(t.size(CGFloat(Zoom.scale(p))) >= 12, "\(t) at \(p)%")
        } }
        for t in tokens where t.size >= 12 { #expect(t.size(1) == t.size) }
        #expect(F.cardTitle.size(1.5) == 21)
        #expect(ReplyEditor.font(0.8).pointSize == 12)
    }
}
