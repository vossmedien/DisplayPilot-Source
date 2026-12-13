import AppKit
import ApplicationServices
import Foundation

extension WindowRecoveryService {
    func isAccessibilityTrusted(prompt: Bool) -> Bool {
        let options = [
            "AXTrustedCheckOptionPrompt": prompt
        ] as CFDictionary

        return AXIsProcessTrustedWithOptions(options)
    }

    func move(_ window: AXUIElement, from frame: CGRect, into targetFrame: CGRect, index: Int) -> Bool {
        let maxWidth = max(480, targetFrame.width - 80)
        let maxHeight = max(320, targetFrame.height - 80)
        let newSize = CGSize(
            width: min(frame.width, maxWidth),
            height: min(frame.height, maxHeight)
        )
        let offset = CGFloat((index % 8) * 28)
        let newFrame = CGRect(
            x: targetFrame.minX + 40 + offset,
            y: targetFrame.minY + 40 + offset,
            width: newSize.width,
            height: newSize.height
        )
        return apply(frame: newFrame, to: window)
    }

    func apply(frame proposedFrame: CGRect, to window: AXUIElement) -> Bool {
        let targetFrame = Self.pixelAlignedFrame(proposedFrame)
        let geometries = WindowDragSnapScreenGeometry.current()
        let originalFrame = frame(of: window)
        AXUIElementSetMessagingTimeout(window, 0.2)

        if applyFrameUntilObserved(
            targetFrame,
            to: window,
            geometries: geometries
        ) {
            return true
        }

        guard let originalFrame,
              let rejectedFrame = frame(of: window)
        else { return false }
        let sizeWriteWasIgnored = Self.sizesMatch(
            rejectedFrame.size,
            originalFrame.size,
            tolerance: AXGeometryRecoveryPolicy.writeTolerance
        )
        let positionWriteWasIgnored = Self.positionsMatch(
            rejectedFrame.origin,
            originalFrame.origin,
            tolerance: AXGeometryRecoveryPolicy.writeTolerance
        )
        let targetRequiresSizeChange = !Self.sizesMatch(
            rejectedFrame.size,
            targetFrame.size,
            tolerance: AXGeometryRecoveryPolicy.writeTolerance
        )
        let targetRequiresPositionChange = !Self.positionsMatch(
            rejectedFrame.origin,
            targetFrame.origin,
            tolerance: AXGeometryRecoveryPolicy.writeTolerance
        )
        guard (sizeWriteWasIgnored && targetRequiresSizeChange) ||
                (positionWriteWasIgnored && targetRequiresPositionChange)
        else { return false }

        DisplayPilotLog.windows.info(
            "AX geometry write was ignored; attempting native zoom-state recovery"
        )
        guard attemptZoomStateRecovery(on: window, from: rejectedFrame) else {
            DisplayPilotLog.windows.error(
                "Native zoom-state recovery did not reach stable geometry"
            )
            return false
        }

        if applyFrameUntilObserved(
            targetFrame,
            to: window,
            geometries: geometries
        ) {
            DisplayPilotLog.windows.info(
                "AX geometry converged after native zoom-state recovery"
            )
            return true
        }

        DisplayPilotLog.windows.error(
            "AX geometry remained rejected after native zoom-state recovery"
        )
        restorePreRecoveryGeometry(
            originalFrame,
            on: window,
            geometries: geometries
        )
        return false
    }

    /// Applies a frame with bounded Accessibility writes only.
    ///
    /// Container-tab transitions must never toggle the foreign application's
    /// native zoom state: that can animate after the tab switch has completed
    /// and makes the shared slot appear to resize by itself. This path performs
    /// the same write/readback contract as `apply(frame:to:)`, but deliberately
    /// omits zoom-state recovery and reports the final observation when an app
    /// rejects the requested geometry.
    func applyContainerFrame(frame proposedFrame: CGRect, to window: AXUIElement) -> Bool {
        let targetFrame = Self.pixelAlignedFrame(proposedFrame)
        let geometries = WindowDragSnapScreenGeometry.current()
        let originalFrame = frame(of: window)
        AXUIElementSetMessagingTimeout(window, 0.35)
        let enhancedUIRestoreToken = suspendEnhancedUserInterfaceIfNeeded(
            for: window
        )
        defer {
            restoreEnhancedUserInterface(enhancedUIRestoreToken)
        }

        if applyFrameUntilObserved(
            targetFrame,
            to: window,
            geometries: geometries
        ) {
            return true
        }

        let observedFrame = frame(of: window)
        let accessibilityPosition = copyPoint(
            window,
            attribute: kAXPositionAttribute
        )
        let accessibilitySize = copySize(
            window,
            attribute: kAXSizeAttribute
        )
        var sizeIsSettable = DarwinBoolean(false)
        let sizeSettableResult = AXUIElementIsAttributeSettable(
            window,
            kAXSizeAttribute as CFString,
            &sizeIsSettable
        )
        var positionIsSettable = DarwinBoolean(false)
        let positionSettableResult = AXUIElementIsAttributeSettable(
            window,
            kAXPositionAttribute as CFString,
            &positionIsSettable
        )
        DisplayPilotLog.windows.error(
            "Container frame rejected original=\(String(describing: originalFrame), privacy: .public) requested=\(String(describing: targetFrame), privacy: .public) observed=\(String(describing: observedFrame), privacy: .public) axPosition=\(String(describing: accessibilityPosition), privacy: .public) axSize=\(String(describing: accessibilitySize), privacy: .public) sizeSettable=\(sizeIsSettable.boolValue, privacy: .public) sizeQuery=\(sizeSettableResult.rawValue, privacy: .public) positionSettable=\(positionIsSettable.boolValue, privacy: .public) positionQuery=\(positionSettableResult.rawValue, privacy: .public) enhancedUISuspended=\(enhancedUIRestoreToken != nil, privacy: .public)"
        )
        return false
    }

    /// Applies a user-visible snap target without fighting the native drag or
    /// resize transition. The window is allowed to become quiescent before the
    /// first write, then receives at most one bounded correction. This keeps a
    /// rejected AX write recoverable without producing a stream of visible
    /// late resizes in applications such as Chrome.
    func applyStable(frame proposedFrame: CGRect, to window: AXUIElement) async -> Bool {
        let targetFrame = Self.pixelAlignedFrame(proposedFrame)
        let geometries = WindowDragSnapScreenGeometry.current()
        AXUIElementSetMessagingTimeout(window, 0.2)
        let enhancedUIRestoreToken = suspendEnhancedUserInterfaceIfNeeded(
            for: window
        )
        defer {
            restoreEnhancedUserInterface(enhancedUIRestoreToken)
        }

        // A user-visible snap is one monotonic transaction: wait for the native
        // drag to settle, write the requested frame, permit one bounded
        // correction, then stop. Toggling the foreign app's zoom button as a
        // fallback can animate hundreds of milliseconds later and made Chrome
        // appear to resize itself after DisplayPilot had already finished.
        return await applyFrameUntilStablyObserved(
            targetFrame,
            to: window,
            geometries: geometries
        )
    }

    func apply(position: CGPoint, to window: AXUIElement) -> Bool {
        let size = frame(of: window)?.size ?? .zero
        let appKitFrame = CGRect(origin: position, size: size)
        let geometries = WindowDragSnapScreenGeometry.current()
        AXUIElementSetMessagingTimeout(window, 0.2)

        for attempt in 0..<3 {
            _ = setPosition(appKitFrame, on: window, geometries: geometries)
            if let currentFrame = frame(of: window),
               abs(currentFrame.minX - position.x) <= 6,
               abs(currentFrame.minY - position.y) <= 6 {
                return true
            }
            if attempt < 2 {
                Thread.sleep(forTimeInterval: 0.015)
            }
        }

        return false
    }

    func copyWindows(from appElement: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)

        guard result == .success,
              let windows = value as? [AXUIElement]
        else {
            return []
        }

        return windows
    }

}
