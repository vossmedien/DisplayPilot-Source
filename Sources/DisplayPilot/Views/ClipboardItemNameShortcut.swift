import AppKit
import SwiftUI

/// Participates in this window's normal responder chain; never monitors global input.
struct ClipboardItemNameShortcut: NSViewRepresentable {
    let isEnabled: Bool
    let action: () -> Void

    func makeNSView(context: Context) -> ShortcutView { ShortcutView() }
    func updateNSView(_ view: ShortcutView, context: Context) {
        view.isEnabled = isEnabled
        view.action = action
    }

    final class ShortcutView: NSView {
        var isEnabled = false
        var action: (() -> Void)?

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            guard isEnabled, window?.isKeyWindow == true, window?.attachedSheet == nil,
                  event.type == .keyDown, event.keyCode == 15, modifiers == .command, !event.isARepeat,
                  (window?.firstResponder as? NSTextView)?.isEditable != true else { return false }
            action?()
            return true
        }
    }
}
