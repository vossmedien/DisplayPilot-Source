import AppKit

/// Opening the menu bar panel activates DisplayPilot. Closing it with Escape or
/// the status icon used to leave DisplayPilot in front without any window, so the
/// next key press went nowhere.
@MainActor
struct PopoverFocusReturn {
    private var previousApplication: NSRunningApplication?

    mutating func remember(_ application: NSRunningApplication?) {
        previousApplication = application?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? nil
            : application
    }

    /// A click into another app or an action that opened one of our windows has
    /// already moved the focus on purpose and is left alone.
    nonisolated static func shouldReturn(isActive: Bool, hasOwnWindow: Bool, previousIsRunning: Bool) -> Bool {
        isActive && !hasOwnWindow && previousIsRunning
    }

    mutating func returnFocus(ignoring popoverWindow: NSWindow?) {
        guard let application = previousApplication else { return }
        previousApplication = nil
        // Actions triggered from the panel open their window in the same turn.
        DispatchQueue.main.async {
            let hasOwnWindow = NSApp.windows.contains {
                $0 !== popoverWindow && $0.isVisible && $0.canBecomeKey
            }
            guard Self.shouldReturn(
                isActive: NSApp.isActive,
                hasOwnWindow: hasOwnWindow,
                previousIsRunning: !application.isTerminated
            ) else { return }
            NSApp.yieldActivation(to: application)
            application.activate()
        }
    }
}
