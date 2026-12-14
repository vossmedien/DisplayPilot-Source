import AppKit
import ApplicationServices
import Foundation


extension WindowRecoveryService {
    func setPosition(
        _ frame: CGRect,
        on window: AXUIElement,
        geometries: [WindowDragSnapScreenGeometry]
    ) -> Bool {
        var origin = Self.accessibilityOrigin(forAppKitFrame: frame, geometries: geometries)
        guard let positionValue = AXValueCreate(.cgPoint, &origin) else {
            return false
        }

        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue) == .success
    }

    func setSize(_ size: CGSize, on window: AXUIElement) -> Bool {
        var size = size
        guard let sizeValue = AXValueCreate(.cgSize, &size) else {
            return false
        }

        return AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue) == .success
    }

    func applyFrameUntilObserved(
        _ targetFrame: CGRect,
        to window: AXUIElement,
        geometries: [WindowDragSnapScreenGeometry]
    ) -> Bool {
        for _ in 0..<AXGeometryRecoveryPolicy.writeAttempts {
            if let currentFrame = frame(of: window),
               Self.framesMatch(
                   currentFrame,
                   targetFrame,
                   tolerance: AXGeometryRecoveryPolicy.writeTolerance
               ) {
                return true
            }

            writeFrame(targetFrame, to: window, geometries: geometries)

            if let currentFrame = frame(of: window),
               Self.framesMatch(
                   currentFrame,
                   targetFrame,
                   tolerance: AXGeometryRecoveryPolicy.writeTolerance
               ) {
                return true
            }

            // This is a synchronous compatibility path used by a few legacy
            // commands. Do not stall the main actor between retries. Gesture
            // driven placement uses `applyFrameUntilStablyObserved`, which
            // performs the same observation asynchronously.
        }

        // Setter success is not geometry success. Callers only receive true after
        // the requested frame has been observed from the target application.
        return false
    }

    func applyFrameUntilStablyObserved(
        _ targetFrame: CGRect,
        to window: AXUIElement,
        geometries: [WindowDragSnapScreenGeometry]
    ) async -> Bool {
        guard await waitForGeometryQuiescence(on: window), !Task.isCancelled else { return false }

        writeFrame(targetFrame, to: window, geometries: geometries)
        return await verifyStableAppliedFrame(
            targetFrame,
            on: window,
            geometries: geometries
        )
    }

    func waitForGeometryQuiescence(on window: AXUIElement) async -> Bool {
        let startedAt = CFAbsoluteTimeGetCurrent()
        var lastFrame: CGRect?
        var unchangedSince: TimeInterval?

        while !Task.isCancelled {
            let now = CFAbsoluteTimeGetCurrent()
            if now - startedAt >= AXGeometryRecoveryPolicy.preWriteQuiescenceTimeout {
                return false
            }

            if let currentFrame = frame(of: window) {
                if let lastFrame,
                   Self.framesMatch(
                       currentFrame,
                       lastFrame,
                       tolerance: AXGeometryRecoveryPolicy.transitionTolerance
                   ) {
                    if unchangedSince == nil { unchangedSince = now }
                } else {
                    unchangedSince = now
                }
                lastFrame = currentFrame

                if let unchangedSince,
                   now - unchangedSince >= AXGeometryRecoveryPolicy.preWriteRequiredQuietInterval {
                    return true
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

}
