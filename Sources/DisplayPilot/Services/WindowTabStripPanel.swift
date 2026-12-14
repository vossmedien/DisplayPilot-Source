import AppKit

final class WindowTabStripPanel: NSPanel {
    // The strip controls foreign application windows. Becoming key here would
    // activate DisplayPilot between mouse-up and the AX selection transaction,
    // causing workspace focus observers to hide the very strip being used.
    // A non-activating panel still receives first-mouse button and menu events.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

