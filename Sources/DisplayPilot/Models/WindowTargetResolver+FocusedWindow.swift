import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

extension WindowTargetResolver {
    @MainActor
    static func focusedWindowBeingDragged(
        at appKitPoint: CGPoint,
        permissionChecker: PermissionChecking = SystemPermissionChecker()
    ) -> WindowActionTarget? {
        guard permissionChecker.isAccessibilityTrusted(prompt: false),
              let application = NSWorkspace.shared.frontmostApplication,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              normalized(application.bundleIdentifier) != normalized(Bundle.main.bundleIdentifier)
        else { return nil }

        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, interactionMessagingTimeout)
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedWindowAttribute as CFString,
            &focusedValue
        ) == .success,
              let window = AXTypeSafety.element(from: focusedValue),
              isStandardWindow(window),
              let appKitFrame = appKitFrame(of: window),
              appKitFrame.contains(appKitPoint),
              (0...56).contains(appKitFrame.maxY - appKitPoint.y),
              let windowID = focusedWindowID(
                  window,
                  processIdentifier: application.processIdentifier
              )
        else { return nil }

        let descriptor = WindowSwitcherProcessDescriptor(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            launchDate: application.launchDate
        )
        return WindowActionTarget(
            windowID: windowID,
            processIdentifier: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            processGeneration: WindowSwitcherProcessGenerationRegistry.shared.generation(for: descriptor),
            frame: appKitFrame,
            applicationName: application.localizedName ?? "",
            windowTitle: AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute) ?? ""
        )
    }

    @MainActor
    static func focusedWindowID(
        _ window: AXUIElement,
        processIdentifier: pid_t
    ) -> CGWindowID? {
        let rawWindows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []
        let visibleOwnerPIDByWindowID = Dictionary(
            rawWindows.compactMap { rawWindow -> (CGWindowID, pid_t)? in
                guard let windowID = number(rawWindow[kCGWindowNumber as String])?.uint32Value,
                      let ownerPID = number(rawWindow[kCGWindowOwnerPID as String])?.int32Value
                else { return nil }
                return (windowID, ownerPID)
            },
            uniquingKeysWith: { firstOwner, _ in firstOwner }
        )
        if let directWindowID = AXWindowIdentifierResolver.resolvedWindowID(
            axWindowNumber: AXWindowHelpers.integer(window, attribute: "AXWindowNumber"),
            axWindow: window,
            processIdentifier: processIdentifier,
            visibleOwnerPIDByWindowID: visibleOwnerPIDByWindowID
        ) {
            return directWindowID
        }

        guard let expectedFrame = AXWindowHelpers.frame(of: window),
              !rawWindows.isEmpty
        else { return nil }

        let expectedTitle = normalized(
            AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute)
        )
        let candidates = rawWindows.compactMap { rawWindow -> (CGWindowID, String?)? in
            guard number(rawWindow[kCGWindowLayer as String])?.intValue == 0,
                  number(rawWindow[kCGWindowOwnerPID as String])?.int32Value == processIdentifier,
                  let identifier = number(rawWindow[kCGWindowNumber as String])?.uint32Value,
                  let bounds = rawWindow[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  WindowRecoveryService.framesMatch(frame, expectedFrame, tolerance: 10)
            else { return nil }
            return (identifier, normalized(rawWindow[kCGWindowName as String] as? String))
        }
        if let expectedTitle {
            let titleMatches = candidates.filter { $0.1 == expectedTitle }
            if titleMatches.count == 1 { return titleMatches[0].0 }
        }
        return candidates.count == 1 ? candidates[0].0 : nil
    }
}

