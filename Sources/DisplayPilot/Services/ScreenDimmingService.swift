import AppKit
import Combine
import CoreGraphics

@MainActor
final class ScreenDimmingService {
    private var overlays: [UInt32: NSPanel] = [:]
    private var brightnessByDisplayID: [UInt32: Double] = [:]
    private var screenParametersObservation: AnyCancellable?

    init() {
        // A display that goes away can leave a shielded one as the last usable
        // display. Lifting the shield must not wait for the store refresh.
        screenParametersObservation = NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshCursorShields()
                }
            }
    }

    func currentDisplays() -> [DimmableDisplay] {
        let screensByID = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
            screen.displayID.map { ($0, screen) }
        })

        return onlineDisplayIDs()
            .map { makeDimmableDisplay(displayID: $0, screen: screensByID[$0]) }
            .sorted { lhs, rhs in
                if lhs.isBuiltIn != rhs.isBuiltIn {
                    return lhs.isBuiltIn
                }

                if lhs.frame.minX != rhs.frame.minX {
                    return lhs.frame.minX < rhs.frame.minX
                }

                return lhs.frame.minY < rhs.frame.minY
            }
    }

    func applyVisualBrightness(_ brightness: Double, to displayID: UInt32) {
        brightnessByDisplayID[displayID] = brightness
        updateOverlay(for: displayID)
        // Whether another display may be shielded depends on this one.
        refreshCursorShields()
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
    }

    private func refreshCursorShields() {
        for (displayID, overlay) in overlays {
            Self.applyCursorShield(presentation(for: displayID), to: overlay)
        }
    }

    private func presentation(for displayID: UInt32) -> ScreenDimmingPresentation {
        ScreenDimmingPresentation(
            brightness: brightnessByDisplayID[displayID] ?? 1,
            allowsCursorShield: Self.allowsCursorShield(
                on: displayID,
                activeDisplayIDs: NSScreen.screens.compactMap(\.displayID),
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
            screen.displayID == displayID
        }
    }

    private func makeDimmableDisplay(displayID: UInt32, screen: NSScreen?) -> DimmableDisplay {
        return DimmableDisplay(
            id: displayID,
            persistentID: persistentID(for: displayID),
            name: displayName(displayID: displayID, screen: screen),
            frame: screen?.frame ?? CGDisplayBounds(displayID),
            isBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
            vendorID: CGDisplayVendorNumber(displayID),
            productID: CGDisplayModelNumber(displayID)
        )
    }

    private func onlineDisplayIDs() -> [UInt32] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            return NSScreen.screens.compactMap(\.displayID)
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else {
            return NSScreen.screens.compactMap(\.displayID)
        }

        return Array(displays.prefix(Int(count)))
    }

    private func displayName(displayID: UInt32, screen: NSScreen?) -> String {
        if let screen, !Self.isGenericDisplayName(screen.localizedName) {
            return screen.localizedName
        }

        if let persistentID = persistentID(for: displayID),
           let identity = DisplayIdentity.identity(forPersistentID: persistentID) {
            return identity.name
        }

        if let identity = DisplayIdentity.identity(
            forVendorID: CGDisplayVendorNumber(displayID),
            productID: CGDisplayModelNumber(displayID)
        ) {
            return identity.name
        }

        if CGDisplayIsBuiltin(displayID) != 0 {
            return DisplayIdentity.builtIn.name
        }

        if let screen {
            return screen.localizedName
        }

        return L10n.format("display.name.fallback", "Display %@", String(displayID))
    }

    private static func isGenericDisplayName(_ name: String) -> Bool {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty || normalized.hasPrefix("display ")
    }

    private func persistentID(for displayID: UInt32) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid)
        else {
            return nil
        }

        return string as String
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

private extension NSScreen {
    var displayID: UInt32? {
        guard let value = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }

        return value.uint32Value
    }
}
