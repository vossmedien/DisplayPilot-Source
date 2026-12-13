import ApplicationServices
import CoreGraphics
import Foundation

/// Shared, side-effect-only AX primitives for background window transactions.
/// Callers provide immutable screen geometry captured on the main actor.
enum WindowTabGroupAXTransactionSupport {
    private static let messagingTimeout: Float = 0.14
    private static let retryInterval: TimeInterval = 0.008
    private static let writeAttempts = 3

    static func configure(_ window: AXUIElement) {
        AXUIElementSetMessagingTimeout(window, messagingTimeout)
    }

    static func minimizedState(of window: AXUIElement) -> Bool? {
        var rawValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window,
            kAXMinimizedAttribute as CFString,
            &rawValue
        ) == .success else { return nil }
        return rawValue as? Bool
    }

    static func setMinimized(
        _ minimized: Bool,
        window: AXUIElement,
        cancellation: WindowTabGroupAXTransactionCancellation? = nil
    ) -> Bool {
        for attempt in 0..<writeAttempts {
            guard cancellation?.isCancelled != true else { return false }
            if minimizedState(of: window) == minimized { return true }
            guard cancellation?.isCancelled != true else { return false }
            _ = AXWindowHelpers.setBool(
                minimized,
                element: window,
                attribute: kAXMinimizedAttribute
            )
            guard cancellation?.isCancelled != true else { return false }
            if minimizedState(of: window) == minimized { return true }
            if attempt + 1 < writeAttempts {
                Thread.sleep(forTimeInterval: retryInterval)
            }
        }
        return false
    }

    static func applyFrame(
        _ proposedFrame: CGRect,
        to window: AXUIElement,
        referenceFrame: CGRect,
        geometries: [WindowDragSnapScreenGeometry],
        cancellation: WindowTabGroupAXTransactionCancellation? = nil
    ) -> CGRect? {
        guard cancellation?.isCancelled != true else { return nil }
        let targetFrame = WindowRecoveryService.pixelAlignedFrame(proposedFrame)
        let enhancedUIRestoreToken = AXEnhancedUITransactionSupport.suspendIfNeeded(
            for: window
        )
        defer {
            AXEnhancedUITransactionSupport.restore(enhancedUIRestoreToken)
        }
        for attempt in 0..<writeAttempts {
            guard cancellation?.isCancelled != true else { return nil }
            if let observed = frame(
                of: window,
                relativeTo: referenceFrame,
                geometries: geometries
            ), WindowRecoveryService.framesMatch(
                observed,
                targetFrame,
                tolerance: 3
            ) {
                return observed
            }

            writeFrame(
                targetFrame,
                to: window,
                geometries: geometries,
                cancellation: cancellation
            )
            guard cancellation?.isCancelled != true else { return nil }
            if let observed = frame(
                of: window,
                relativeTo: targetFrame,
                geometries: geometries
            ), WindowRecoveryService.framesMatch(
                observed,
                targetFrame,
                tolerance: 6
            ) {
                return observed
            }
            if attempt + 1 < writeAttempts {
                Thread.sleep(forTimeInterval: retryInterval)
            }
        }
        return nil
    }

    static func park(
        _ window: AXUIElement,
        at requestedFrame: CGRect,
        destinationGeometry: WindowDragSnapScreenGeometry,
        displayFrames: [CGRect],
        cancellation: WindowTabGroupAXTransactionCancellation? = nil
    ) -> CGRect? {
        guard cancellation?.isCancelled != true else { return nil }
        let enhancedUIRestoreToken = AXEnhancedUITransactionSupport.suspendIfNeeded(
            for: window
        )
        defer {
            AXEnhancedUITransactionSupport.restore(enhancedUIRestoreToken)
        }
        var origin = WindowRecoveryService.accessibilityOrigin(
            forAppKitFrame: requestedFrame,
            geometry: destinationGeometry
        )
        guard let value = AXValueCreate(.cgPoint, &origin) else { return nil }

        for attempt in 0..<writeAttempts {
            guard cancellation?.isCancelled != true else { return nil }
            _ = AXUIElementSetAttributeValue(
                window,
                kAXPositionAttribute as CFString,
                value
            )
            guard cancellation?.isCancelled != true else { return nil }
            if let rawFrame = AXWindowHelpers.frame(of: window) {
                let observed = WindowRecoveryService.appKitFrame(
                    fromAccessibilityPosition: rawFrame.origin,
                    size: rawFrame.size,
                    geometry: destinationGeometry
                )
                if WindowTabGroupHideoutPlanner.isMateriallyHidden(
                    observed,
                    on: displayFrames
                ), abs(observed.width - requestedFrame.width) <= 6,
                   abs(observed.height - requestedFrame.height) <= 6 {
                    return observed
                }
            }
            if attempt + 1 < writeAttempts {
                Thread.sleep(forTimeInterval: retryInterval)
            }
        }
        return nil
    }

    private static func writeFrame(
        _ frame: CGRect,
        to window: AXUIElement,
        geometries: [WindowDragSnapScreenGeometry],
        cancellation: WindowTabGroupAXTransactionCancellation?
    ) {
        AXWindowFrameWriter.write(
            frame,
            to: window,
            geometries: geometries,
            shouldContinue: { cancellation?.isCancelled != true }
        )
    }

    private static func frame(
        of window: AXUIElement,
        relativeTo referenceFrame: CGRect,
        geometries: [WindowDragSnapScreenGeometry]
    ) -> CGRect? {
        guard let rawFrame = AXWindowHelpers.frame(of: window),
              let geometry = bestGeometry(for: referenceFrame, in: geometries)
        else { return nil }
        return WindowRecoveryService.appKitFrame(
            fromAccessibilityPosition: rawFrame.origin,
            size: rawFrame.size,
            geometry: geometry
        )
    }

    static func bestGeometry(
        for frame: CGRect,
        in geometries: [WindowDragSnapScreenGeometry]
    ) -> WindowDragSnapScreenGeometry? {
        geometries.enumerated().max { first, second in
            let firstArea = intersectionArea(frame, first.element.appKitFrame)
            let secondArea = intersectionArea(frame, second.element.appKitFrame)
            if firstArea != secondArea { return firstArea < secondArea }

            let frameCenter = CGPoint(x: frame.midX, y: frame.midY)
            let firstDistance = squaredDistance(
                frameCenter,
                CGPoint(x: first.element.appKitFrame.midX, y: first.element.appKitFrame.midY)
            )
            let secondDistance = squaredDistance(
                frameCenter,
                CGPoint(x: second.element.appKitFrame.midX, y: second.element.appKitFrame.midY)
            )
            if firstDistance != secondDistance { return firstDistance > secondDistance }
            return first.offset > second.offset
        }?.element
    }

    private static func squaredDistance(
        _ first: CGPoint,
        _ second: CGPoint
    ) -> CGFloat {
        let deltaX = first.x - second.x
        let deltaY = first.y - second.y
        return deltaX * deltaX + deltaY * deltaY
    }

    private static func intersectionArea(
        _ first: CGRect,
        _ second: CGRect
    ) -> CGFloat {
        let intersection = first.intersection(second)
        guard !intersection.isNull, !intersection.isEmpty else { return 0 }
        return intersection.width * intersection.height
    }
}
