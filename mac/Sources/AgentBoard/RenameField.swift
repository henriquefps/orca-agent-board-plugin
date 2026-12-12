import SwiftUI
import AppKit
import AgentBoardCore

/// The inline title editor's field. A class of its own so the board's key monitor leaves its keys alone.
final class RenameTextField: NSTextField {}

/// A chat's title, editable in place on its card (Rename…): it takes the focus with the current title selected,
/// Enter saves, Esc or leaving the field cancels. Card title font, at the zoom.
struct RenameField: NSViewRepresentable {
    @Binding var text: String
    var onSubmit: () -> Void
    var onCancel: () -> Void

    static func font(_ zoom: CGFloat) -> NSFont {
        let size = Theme.Fonts.cardTitle.size(zoom)
        return NSFont(name: Theme.Fonts.Weight.semibold.rawValue, size: size) ?? .boldSystemFont(ofSize: size)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> RenameTextField {
        let f = RenameTextField(string: text)
        f.delegate = context.coordinator
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = Self.font(context.environment.zoom)
        f.textColor = Theme.Palette.foreground
        f.lineBreakMode = .byTruncatingTail
        f.cell?.isScrollable = true
        f.setAccessibilityLabel(L("Rename chat"))
        DispatchQueue.main.async {
            guard let w = f.window else { return }
            w.makeFirstResponder(f)
            f.currentEditor()?.selectAll(nil)
        }
        return f
    }

    func updateNSView(_ f: RenameTextField, context: Context) {
        context.coordinator.parent = self
        if f.stringValue != text { f.stringValue = text }
        let font = Self.font(context.environment.zoom)
        if f.font != font { f.font = font }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: RenameField
        private var done = false
        init(_ p: RenameField) { parent = p }

        func controlTextDidChange(_ n: Notification) {
            if let f = n.object as? NSTextField { parent.text = f.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertNewline(_:)):
                done = true; parent.text = control.stringValue; parent.onSubmit(); return true
            case #selector(NSResponder.cancelOperation(_:)):
                done = true; parent.onCancel(); return true
            default: return false
            }
        }

        /// Clicking elsewhere ends the edit without saving, as Esc does.
        func controlTextDidEndEditing(_ n: Notification) {
            if !done { done = true; DispatchQueue.main.async { self.parent.onCancel() } }
        }
    }
}
