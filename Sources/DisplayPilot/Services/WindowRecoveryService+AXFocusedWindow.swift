import AppKit
import ApplicationServices
import Foundation


extension WindowRecoveryService {
    func focusedWindow() -> AXUIElement? {
        let frontmostApplication = NSWorkspace.shared.frontmostApplication
        let usesPreparedContext = frontmostApplication == nil ||
            frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier ||
            frontmostApplication?.processIdentifier == preparedFocusedApplicationPID

        if usesPreparedContext, let preparedFocusedWindow {
            guard let application = NSRunningApplication(
                processIdentifier: preparedFocusedWindow.processIdentifier
            ),
                  WindowTargetResolver.normalized(application.bundleIdentifier) ==
                    preparedFocusedWindow.bundleIdentifier
            else { return nil }

            let descriptor = WindowSwitcherProcessDescriptor(
                processIdentifier: application.processIdentifier,
                bundleIdentifier: application.bundleIdentifier,
                launchDate: application.launchDate
            )
            guard WindowSwitcherProcessGenerationRegistry.shared.matches(
                descriptor: descriptor,
                generation: preparedFocusedWindow.processGeneration
            ),
                  frame(of: preparedFocusedWindow.window) != nil
            else { return nil }
            return preparedFocusedWindow.window
        }

        let preparedApplication = usesPreparedContext ? preparedFocusedApplicationPID.flatMap {
            NSRunningApplication(processIdentifier: $0)
        } : nil
        guard let app = preparedApplication ?? frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &value)

        guard result == .success,
              let window = AXTypeSafety.element(from: value)
        else {
            return nil
        }

        return window
    }

    func capturePreparedFocusedWindow(
        processIdentifier: pid_t
    ) -> PreparedFocusedWindow? {
        guard let application = NSRunningApplication(processIdentifier: processIdentifier),
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let bundleIdentifier = WindowTargetResolver.normalized(application.bundleIdentifier)
        else { return nil }

        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, WindowTargetResolver.interactionMessagingTimeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedWindowAttribute as CFString,
            &value
        ) == .success,
              let window = AXTypeSafety.element(from: value),
              WindowTargetResolver.isStandardWindow(window),
              frame(of: window) != nil
        else { return nil }

        let descriptor = WindowSwitcherProcessDescriptor(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            launchDate: application.launchDate
        )
        return PreparedFocusedWindow(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: bundleIdentifier,
            processGeneration: WindowSwitcherProcessGenerationRegistry.shared.generation(
                for: descriptor
            ),
            window: window
        )
    }

    func copyString(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)

        guard result == .success else {
            return nil
        }

        return value as? String
    }

    func isMinimized(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &value)

        guard result == .success,
              let minimized = value as? Bool
        else {
            return false
        }

        return minimized
    }

    func frame(of window: AXUIElement) -> CGRect? {
        guard let position = copyPoint(window, attribute: kAXPositionAttribute),
              let size = copySize(window, attribute: kAXSizeAttribute)
        else {
            return nil
        }

        return Self.appKitFrame(
            fromAccessibilityPosition: position,
            size: size,
            geometries: WindowDragSnapScreenGeometry.current()
        )
    }

    /// Reads a frame using the display geometry selected by a known AppKit
    /// reference frame. This is required for one-pixel hideouts: their AX
    /// top-left point intentionally lies outside every display, so containment-
    /// based coordinate mapping cannot identify the owning display.
    func frame(of window: AXUIElement, relativeTo referenceFrame: CGRect) -> CGRect? {
        guard let position = copyPoint(window, attribute: kAXPositionAttribute),
              let size = copySize(window, attribute: kAXSizeAttribute)
        else { return nil }

        let geometries = WindowDragSnapScreenGeometry.current()
        guard let geometry = geometries.max(by: { first, second in
            Self.axIntersectionArea(referenceFrame, first.appKitFrame) <
                Self.axIntersectionArea(referenceFrame, second.appKitFrame)
        }) else {
            return Self.appKitFrame(
                fromAccessibilityPosition: position,
                size: size,
                geometries: geometries
            )
        }
        return Self.appKitFrame(
            fromAccessibilityPosition: position,
            size: size,
            geometry: geometry
        )
    }

    func copyPoint(_ element: AXUIElement, attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)

        guard result == .success,
              let axValue = AXTypeSafety.value(from: value, expectedType: .cgPoint)
        else {
            return nil
        }

        var point = CGPoint.zero
        AXValueGetValue(axValue, .cgPoint, &point)
        return point
    }

    func copySize(_ element: AXUIElement, attribute: String) -> CGSize? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)

        guard result == .success,
              let axValue = AXTypeSafety.value(from: value, expectedType: .cgSize)
        else {
            return nil
        }

        var size = CGSize.zero
        AXValueGetValue(axValue, .cgSize, &size)
        return size
    }

}
