import AppKit

final class ClipboardShelfPanel: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, copyInspectorSelectionIfNeeded(for: event) { return }
        if event.type == .keyDown, shouldForwardToInspector(for: event) {
            super.sendEvent(event)
            return
        }
        if event.type == .keyDown, shouldForwardToEditableTextInput(for: event) {
            super.sendEvent(event)
            return
        }
        if event.type == .keyDown, keyHandler?(event) == true { return }
        super.sendEvent(event)
    }

    @discardableResult
    func copyInspectorSelectionIfNeeded(for event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard event.type == .keyDown,
              event.keyCode == 8,
              flags.contains(.command),
              !flags.contains(.control),
              !flags.contains(.option),
              let textView = firstResponder as? ClipboardInspectorNSTextView,
              textView.selectedRange().length > 0
        else { return false }
        textView.copy(nil)
        return true
    }

    func shouldForwardToInspector(for event: NSEvent) -> Bool {
        guard firstResponder is ClipboardInspectorNSTextView else { return false }
        switch event.keyCode {
        case 48, 51, 115, 116, 117, 119, 121, 123, 124, 125, 126:
            return true
        default:
            return false
        }
    }

    func shouldForwardToEditableTextInput(for event: NSEvent) -> Bool {
        guard let textView = firstResponder as? NSTextView,
              textView.isEditable else { return false }
        return ClipboardShelfTextInputRouting.forwardsToNativeEditor(
            command: ClipboardShelfKeyCommand.command(for: event),
            isHorizontalCursorMovement: event.keyCode == 123 || event.keyCode == 124,
            hasMarkedText: textView.hasMarkedText(),
            hasSelection: textView.selectedRange().length > 0,
            textIsEmpty: textView.string.isEmpty
        )
    }
}
