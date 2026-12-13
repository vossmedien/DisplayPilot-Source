import AppKit
import SwiftUI

/// AppKit-backed input so committed pastes can be made single-line without
/// touching an in-progress IME composition in the shared field editor.
struct ClipboardShelfSearchField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focusRequest: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.delegate = context.coordinator
        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: 14)
        field.textColor = .labelColor
        field.drawsBackground = false
        field.isBordered = false
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingTail
        field.setAccessibilityLabel(L10n.string(
            "clipboard.library.search",
            "Verlauf und Snippets durchsuchen"
        ))
        field.setAccessibilityIdentifier("clipboard-shelf-search")
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        field.placeholderString = placeholder
        let hasMarkedText = (field.currentEditor() as? NSTextView)?.hasMarkedText() == true
        if !hasMarkedText, field.stringValue != text {
            field.stringValue = text
        }
        guard let window = field.window else {
            context.coordinator.focusRequests.cancel()
            return
        }
        if context.coordinator.focusRequests.observeResignation(of: window) {
            context.coordinator.lastFocusRequest = -1
        }
        // The panel controller acquires initial key focus. The field only
        // changes the responder inside that currently focused presentation.
        guard focusRequest != context.coordinator.lastFocusRequest,
              window.isVisible, window.isKeyWindow else { return }
        context.coordinator.lastFocusRequest = focusRequest
        context.coordinator.focusRequests.schedule(
            isEligible: { [weak field, weak window] in
                guard let field, let window else { return false }
                return field.window === window && window.isVisible && window.isKeyWindow
            },
            focus: { [weak field, weak window] in
                guard let field, let window else { return }
                window.makeFirstResponder(field)
            }
        )
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        @Binding private var text: String
        var lastFocusRequest = -1
        let focusRequests = ClipboardShelfFocusRequests()

        init(text: Binding<String>) {
            _text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            let editor = field.currentEditor() as? NSTextView
            // AppKit reports marked text while an input method is composing.
            // Do not trim, canonicalize, or otherwise rewrite it until commit.
            guard editor?.hasMarkedText() != true else { return }

            let source = field.stringValue
            let committed = ClipboardShelfSearchInput.committedPastedValue(source)
            if source != committed {
                let selectedRanges = editor?.selectedRanges.map(\.rangeValue) ?? []
                let restoredRanges = ClipboardShelfSearchInput.selectionRangesAfterCommit(
                    in: source,
                    selectedRanges: selectedRanges
                )
                field.stringValue = committed
                editor?.string = committed
                editor?.selectedRanges = restoredRanges.map(NSValue.init(range:))
            }
            text = committed
        }
    }
}
