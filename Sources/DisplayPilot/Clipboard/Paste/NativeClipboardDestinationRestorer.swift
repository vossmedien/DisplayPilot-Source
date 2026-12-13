import AppKit
import ApplicationServices
import Foundation

@MainActor
final class NativeClipboardDestinationRestorer: ClipboardDestinationRestoring {
    func restore(_ destination: PasteDestinationContext) async throws {
        guard let application = NSRunningApplication(processIdentifier: destination.processIdentifier) else {
            throw ClipboardPasteError.destinationUnavailable
        }
        application.unhide()
        _ = application.activate(options: [.activateAllWindows])
        let applicationElement = AXUIElementCreateApplication(destination.processIdentifier)
        _ = AXUIElementSetAttributeValue(
            applicationElement,
            kAXFrontmostAttribute as CFString,
            kCFBooleanTrue
        )
        for attempt in 0..<20 {
            focusWindow(destination.windowIdentifier, applicationElement: applicationElement)
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier {
                try await Task.sleep(for: .milliseconds(80))
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier else {
                    throw ClipboardPasteError.destinationFocusFailed
                }
                DisplayPilotLog.clipboard.debug("Clipboard direct paste destination focus verified")
                return
            }
            if attempt.isMultiple(of: 5) {
                _ = application.activate(options: [.activateAllWindows])
                _ = AXUIElementSetAttributeValue(
                    applicationElement,
                    kAXFrontmostAttribute as CFString,
                    kCFBooleanTrue
                )
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw ClipboardPasteError.destinationFocusFailed
    }

    private func focusWindow(_ windowIdentifier: UInt32?, applicationElement: AXUIElement) {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(applicationElement, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = AXTypeSafety.elements(from: value),
              !windows.isEmpty else { return }
        let requestedWindow = windowIdentifier.flatMap { identifier in
            windows.first(where: {
                AXWindowHelpers.integer($0, attribute: "AXWindowNumber") == Int(identifier)
            })
        }
        let window = requestedWindow ?? focusedWindow(applicationElement) ?? windows.first
        guard let window else { return }
        _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(applicationElement, kAXFocusedWindowAttribute as CFString, window)
        _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    private func focusedWindow(_ applicationElement: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            applicationElement,
            kAXFocusedWindowAttribute as CFString,
            &value
        ) == .success else { return nil }
        return AXTypeSafety.element(from: value)
    }
}
