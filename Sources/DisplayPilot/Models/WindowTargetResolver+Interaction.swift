import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

extension WindowTargetResolver {
    @MainActor
    static func target(
        at appKitPoint: CGPoint,
        permissionChecker: PermissionChecking = SystemPermissionChecker()
    ) -> WindowActionTarget? {
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else { return nil }
        let geometries = WindowDragSnapScreenGeometry.current()
        let quartzPoint = WindowDragSnapCoordinateMapper.quartzPoint(
            fromAppKit: appKitPoint,
            geometries: geometries
        )
        guard let rawWindows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        for rawWindow in rawWindows {
            guard isPotentialBlockingWindow(
                rawWindow,
                at: quartzPoint,
                currentProcessIdentifier: ProcessInfo.processInfo.processIdentifier
            ) else { continue }
            guard let snapshot = liveSnapshot(
                rawWindow,
                appKitPoint: appKitPoint,
                quartzPoint: quartzPoint,
                geometries: geometries
            ) else {
                // The first foreign layer-0 window hit is the visual owner of the point.
                // If AX cannot map it reliably, never fall through to a covered window.
                return nil
            }
            return snapshot.isTitleBarHit ? snapshot.target : nil
        }
        return nil
    }

    nonisolated static func isPotentialBlockingWindow(
        _ rawWindow: [String: Any],
        at quartzPoint: CGPoint,
        currentProcessIdentifier: pid_t
    ) -> Bool {
        guard number(rawWindow[kCGWindowLayer as String])?.intValue == 0,
              number(rawWindow[kCGWindowNumber as String])?.uint32Value != nil,
              let processIdentifier = number(rawWindow[kCGWindowOwnerPID as String])?.int32Value,
              processIdentifier > 0,
              processIdentifier != currentProcessIdentifier,
              let boundsDictionary = rawWindow[kCGWindowBounds as String] as? [String: Any],
              let quartzFrame = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary)
        else { return false }
        return quartzFrame.contains(quartzPoint)
    }

    @MainActor
    static func revalidate(_ target: WindowActionTarget) -> ResolvedWindowActionTarget? {
        resolveLiveTarget(
            target,
            expectedFrame: target.frameFingerprint,
            frameTolerance: 24
        ) {
            identitiesMatch(original: target, refreshed: $0)
        }
    }

    @MainActor
    static func revalidateStableIdentity(
        _ target: WindowActionTarget
    ) -> ResolvedWindowActionTarget? {
        resolveLiveTarget(
            target,
            expectedFrame: target.frameFingerprint,
            frameTolerance: 160
        ) {
            stableIdentityMatches(original: target, refreshed: $0)
        }
    }

    @MainActor
    static func revalidateAfterDrag(
        _ target: WindowActionTarget,
        pointerDelta: CGVector
    ) -> ResolvedWindowActionTarget? {
        let expectedFrame = target.frameFingerprint.offsetBy(
            dx: pointerDelta.dx,
            dy: pointerDelta.dy
        )
        return resolveLiveTarget(
            target,
            expectedFrame: expectedFrame,
            frameTolerance: 36
        ) {
            identitiesMatchAfterDrag(
                original: target,
                refreshed: $0,
                pointerDelta: pointerDelta
            )
        }
    }

    @MainActor
    static func revalidateFocusedWindowDuringDrag(
        _ target: WindowActionTarget
    ) -> ResolvedWindowActionTarget? {
        guard let application = NSRunningApplication(
            processIdentifier: target.processIdentifier
        ),
              normalized(application.bundleIdentifier) == target.bundleIdentifier
        else { return nil }

        let descriptor = WindowSwitcherProcessDescriptor(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            launchDate: application.launchDate
        )
        guard WindowSwitcherProcessGenerationRegistry.shared.matches(
            descriptor: descriptor,
            generation: target.processGeneration
        ) else { return nil }

        let applicationElement = AXUIElementCreateApplication(target.processIdentifier)
        AXUIElementSetMessagingTimeout(applicationElement, interactionMessagingTimeout)
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            applicationElement,
            kAXFocusedWindowAttribute as CFString,
            &focusedValue
        ) == .success,
              let window = AXTypeSafety.element(from: focusedValue),
              isStandardWindow(window),
              focusedWindowID(window, processIdentifier: target.processIdentifier) == target.windowID,
              let frame = appKitFrame(of: window),
              abs(frame.width - target.frameFingerprint.width) <= 12,
              abs(frame.height - target.frameFingerprint.height) <= 12,
              let refreshed = WindowActionTarget(
                  windowID: target.windowID,
                  processIdentifier: target.processIdentifier,
                  bundleIdentifier: application.bundleIdentifier,
                  processGeneration: target.processGeneration,
                  frame: frame,
                  applicationName: application.localizedName ?? target.applicationName,
                  windowTitle: AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute) ?? ""
              )
        else { return nil }

        return ResolvedWindowActionTarget(target: refreshed, window: window)
    }

    /// A shake HUD is presentation-only until mouse-up. Verifying the process
    /// generation here is sufficient for displaying its cached identity; the
    /// eventual action still performs the complete AX window revalidation.
    @MainActor
    static func hasLiveProcessIdentity(_ target: WindowActionTarget) -> Bool {
        guard let application = NSRunningApplication(
            processIdentifier: target.processIdentifier
        ),
              normalized(application.bundleIdentifier) == target.bundleIdentifier
        else { return false }

        return WindowSwitcherProcessGenerationRegistry.shared.matches(
            descriptor: WindowSwitcherProcessDescriptor(
                processIdentifier: application.processIdentifier,
                bundleIdentifier: application.bundleIdentifier,
                launchDate: application.launchDate
            ),
            generation: target.processGeneration
        )
    }

    @MainActor
    private static func resolveLiveTarget(
        _ target: WindowActionTarget,
        expectedFrame: CGRect,
        frameTolerance: CGFloat,
        identityMatches: (WindowActionTarget) -> Bool
    ) -> ResolvedWindowActionTarget? {
        guard let application = NSRunningApplication(
            processIdentifier: target.processIdentifier
        ),
              normalized(application.bundleIdentifier) == target.bundleIdentifier
        else { return nil }

        let descriptor = WindowSwitcherProcessDescriptor(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            launchDate: application.launchDate
        )
        guard WindowSwitcherProcessGenerationRegistry.shared.matches(
            descriptor: descriptor,
            generation: target.processGeneration
        ) else { return nil }

        let appElement = AXUIElementCreateApplication(target.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, interactionMessagingTimeout)
        guard let window = matchingAXWindow(
            in: copyWindows(from: appElement),
            target: target,
            expectedAppKitFrame: expectedFrame,
            frameTolerance: frameTolerance
        ),
              isStandardWindow(window),
              let frame = appKitFrame(of: window),
              let refreshed = WindowActionTarget(
                  windowID: target.windowID,
                  processIdentifier: target.processIdentifier,
                  bundleIdentifier: application.bundleIdentifier,
                  processGeneration: target.processGeneration,
                  frame: frame,
                  applicationName: application.localizedName ?? target.applicationName,
                  windowTitle: AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute) ?? ""
              ),
              identityMatches(refreshed)
        else { return nil }

        return ResolvedWindowActionTarget(target: refreshed, window: window)
    }
}
