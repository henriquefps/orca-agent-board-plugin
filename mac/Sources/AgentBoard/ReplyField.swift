import SwiftUI
import AppKit
import AgentBoardCore

/// The reply field's text view. A class of its own so the board's key monitor can tell it from the search field
/// and leave every key to it (Enter sends, Shift+Enter adds a line, Esc cancels).
final class ReplyTextView: NSTextView {
    var onFocus: ((Bool) -> Void)?
    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocus?(true) }
        return ok
    }
    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocus?(false) }
        return ok
    }
}

/// A multi-line text view that grows with its text up to `maxLines`, then scrolls.
struct ReplyEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    @Binding var focused: Bool
    var editable: Bool
    /// Changes when the field must take the focus (it opened, or the reply key was pressed again).
    var focusToken: Int
    /// The field opened with a suggestion: select all of it, so typing replaces it.
    var selectAll = false
    var maxLines = 6
    var onSubmit: () -> Void
    var onCancel: () -> Void
    /// Tab: true when it took the ghost suggestion (otherwise Tab does what it always does).
    var onTab: () -> Bool = { false }

    /// `Theme.Fonts.body` at a zoom.
    static func font(_ zoom: CGFloat) -> NSFont {
        let size = Theme.Fonts.body.size(zoom)
        return NSFont(name: Theme.Fonts.Weight.regular.rawValue, size: size) ?? .systemFont(ofSize: size)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.hasHorizontalScroller = false

        let tv = ReplyTextView(frame: .zero)
        tv.delegate = context.coordinator
        context.coordinator.zoom = context.environment.zoom
        tv.font = Self.font(context.coordinator.zoom)
        tv.textColor = Theme.Palette.foreground
        tv.insertionPointColor = Theme.Palette.foreground
        tv.drawsBackground = false
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.string = text
        tv.isEditable = editable
        tv.setAccessibilityLabel(L("Reply"))
        tv.onFocus = { [weak coordinator = context.coordinator] on in coordinator?.focusChanged(on) }
        scroll.documentView = tv
        context.coordinator.textView = tv
        DispatchQueue.main.async { context.coordinator.measure(); context.coordinator.focus(token: focusToken) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let tv = c.textView else { return }
        if tv.string != text && !tv.hasMarkedText() {
            tv.string = text
            tv.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            c.measure()
        }
        if tv.isEditable != editable { tv.isEditable = editable }
        if c.zoom != context.environment.zoom {
            c.zoom = context.environment.zoom
            tv.font = Self.font(c.zoom)
        }
        if c.lastToken != focusToken { DispatchQueue.main.async { c.focus(token: focusToken) } }
        DispatchQueue.main.async { c.measure() }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ReplyEditor
        weak var textView: ReplyTextView?
        var lastToken = -1
        var zoom: CGFloat = 1
        init(_ p: ReplyEditor) { parent = p }

        func focus(token: Int) {
            lastToken = token
            guard let tv = textView, let w = tv.window else { return }
            if w.firstResponder !== tv { w.makeFirstResponder(tv) }
            let n = (tv.string as NSString).length
            tv.setSelectedRange(parent.selectAll ? NSRange(location: 0, length: n) : NSRange(location: n, length: 0))
        }

        func focusChanged(_ on: Bool) {
            DispatchQueue.main.async { [weak self] in if self?.parent.focused != on { self?.parent.focused = on } }
        }

        func textDidChange(_ n: Notification) {
            guard let tv = textView else { return }
            parent.text = tv.string
            measure()
        }

        /// One line to `maxLines` lines tall.
        func measure() {
            guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
            lm.ensureLayout(for: tc)
            let line = lm.defaultLineHeight(for: ReplyEditor.font(zoom))
            let used = max(line, lm.usedRect(for: tc).height)
            let h = min(used, line * CGFloat(parent.maxLines)).rounded(.up)
            if abs(parent.height - h) > 0.5 { parent.height = h }
        }

        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertNewline(_:)):
                if tv.hasMarkedText() { return false }
                let mods = NSApp.currentEvent?.modifierFlags.intersection([.shift, .option, .control, .command]) ?? []
                if mods.contains(.shift) || mods.contains(.option) {
                    tv.insertNewlineIgnoringFieldEditor(nil)
                    return true
                }
                parent.onSubmit()
                return true
            case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                tv.insertNewlineIgnoringFieldEditor(nil)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            case #selector(NSResponder.insertTab(_:)):
                return parent.onTab()
            default:
                return false
            }
        }
    }
}

/// The inline reply field inside a card: the text, an optional note, the error, and Send and Cancel.
struct ReplyBox: View {
    @Environment(\.zoom) private var z
    @EnvironmentObject var store: BoardStore
    let agent: BoardAgent
    let ws: BoardWorkspace
    @State private var height: CGFloat = 18
    @State private var focused = false

    var body: some View {
        let d = store.replies[agent.id] ?? ReplyDraft()
        let focus = store.replyFocus?.id == agent.id ? store.replyFocus : nil
        let token = focus?.token ?? 0
        let ghost = d.ghost(store.suggestion(for: agent))
        VStack(alignment: .leading, spacing: 8 * z) {
            if replyQueuesBehindPrompt(agent) {
                HStack(alignment: .firstTextBaseline, spacing: 6 * z) {
                    PhosphorIcon.clock.image(14).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    Text(L("This chat is waiting on a prompt in Orca: the message queues until the prompt is answered there."))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
            }
            ZStack(alignment: .topLeading) {
                if let g = ghost {
                    // Orca's suggested reply as ghost text, like its composer: Tab takes it, nothing is sent until Send.
                    HStack(alignment: .firstTextBaseline, spacing: 8 * z) {
                        Text(verbatim: g).italic().font(Theme.Fonts.body).foregroundStyle(Theme.mutedForeground.opacity(0.85))
                            .lineLimit(3).truncationMode(.tail).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: "tab").font(Theme.Fonts.metaMedium).foregroundStyle(Theme.mutedForeground)
                            .padding(.horizontal, 5 * z).padding(.vertical, 0 * z)
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                            .fixedSize()
                    }
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("Suggested reply: %@", g))
                } else if d.text.isEmpty {
                    Text(L("Reply to this chat…")).font(Theme.Fonts.body).foregroundStyle(Theme.mutedForeground).allowsHitTesting(false)
                }
                ReplyEditor(text: Binding(get: { store.replies[agent.id]?.text ?? "" },
                                          set: { v in if store.replies[agent.id]?.editable == true { store.replies[agent.id]?.text = v } }),
                            height: $height, focused: $focused, editable: d.editable, focusToken: token, selectAll: focus?.selectAll ?? false,
                            onSubmit: send, onCancel: { store.cancelReply(agent.id) }, onTab: { store.acceptSuggestion(agent) })
                    .frame(height: height)
                    .opacity(d.editable ? 1 : 0.7)
            }
            .padding(.horizontal, 12 * z).padding(.vertical, 9 * z)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.background))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .strokeBorder(focused ? Theme.primary.opacity(0.6) : Theme.input, lineWidth: 1))
            if d.outdated {
                HStack(alignment: .firstTextBaseline, spacing: 6 * z) {
                    PhosphorIcon.clock.image(14).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    Text(L("Outdated: the chat moved on after this suggestion. Edit the text or clear it to reply."))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Theme.Fonts.meta).foregroundStyle(Theme.tint(.waiting))
            }
            if let e = d.error {
                HStack(alignment: .top, spacing: 6 * z) {
                    PhosphorIcon.warningCircle.image(14).padding(.top, 1 * z)
                    Text(e).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                .font(Theme.Fonts.meta).foregroundStyle(Theme.failed)
            }
            HStack(spacing: 10 * z) {
                Text(ghost != nil ? L("⇥ accept · ↩ send · esc cancel") : L("↩ send · ⇧↩ new line · esc cancel")).font(Theme.Fonts.meta).foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6 * z)
                QuietButton(title: L("Cancel")) { store.cancelReply(agent.id) }.disabled(d.sending)
                SendButton(title: d.sending ? L("Sending…") : d.pendingRetry != nil ? L("Retry") : L("Send"),
                           enabled: d.canSend, busy: d.sending, action: send)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    private func send() {
        guard store.replies[agent.id]?.canSend == true else { NSSound.beep(); return }
        Task { await store.sendReply(agent, in: ws) }
    }
}

/// The filled Send button: primary colours, paper-plane icon.
struct SendButton: View {
    @Environment(\.zoom) private var z
    let title: String
    let enabled: Bool
    var busy = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6 * z) {
                if busy { ProgressView().controlSize(.mini).tint(Theme.primaryForeground) }
                else { PhosphorIcon.paperPlaneRight.image(14) }
                Text(title).font(Theme.Fonts.metaMedium)
            }
            .lineLimit(1).fixedSize()
            .foregroundStyle(Theme.primaryForeground)
            .padding(.horizontal, 12 * z).padding(.vertical, 5 * z)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.primary.opacity(hover && enabled ? 0.88 : 1)))
            .opacity(enabled || busy ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled).onHover { hover = $0 }
        .help(L("Send (↩)"))
    }
}

/// A plain text button in the meta style (Cancel).
struct QuietButton: View {
    @Environment(\.zoom) private var z
    let title: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.Fonts.metaMedium).lineLimit(1).fixedSize()
                .foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
                .padding(.horizontal, 10 * z).padding(.vertical, 5 * z)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.muted : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
    }
}

/// The card's quiet reply action in its state row: "Reply" (opens the field) or "Answer in Orca" (opens the chat).
struct ReplyAction: View {
    @Environment(\.zoom) private var z
    let icon: PhosphorIcon
    let title: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4 * z) {
                icon.image(14)
                Text(title).font(Theme.Fonts.metaMedium)
            }
            .foregroundStyle(hover ? Theme.foreground : Theme.mutedForeground)
            .padding(.horizontal, 7 * z).padding(.vertical, 1 * z)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Theme.muted : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(help)
        .fixedSize()
    }
}

/// "Sent 14:32" / "Queued 14:32" after a reply.
struct ReplyMarkLabel: View {
    @Environment(\.zoom) private var z
    let mark: ReplyMark
    var body: some View {
        let t = clockTime(mark.at)
        HStack(spacing: 4 * z) {
            (mark.queued ? PhosphorIcon.clock : PhosphorIcon.check).image(14)
            Text(mark.queued ? L("Queued %@", t) : L("Sent %@", t)).font(Theme.Fonts.metaMedium)
        }
        .foregroundStyle(mark.queued ? Theme.mutedForeground : Theme.passing)
        .lineLimit(1).fixedSize()
        .help(mark.queued ? L("Orca queued the reply: it goes in when the chat's current turn or prompt is done.")
                          : L("The chat took the reply."))
    }
}
