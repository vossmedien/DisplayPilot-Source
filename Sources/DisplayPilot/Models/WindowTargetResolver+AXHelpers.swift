import AppKit
import ApplicationServices
import Foundation

extension WindowTargetResolver {
    static func copyWindows(from application: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application,
            kAXWindowsAttribute as CFString,
            &value
        ) == .success else { return [] }
        let windows = AXTypeSafety.elements(from: value) ?? []
        windows.forEach {
            AXUIElementSetMessagingTimeout($0, interactionMessagingTimeout)
        }
        return windows
    }

    static func isStandardWindow(_ window: AXUIElement) -> Bool {
        guard AXWindowHelpers.copyString(window, attribute: kAXRoleAttribute) == kAXWindowRole else {
            return false
        }
        let subrole = AXWindowHelpers.copyString(window, attribute: kAXSubroleAttribute)
        return subrole == nil || subrole == kAXStandardWindowSubrole
    }

    @MainActor
    static func appKitFrame(of window: AXUIElement) -> CGRect? {
        guard let quartzFrame = AXWindowHelpers.frame(of: window) else { return nil }
        return WindowRecoveryService.appKitFrame(
            fromAccessibilityPosition: quartzFrame.origin,
            size: quartzFrame.size,
            geometries: WindowDragSnapScreenGeometry.current()
        )
    }

    static func number(_ value: Any?) -> NSNumber? {
        value as? NSNumber
    }

    static func normalized(_ value: String?) -> String? {
        let normalized = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized?.isEmpty == false ? normalized : nil
    }

    /// `AXWindowNumber` is not exposed by every macOS app. Prefer it when it is
    /// available, then fall back to a unique title/frame match against the exact
    /// topmost CG window. Ambiguous matches deliberately fail closed.
    @MainActor
    static func matchingAXWindow(
        in windows: [AXUIElement],
        windowID: CGWindowID,
        expectedQuartzFrame: CGRect,
        expectedTitle: String
    ) -> AXUIElement? {
        if let numbered = windows.first(where: {
            AXWindowHelpers.integer($0, attribute: "AXWindowNumber") == Int(windowID)
        }) {
            return numbered
        }

        let frameMatches = windows.filter { window in
            guard isStandardWindow(window),
                  let frame = AXWindowHelpers.frame(of: window)
            else { return false }
            return WindowRecoveryService.framesMatch(frame, expectedQuartzFrame, tolerance: 8)
        }
        let normalizedExpectedTitle = normalized(expectedTitle)
        if let normalizedExpectedTitle {
            let titleMatches = frameMatches.filter {
                normalized(AXWindowHelpers.copyString($0, attribute: kAXTitleAttribute)) == normalizedExpectedTitle
            }
            if titleMatches.count == 1 {
                return titleMatches[0]
            }
        }
        return frameMatches.count == 1 ? frameMatches[0] : nil
    }

    /// Resolves a previously bound target even when its app omits
    /// `AXWindowNumber`. Prefer a unique live AX-to-CG window-number mapping so
    /// mutable browser/document titles do not invalidate the target. The legacy
    /// title/frame fallback remains fail closed when no live mapping is possible.
    @MainActor
    static func matchingAXWindow(
        in windows: [AXUIElement],
        target: WindowActionTarget,
        expectedAppKitFrame: CGRect,
        frameTolerance: CGFloat
    ) -> AXUIElement? {
        if let numbered = windows.first(where: {
            AXWindowHelpers.integer($0, attribute: "AXWindowNumber") == Int(target.windowID)
        }) {
            return numbered
        }

        let liveIdentifierMatches = windows.filter { window in
            guard isStandardWindow(window) else { return false }
            return focusedWindowID(
                window,
                processIdentifier: target.processIdentifier
            ) == target.windowID
        }
        if liveIdentifierMatches.count == 1 {
            return liveIdentifierMatches[0]
        }

        let matches = windows.filter { window in
            guard isStandardWindow(window),
                  let frame = appKitFrame(of: window),
                  WindowRecoveryService.framesMatch(
                      frame,
                      expectedAppKitFrame,
                      tolerance: frameTolerance
                  )
            else { return false }
            let title = AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute) ?? ""
            let fingerprint = WindowRecoveryService.stableTitleHash(
                title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            )
            return fingerprint == target.titleFingerprint
        }
        return matches.count == 1 ? matches[0] : nil
    }
}
