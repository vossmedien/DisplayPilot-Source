import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

extension WindowTargetResolver {
    @MainActor
    static func liveSnapshot(
        _ rawWindow: [String: Any],
        appKitPoint: CGPoint,
        quartzPoint: CGPoint,
        geometries: [WindowDragSnapScreenGeometry]
    ) -> WindowTargetCandidate? {
        guard number(rawWindow[kCGWindowLayer as String])?.intValue == 0,
              let windowID = number(rawWindow[kCGWindowNumber as String])?.uint32Value,
              let processIdentifier = number(rawWindow[kCGWindowOwnerPID as String])?.int32Value,
              processIdentifier > 0,
              processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let boundsDictionary = rawWindow[kCGWindowBounds as String] as? [String: Any],
              let quartzFrame = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
              quartzFrame.contains(quartzPoint),
              let application = NSRunningApplication(processIdentifier: processIdentifier),
              normalized(application.bundleIdentifier) != normalized(Bundle.main.bundleIdentifier)
        else { return nil }

        let descriptor = WindowSwitcherProcessDescriptor(
            processIdentifier: processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            launchDate: application.launchDate
        )
        let generation = WindowSwitcherProcessGenerationRegistry.shared.generation(for: descriptor)
        let appElement = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, interactionMessagingTimeout)
        guard let window = matchingAXWindow(
            in: copyWindows(from: appElement),
            windowID: windowID,
            expectedQuartzFrame: quartzFrame,
            expectedTitle: rawWindow[kCGWindowName as String] as? String ?? ""
        ),
              isStandardWindow(window),
              let frame = appKitFrame(of: window),
              frame.contains(appKitPoint),
              let target = WindowActionTarget(
                  windowID: windowID,
                  processIdentifier: processIdentifier,
                  bundleIdentifier: application.bundleIdentifier,
                  processGeneration: generation,
                  frame: frame,
                  applicationName: application.localizedName ?? "",
                  windowTitle: AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute) ?? ""
              )
        else { return nil }

        return WindowTargetCandidate(
            target: target,
            stackingIndex: 0,
            isStandardWindow: true,
            isTitleBarHit: isTitleBarHit(
                application: appElement,
                window: window,
                appKitPoint: appKitPoint,
                quartzPoint: quartzPoint,
                windowFrame: frame
            ),
            isDisplayPilotOverlay: false
        )
    }

    private static func isTitleBarHit(
        application: AXUIElement,
        window: AXUIElement,
        appKitPoint: CGPoint,
        quartzPoint: CGPoint,
        windowFrame: CGRect
    ) -> Bool {
        let distanceFromWindowTop = windowFrame.maxY - appKitPoint.y
        let isInsideGeometricTitleBar = distanceFromWindowTop >= 0 &&
            distanceFromWindowTop <= 48
        var hitElement: AXUIElement?
        let hitResult = AXUIElementCopyElementAtPosition(
            application,
            Float(quartzPoint.x),
            Float(quartzPoint.y),
            &hitElement
        )
        if hitResult == .success, let hitElement {
            var current: AXUIElement? = hitElement
            for _ in 0..<8 {
                guard let element = current else { break }
                if AXWindowHelpers.copyString(element, attribute: kAXRoleAttribute) == "AXTitleBar" {
                    return true
                }
                if CFEqual(element, window) {
                    return isInsideGeometricTitleBar
                }
                var parentValue: CFTypeRef?
                guard AXUIElementCopyAttributeValue(
                    element,
                    kAXParentAttribute as CFString,
                    &parentValue
                ) == .success else { break }
                current = AXTypeSafety.element(from: parentValue)
            }
        }
        // Several Chromium/Electron windows expose toolbar descendants without
        // a stable AXTitleBar ancestor. Keep the compatibility boundary to the
        // native title-bar band; the caller additionally requires a bound window
        // drag, a minimum distance, a stable hover and release-time revalidation.
        return isInsideGeometricTitleBar
    }
}

