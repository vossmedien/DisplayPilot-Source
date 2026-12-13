import AppKit
import CoreGraphics
import Foundation

enum WindowTabGroupWindowServerSnapshot {
    @MainActor
    static func frame(windowID: CGWindowID) -> CGRect? {
        guard let rawWindow = (CGWindowListCopyWindowInfo(
            [.optionIncludingWindow, .excludeDesktopElements],
            windowID
        ) as? [[String: Any]])?.first,
              (rawWindow[kCGWindowNumber as String] as? NSNumber)?.uint32Value == windowID,
              let bounds = rawWindow[kCGWindowBounds as String] as? [String: Any],
              let quartzFrame = CGRect(
                  dictionaryRepresentation: bounds as CFDictionary
              ),
              quartzFrame.width > 0,
              quartzFrame.height > 0
        else { return nil }

        return WindowRecoveryService.appKitFrame(
            fromAccessibilityPosition: quartzFrame.origin,
            size: quartzFrame.size,
            geometries: WindowDragSnapScreenGeometry.current()
        )
    }

    @MainActor
    static func isOnScreen(windowID: CGWindowID) -> Bool {
        guard let rawWindow = (CGWindowListCopyWindowInfo(
            [.optionIncludingWindow],
            windowID
        ) as? [[String: Any]])?.first,
              (rawWindow[kCGWindowNumber as String] as? NSNumber)?.uint32Value == windowID
        else { return false }
        return (rawWindow[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue == true
    }

    /// Returns the window that would receive a mouse-down at `appKitPoint`,
    /// skipping DisplayPilot's own chrome (strip, overlays, HUDs). Geometry
    /// alone cannot tell a stack member from another window lying on top of
    /// its title bar; binding the strip to such a drag would move the stack
    /// with the wrong window and block the merge of that window.
    @MainActor
    static func frontmostForeignWindowNumber(at appKitPoint: CGPoint) -> CGWindowID? {
        let ownWindowNumbers = Set(NSApp.windows.map(\.windowNumber).filter { $0 > 0 })
        var below = 0
        for _ in 0..<(ownWindowNumbers.count + 1) {
            let number = NSWindow.windowNumber(at: appKitPoint, belowWindowWithWindowNumber: below)
            guard number > 0 else { return nil }
            guard ownWindowNumbers.contains(number) else { return CGWindowID(number) }
            below = number
        }
        return nil
    }
}
