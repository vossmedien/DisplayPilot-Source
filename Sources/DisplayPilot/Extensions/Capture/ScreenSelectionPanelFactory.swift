import AppKit
import CoreGraphics

struct ScreenSelectionPanelContext {
    let panel: ScreenSelectionPanel
    let view: ScreenSelectionView
    let displayID: CGDirectDisplayID
}

enum ScreenSelectionPanelFactory {
    @MainActor
    static func make(
        for screen: NSScreen,
        mode: ScreenSelectionMode
    ) -> ScreenSelectionPanelContext? {
        guard let displayID = screen.displayPilotDirectDisplayID else { return nil }
        let panel = ScreenSelectionPanel(
            // With an explicit screen, AppKit adds that screen's global origin.
            contentRect: CGRect(origin: .zero, size: screen.frame.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        let view = ScreenSelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.mode = mode
        panel.contentView = view
        return ScreenSelectionPanelContext(panel: panel, view: view, displayID: displayID)
    }
}
