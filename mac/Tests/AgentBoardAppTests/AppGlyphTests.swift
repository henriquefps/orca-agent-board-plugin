import Foundation
import Testing
@testable import AgentBoard

/// The menu bar glyph is resources/glyph.svg, the app icon's glyph: same shapes, same opacity.
@Suite struct AppGlyphTests {
    @Test func matchesGlyphSVG() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../resources/glyph.svg")
        let svg = try String(contentsOf: url, encoding: .utf8)
        for card in AppGlyph.cards {
            #expect(svg.contains("d=\"\(card.path)\" fill=\"currentColor\" opacity=\"\(card.opacity)\""))
        }
        let f = AppGlyph.front
        #expect(svg.contains("<rect x=\"\(f.minX)\" y=\"\(f.minY)\" width=\"\(f.width)\" height=\"\(f.height)\" rx=\"\(AppGlyph.frontRadius)\" fill=\"currentColor\"/>"))
    }
}
