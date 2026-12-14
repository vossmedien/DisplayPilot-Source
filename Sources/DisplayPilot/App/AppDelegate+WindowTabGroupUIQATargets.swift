import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

extension AppDelegate {
    func windowTabSeedTargets(
        bundleIdentifier: String
    ) -> [WindowActionTarget] {
        guard let application = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == bundleIdentifier && !$0.isTerminated
        }) else { return [] }
        let geometries = WindowDragSnapScreenGeometry.current()
        let rawWindows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []
        return rawWindows.compactMap { rawWindow in
            guard WindowTargetResolver.number(
                rawWindow[kCGWindowLayer as String]
            )?.intValue == 0,
                  WindowTargetResolver.number(
                      rawWindow[kCGWindowOwnerPID as String]
                  )?.int32Value == application.processIdentifier,
                  let bounds = rawWindow[kCGWindowBounds as String] as? [String: Any],
                  let quartzFrame = CGRect(
                      dictionaryRepresentation: bounds as CFDictionary
                  ),
                  quartzFrame.width >= 120,
                  quartzFrame.height >= 80
            else { return nil }
            let appKitFrame = WindowRecoveryService.appKitFrame(
                fromAccessibilityPosition: quartzFrame.origin,
                size: quartzFrame.size,
                geometries: geometries
            )
            let inset = min(18, max(8, quartzFrame.height / 4))
            let appKitPoint = CGPoint(x: appKitFrame.midX, y: appKitFrame.maxY - inset)
            let quartzPoint = CGPoint(x: quartzFrame.midX, y: quartzFrame.minY + inset)
            return WindowTargetResolver.liveSnapshot(
                rawWindow,
                appKitPoint: appKitPoint,
                quartzPoint: quartzPoint,
                geometries: geometries
            )?.target
        }
    }
}

