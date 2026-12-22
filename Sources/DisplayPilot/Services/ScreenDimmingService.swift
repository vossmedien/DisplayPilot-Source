import AppKit
import Combine
import CoreGraphics

@MainActor
final class ScreenDimmingService {
    private var overlays: [UInt32: NSPanel] = [:]
    private var brightnessByDisplayID: [UInt32: Double] = [:]
    private var screenParametersObservation: AnyCancellable?
    private let cursorController: DarkDisplayCursorControlling

    init(cursorController: DarkDisplayCursorControlling = DarkDisplayCursorController()) {
        self.cursorController = cursorController
        // A display that goes away can leave a shielded one as the last usable
        // display. Lifting the shield must not wait for the store refresh.
        screenParametersObservation = NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshCursorShields()
                    self?.syncDarkDisplayCursor()
                }
            }
    }

    func applyVisualBrightness(_ brightness: Double, to displayID: UInt32) {
        brightnessByDisplayID[displayID] = brightness
        updateOverlay(for: displayID)
        // Whether another display may be shielded depends on this one.
        refreshCursorShields()
        syncDarkDisplayCursor()
    }

    func restoreCursorVisibility() {
        cursorController.restoreImmediately()
    }

    private func updateOverlay(for displayID: UInt32) {
        let presentation = presentation(for: displayID)

        guard presentation.requiresOverlay, let screen = screen(for: displayID) else {
            removeOverlay(for: displayID)
            return
        }

        let overlay = overlays[displayID] ?? Self.makeOverlayPanel(frame: screen.frame, screen: screen)
        overlays[displayID] = overlay

        Self.apply(presentation, to: overlay, frame: screen.frame)
        overlay.orderFrontRegardless()
        if presentation.obscuresCursor, let contentView = overlay.contentView {
            overlay.invalidateCursorRects(for: contentView)
        }
    }

    private func refreshCursorShields() {
        for (displayID, overlay) in overlays {
            Self.applyCursorShield(presentation(for: displayID), to: overlay)
        }
    }

    private func syncDarkDisplayCursor() {
        let activeDisplayIDs = NSScreen.screens.compactMap(\.displayPilotDirectDisplayID)
        cursorController.updateDarkDisplayIDs(Self.cursorHiddenDisplayIDs(
            overlayDisplayIDs: Set(overlays.keys),
            activeDisplayIDs: activeDisplayIDs,
            brightnessByDisplayID: brightnessByDisplayID
        ))
    }

    static func cursorHiddenDisplayIDs(
        overlayDisplayIDs: Set<UInt32>,
        activeDisplayIDs: [UInt32],
        brightnessByDisplayID: [UInt32: Double]
    ) -> Set<UInt32> {
        Set(overlayDisplayIDs.filter { displayID in
            ScreenDimmingPresentation(
                brightness: brightnessByDisplayID[displayID] ?? 1,
                allowsCursorShield: allowsCursorShield(
                    on: displayID,
                    activeDisplayIDs: activeDisplayIDs,
                    brightnessByDisplayID: brightnessByDisplayID
                )
            ).obscuresCursor
        })
    }

    private func presentation(for displayID: UInt32) -> ScreenDimmingPresentation {
        ScreenDimmingPresentation(
            brightness: brightnessByDisplayID[displayID] ?? 1,
            allowsCursorShield: Self.allowsCursorShield(
                on: displayID,
                activeDisplayIDs: NSScreen.screens.compactMap(\.displayPilotDirectDisplayID),
                brightnessByDisplayID: brightnessByDisplayID
            )
        )
    }

    /// The cursor shield takes the pointer away from its display, so it needs
    /// another active display that is not dark itself. Otherwise no click or
    /// drag could land anywhere. The overlay of a display that is no longer
    /// active is never shielded either, wherever its window ends up.
    static func allowsCursorShield(
        on displayID: UInt32,
        activeDisplayIDs: [UInt32],
        brightnessByDisplayID: [UInt32: Double]
    ) -> Bool {
        activeDisplayIDs.contains(displayID) && activeDisplayIDs.contains { otherID in
            otherID != displayID
                && !ScreenDimmingPresentation.isDark(brightness: brightnessByDisplayID[otherID] ?? 1)
        }
    }

    static func apply(
        _ presentation: ScreenDimmingPresentation,
        to overlay: NSPanel,
        frame: NSRect
    ) {
        overlay.setFrame(frame, display: true)
        overlay.contentView?.frame = NSRect(origin: .zero, size: frame.size)
        overlay.contentView?.layer?.backgroundColor = NSColor.black
            .withAlphaComponent(presentation.overlayAlpha)
            .cgColor
        applyCursorShield(presentation, to: overlay)
    }

    static func applyCursorShield(_ presentation: ScreenDimmingPresentation, to overlay: NSPanel) {
        let level = overlayLevel(for: presentation)
        if overlay.level != level {
            overlay.level = level
        }
        if overlay.ignoresMouseEvents != presentation.ignoresMouseEvents {
            overlay.ignoresMouseEvents = presentation.ignoresMouseEvents
        }
        if let contentView = overlay.contentView as? ScreenDimmingOverlayView {
            contentView.obscuresCursor = presentation.obscuresCursor
        }
    }

    static func overlayLevel(for presentation: ScreenDimmingPresentation) -> NSWindow.Level {
        guard presentation.obscuresCursor else {
            return .screenSaver
        }

        return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)))
    }

    func removeMissingDisplayOverlays(activeDisplayIDs: Set<UInt32>) {
        for displayID in overlays.keys where !activeDisplayIDs.contains(displayID) {
            removeOverlay(for: displayID)
        }
        brightnessByDisplayID = brightnessByDisplayID.filter { activeDisplayIDs.contains($0.key) }
        refreshCursorShields()
        syncDarkDisplayCursor()
    }

    private func removeOverlay(for displayID: UInt32) {
        overlays[displayID]?.orderOut(nil)
        overlays[displayID] = nil
    }

    static func makeOverlayPanel(frame: NSRect, screen: NSScreen? = nil) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )

        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle,
            .stationary
        ]
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        panel.isMovable = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        // The overlay stands in for the backlight, which no capture contains.
        // Excluded from window sharing, it leaves `screencapture` and
        // ScreenCaptureKit with the real content instead of a black frame.
        panel.sharingType = .none
        panel.title = "DisplayPilot Dimming Overlay"

        let contentView = ScreenDimmingOverlayView(
            frame: NSRect(origin: .zero, size: frame.size)
        )
        contentView.autoresizingMask = [.width, .height]
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = contentView

        return panel
    }

    private func screen(for displayID: UInt32) -> NSScreen? {
        NSScreen.screens.first { screen in
            screen.displayPilotDirectDisplayID == displayID
        }
    }
}

@MainActor
final class ScreenDimmingOverlayView: NSView {
    private static let transparentCursor: NSCursor = {
        let image = NSImage(size: NSSize(width: 1, height: 1))
        image.lockFocus()
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        image.unlockFocus()
        return NSCursor(image: image, hotSpot: .zero)
    }()

    var obscuresCursor = false {
        didSet {
            guard obscuresCursor != oldValue else { return }
            window?.invalidateCursorRects(for: self)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard obscuresCursor else { return }
        addCursorRect(bounds, cursor: Self.transparentCursor)
    }
}
