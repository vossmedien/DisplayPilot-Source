import AppKit

extension StatusBarController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        handlePopoverDidClose()
    }

    /// The transient popover closes on the status item's mouse-down, before the
    /// button's mouse-up action; that same click must not reopen it. Ceiling: a
    /// press held longer than the window reopens the popover.
    func popoverClosedByThisClick() -> Bool {
        guard let event = NSApp.currentEvent else { return false }
        return event.timestamp - lastPopoverCloseUptime < 0.6
    }
}
