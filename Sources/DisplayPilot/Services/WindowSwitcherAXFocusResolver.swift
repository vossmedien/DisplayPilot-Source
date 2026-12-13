import ApplicationServices
import Foundation

enum WindowSwitcherAXFocusResolver {
    private static let messagingTimeout: Float = 0.05

    @discardableResult
    static func raiseWindow(for item: WindowSwitcherItem) -> Bool {
        guard let resolved = resolvedWindow(for: item) else {
            return false
        }

        if raise(item, resolved: resolved) {
            return true
        }
        guard item.axWindow != nil,
              let refreshed = resolvedWindow(for: item, usesCachedReferences: false)
        else {
            return false
        }
        return raise(item, resolved: refreshed)
    }

    private static func raise(
        _ item: WindowSwitcherItem,
        resolved: (application: AXUIElement, window: AXUIElement)
    ) -> Bool {

        if item.isMinimized {
            AXWindowHelpers.setBool(false, element: resolved.window, attribute: kAXMinimizedAttribute)
        }
        let raised = AXUIElementPerformAction(resolved.window, kAXRaiseAction as CFString) == .success
        let focused = AXUIElementSetAttributeValue(
            resolved.application,
            kAXFocusedWindowAttribute as CFString,
            resolved.window
        ) == .success
        return raised || focused
    }

    static func resolvedWindow(
        for item: WindowSwitcherItem,
        usesCachedReferences: Bool = true
    ) -> (application: AXUIElement, window: AXUIElement)? {
        let application = usesCachedReferences
            ? item.axApplication ?? AXUIElementCreateApplication(item.processIdentifier)
            : AXUIElementCreateApplication(item.processIdentifier)
        setTimeout(on: application)
        if usesCachedReferences, let window = item.axWindow {
            setTimeout(on: window)
            return (application, window)
        }

        let windows = copyWindows(from: application)
        guard !windows.isEmpty else {
            return nil
        }
        windows.forEach(setTimeout(on:))

        if let windowID = item.windowID,
           let match = windows.first(where: {
               AXWindowHelpers.integer($0, attribute: "AXWindowNumber") == Int(windowID)
           }) {
            return (application, match)
        }
        if let titleMatch = titleMatch(for: item, in: windows) {
            return (application, titleMatch)
        }
        if let frame = item.frame,
           let frameMatch = windows.first(where: {
               AXWindowHelpers.frame(of: $0)?.displayPilotApproxEquals(frame) == true
           }) {
            return (application, frameMatch)
        }

        return windows.count == 1 ? (application, windows[0]) : nil
    }

    private static func titleMatch(
        for item: WindowSwitcherItem,
        in windows: [AXUIElement]
    ) -> AXUIElement? {
        guard !item.windowTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let matches = windows.filter {
            AXWindowHelpers.copyString($0, attribute: kAXTitleAttribute) == item.windowTitle
        }
        guard let targetFrame = item.frame, matches.count > 1 else {
            return matches.first
        }
        return matches.first {
            AXWindowHelpers.frame(of: $0)?.displayPilotApproxEquals(targetFrame) == true
        } ?? matches.first
    }

    private static func copyWindows(from application: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value)
        guard result == .success else {
            return []
        }
        return AXTypeSafety.elements(from: value) ?? []
    }

    private static func setTimeout(on element: AXUIElement) {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
    }
}
