import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

extension WindowTargetResolver {
    /// Fast, read-only hit test for global mouse-down handling. The returned
    /// identity comes from the compositor and must still be AX-revalidated
    /// before any mutation is performed.
    @MainActor
    static func geometricTitleBarTarget(
        at appKitPoint: CGPoint
    ) -> WindowActionTarget? {
        geometricTitleBarTarget(
            at: appKitPoint,
            excludingWindowID: nil
        )
    }

    @MainActor
    static func titleBarTargetBelow(
        _ excludedTarget: WindowActionTarget,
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
            if number(rawWindow[kCGWindowNumber as String])?.uint32Value == excludedTarget.windowID {
                continue
            }
            guard let snapshot = liveSnapshot(
                rawWindow,
                appKitPoint: appKitPoint,
                quartzPoint: quartzPoint,
                geometries: geometries
            ) else {
                return nil
            }
            guard !stableIdentityMatches(original: excludedTarget, refreshed: snapshot.target) else {
                continue
            }
            return snapshot.isTitleBarHit ? snapshot.target : nil
        }
        return nil
    }

    @MainActor
    private static func geometricTitleBarTarget(
        at appKitPoint: CGPoint,
        excludingWindowID: CGWindowID?
    ) -> WindowActionTarget? {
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
            guard let windowID = number(rawWindow[kCGWindowNumber as String])?.uint32Value else {
                return nil
            }
            if windowID == excludingWindowID { continue }
            guard let processIdentifier = number(
                rawWindow[kCGWindowOwnerPID as String]
            )?.int32Value,
                  let bounds = rawWindow[kCGWindowBounds as String] as? [String: Any],
                  let quartzFrame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  let application = NSRunningApplication(processIdentifier: processIdentifier)
            else { return nil }

            let appKitFrame = WindowRecoveryService.appKitFrame(
                fromAccessibilityPosition: quartzFrame.origin,
                size: quartzFrame.size,
                geometries: geometries
            )
            guard (0...48).contains(appKitFrame.maxY - appKitPoint.y) else { return nil }
            let descriptor = WindowSwitcherProcessDescriptor(
                processIdentifier: processIdentifier,
                bundleIdentifier: application.bundleIdentifier,
                launchDate: application.launchDate
            )
            return WindowActionTarget(
                windowID: windowID,
                processIdentifier: processIdentifier,
                bundleIdentifier: application.bundleIdentifier,
                processGeneration: WindowSwitcherProcessGenerationRegistry.shared.generation(
                    for: descriptor
                ),
                frame: appKitFrame,
                applicationName: application.localizedName ?? "",
                windowTitle: rawWindow[kCGWindowName as String] as? String ?? ""
            )
        }
        return nil
    }
}
