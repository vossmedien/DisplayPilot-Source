import AppKit
import ApplicationServices
import Foundation

@MainActor
final class FocusedWindowAutomationProvider: FocusedWindowAutomationProviding {
    private let permissionChecker: PermissionChecking

    init(permissionChecker: PermissionChecking = SystemPermissionChecker()) {
        self.permissionChecker = permissionChecker
    }

    func focusedWindowSnapshot() -> FocusedWindowAutomationSnapshot? {
        guard permissionChecker.isAccessibilityTrusted(prompt: false),
              let app = NSWorkspace.shared.frontmostApplication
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

        return FocusedWindowAutomationSnapshot(
            processIdentifier: app.processIdentifier,
            bundleIdentifier: app.bundleIdentifier,
            windowTitle: AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute) ?? "",
            frame: AXWindowHelpers.frame(of: window)
        )
    }
}
