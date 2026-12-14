import AppKit

/// The app icon's glyph (`resources/glyph.svg`: three stacked cards, back to front) as the menu bar's template
/// image. The cards keep their 0.45 / 0.7 / 1 opacity, so the template shows the depth in the menu bar's colour.
enum AppGlyph {
    /// glyph.svg's shapes in its 128 x 128 space, back to front: path data as written in the SVG and opacity.
    /// The front card is the SVG's `<rect>`. AppGlyphTests checks both against the file.
    static let cards: [(path: String, opacity: CGFloat)] = [
        ("M41.645 41.986L41.645 34.181C41.645 30.202 44.871 26.976 48.85 26.976L79.15 26.976C83.129 26.976 86.355 30.202 86.355 34.181L86.355 41.986Z", 0.45),
        ("M33.66 61.999L33.66 52.993C33.66 48.572 37.244 44.988 41.665 44.988L86.335 44.988C90.756 44.988 94.34 48.572 94.34 52.993L94.34 61.999Z", 0.7),
    ]
    static let front = CGRect(x: 25.675, y: 65.001, width: 76.65, height: 36.023), frontRadius: CGFloat = 9.606
    /// The ink box: the menu bar image fits it, so the glyph is as big as the old Phosphor icon was.
    static let ink = CGRect(x: 25.675, y: 26.976, width: 76.65, height: 74.048)

    /// Template image, `size` x `size` points, the glyph's long side filling 0.9 of it.
    static func menuBarImage(_ size: CGFloat = 18) -> NSImage {
        let paths = cards.map { (PhosphorCache.parse($0.path.replacingOccurrences(of: "([MLCZ])", with: " $1 ", options: .regularExpression)), $0.opacity) }
            + [(CGPath(roundedRect: front, cornerWidth: frontRadius, cornerHeight: frontRadius, transform: nil), CGFloat(1))]
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let scale = rect.width * 0.9 / max(ink.width, ink.height)
            context.translateBy(x: rect.midX - ink.midX * scale, y: rect.midY - ink.midY * scale)
            context.scaleBy(x: scale, y: scale)
            for (path, opacity) in paths {
                context.addPath(path)
                context.setFillColor(NSColor.black.withAlphaComponent(opacity).cgColor)
                context.fillPath()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Orca Agents"
        return image
    }
}
