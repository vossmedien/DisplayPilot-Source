import AppKit
import ApplicationServices
import Foundation


extension WindowRecoveryService {
    func verifyStableAppliedFrame(
        _ targetFrame: CGRect,
        on window: AXUIElement,
        geometries: [WindowDragSnapScreenGeometry]
    ) async -> Bool {
        let startedAt = CFAbsoluteTimeGetCurrent()
        var matchingSince: TimeInterval?
        var mismatchingSince: TimeInterval?
        var lastMismatchingFrame: CGRect?
        var performedCorrection = false

        while !Task.isCancelled {
            let now = CFAbsoluteTimeGetCurrent()
            guard now - startedAt <= AXGeometryRecoveryPolicy.stableApplicationTimeout else {
                return false
            }

            if let currentFrame = frame(of: window) {
                if Self.framesMatch(
                    currentFrame,
                    targetFrame,
                    tolerance: AXGeometryRecoveryPolicy.writeTolerance
                ) {
                    if matchingSince == nil { matchingSince = now }
                    mismatchingSince = nil
                    lastMismatchingFrame = nil
                    if let matchingSince,
                       now - startedAt >= AXGeometryRecoveryPolicy.minimumStableObservationInterval,
                       now - matchingSince >= AXGeometryRecoveryPolicy.requiredStableInterval {
                        return true
                    }
                } else {
                    matchingSince = nil
                    if let lastMismatchingFrame,
                       Self.framesMatch(
                           currentFrame,
                           lastMismatchingFrame,
                           tolerance: AXGeometryRecoveryPolicy.transitionTolerance
                       ) {
                        if mismatchingSince == nil { mismatchingSince = now }
                    } else {
                        mismatchingSince = now
                    }
                    lastMismatchingFrame = currentFrame

                    if !performedCorrection,
                       now - startedAt >= AXGeometryRecoveryPolicy.earliestStableCorrectionInterval,
                       let stableMismatchStartedAt = mismatchingSince,
                       now - stableMismatchStartedAt >= AXGeometryRecoveryPolicy.requiredMismatchQuiescenceInterval {
                        DisplayPilotLog.windows.info(
                            "Applying one bounded AX geometry correction after native settlement"
                        )
                        writeFrame(targetFrame, to: window, geometries: geometries)
                        performedCorrection = true
                        mismatchingSince = nil
                        lastMismatchingFrame = nil
                    }
                }
            }

            do {
                try await Task.sleep(for: AXGeometryRecoveryPolicy.stablePollDuration)
            } catch {
                return false
            }
        }
        return false
    }

    func writeFrame(
        _ frame: CGRect,
        to window: AXUIElement,
        geometries: [WindowDragSnapScreenGeometry]
    ) {
        AXWindowFrameWriter.write(
            frame,
            to: window,
            geometries: geometries
        )
    }

    func attemptZoomStateRecovery(
        on window: AXUIElement,
        from initialFrame: CGRect
    ) async -> Bool {
        guard performSupportedZoomAction(on: window) else { return false }
        return await waitForGeometryTransition(on: window, from: initialFrame)
    }

    func restorePreRecoveryGeometry(
        _ originalFrame: CGRect,
        on window: AXUIElement,
        geometries: [WindowDragSnapScreenGeometry]
    ) async {
        guard !Task.isCancelled else { return }
        let recoveryFrame = frame(of: window)
        if performSupportedZoomAction(on: window), let recoveryFrame {
            _ = await waitForGeometryTransition(on: window, from: recoveryFrame)
        }
        guard !Task.isCancelled else { return }
        _ = applyFrameUntilObserved(
            originalFrame,
            to: window,
            geometries: geometries
        )
    }

    func performSupportedZoomAction(on window: AXUIElement) -> Bool {
        var zoomButtonValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window,
            kAXZoomButtonAttribute as CFString,
            &zoomButtonValue
        ) == .success,
              let zoomButton = AXTypeSafety.element(from: zoomButtonValue)
        else { return false }

        var actionsValue: CFArray?
        guard AXUIElementCopyActionNames(zoomButton, &actionsValue) == .success,
              let actions = actionsValue as? [String],
              actions.contains(AXGeometryRecoveryPolicy.zoomWindowAction)
        else { return false }

        // Some applications report kAXErrorCannotComplete even though the native
        // action starts. Geometry observation below is therefore authoritative.
        _ = AXUIElementPerformAction(
            zoomButton,
            AXGeometryRecoveryPolicy.zoomWindowAction as CFString
        )
        return true
    }

    func waitForGeometryTransition(
        on window: AXUIElement,
        from initialFrame: CGRect
    ) async -> Bool {
        let startedAt = CFAbsoluteTimeGetCurrent()
        var lastFrame = initialFrame
        var observedChange = false
        var stableSamples = 0

        for _ in 0..<AXGeometryRecoveryPolicy.transitionPollAttempts {
            do {
                try await Task.sleep(for: AXGeometryRecoveryPolicy.transitionPollDuration)
            } catch {
                return false
            }
            guard let currentFrame = frame(of: window) else { continue }

            if !Self.framesMatch(
                currentFrame,
                initialFrame,
                tolerance: AXGeometryRecoveryPolicy.transitionTolerance
            ) {
                observedChange = true
            }

            if observedChange,
               Self.framesMatch(
                   currentFrame,
                   lastFrame,
                   tolerance: AXGeometryRecoveryPolicy.transitionTolerance
               ) {
                stableSamples += 1
                let elapsed = CFAbsoluteTimeGetCurrent() - startedAt
                if stableSamples >= AXGeometryRecoveryPolicy.requiredStableSamples,
                   elapsed >= AXGeometryRecoveryPolicy.minimumTransitionSettleInterval {
                    return true
                }
            } else {
                stableSamples = 0
            }
            lastFrame = currentFrame
        }

        return false
    }

    nonisolated static func pixelAlignedFrame(_ frame: CGRect) -> CGRect {
        CGRect(
            x: frame.origin.x.rounded(),
            y: frame.origin.y.rounded(),
            width: frame.size.width.rounded(),
            height: frame.size.height.rounded()
        )
    }

    nonisolated static func framesMatch(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) <= tolerance &&
            abs(lhs.origin.y - rhs.origin.y) <= tolerance &&
            abs(lhs.size.width - rhs.size.width) <= tolerance &&
            abs(lhs.size.height - rhs.size.height) <= tolerance
    }

    nonisolated static func axIntersectionArea(
        _ first: CGRect,
        _ second: CGRect
    ) -> CGFloat {
        let intersection = first.intersection(second)
        guard !intersection.isNull, !intersection.isEmpty else { return 0 }
        return intersection.width * intersection.height
    }

    nonisolated static func sizesMatch(
        _ lhs: CGSize,
        _ rhs: CGSize,
        tolerance: CGFloat
    ) -> Bool {
        abs(lhs.width - rhs.width) <= tolerance &&
            abs(lhs.height - rhs.height) <= tolerance
    }

    nonisolated static func positionsMatch(
        _ lhs: CGPoint,
        _ rhs: CGPoint,
        tolerance: CGFloat
    ) -> Bool {
        abs(lhs.x - rhs.x) <= tolerance &&
            abs(lhs.y - rhs.y) <= tolerance
    }
}
