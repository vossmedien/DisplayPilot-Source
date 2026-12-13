import ApplicationServices
import CoreGraphics
import Foundation

extension WindowRecoveryService {
    nonisolated static func appKitFrame(
        fromAccessibilityPosition position: CGPoint,
        size: CGSize,
        geometries: [WindowDragSnapScreenGeometry]
    ) -> CGRect {
        let topLeft = WindowDragSnapCoordinateMapper.appKitPoint(
            fromQuartz: position,
            geometries: geometries
        )
        return CGRect(
            x: topLeft.x,
            y: topLeft.y - size.height,
            width: size.width,
            height: size.height
        )
    }

    nonisolated static func appKitFrame(
        fromAccessibilityPosition position: CGPoint,
        size: CGSize,
        geometry: WindowDragSnapScreenGeometry
    ) -> CGRect {
        let topLeft = CGPoint(
            x: geometry.appKitFrame.minX + position.x - geometry.quartzFrame.minX,
            y: geometry.appKitFrame.maxY - (position.y - geometry.quartzFrame.minY)
        )
        return CGRect(
            x: topLeft.x,
            y: topLeft.y - size.height,
            width: size.width,
            height: size.height
        )
    }

    nonisolated static func accessibilityOrigin(
        forAppKitFrame frame: CGRect,
        geometries: [WindowDragSnapScreenGeometry]
    ) -> CGPoint {
        WindowDragSnapCoordinateMapper.quartzPoint(
            fromAppKit: CGPoint(x: frame.minX, y: frame.maxY),
            geometries: geometries
        )
    }

    nonisolated static func accessibilityOrigin(
        forAppKitFrame frame: CGRect,
        geometry: WindowDragSnapScreenGeometry
    ) -> CGPoint {
        CGPoint(
            x: geometry.quartzFrame.minX + frame.minX - geometry.appKitFrame.minX,
            y: geometry.quartzFrame.minY + geometry.appKitFrame.maxY - frame.maxY
        )
    }
}

/// Writes a foreign window frame without first expanding it at the source
/// position. macOS constrains an oversized AXSize write against the source
/// screen edge; a later AXPosition write can then be rejected and leave a
/// partially mutated frame behind. A component-wise staging size always fits
/// inside both the current and requested rectangles, so the window can move to
/// its destination before either axis expands.
enum AXWindowFrameWriter {
    static func write(
        _ frame: CGRect,
        to window: AXUIElement,
        geometries: [WindowDragSnapScreenGeometry],
        shouldContinue: () -> Bool = { true }
    ) {
        guard shouldContinue() else { return }
        let currentSize = AXWindowHelpers.frame(of: window)?.size ?? frame.size
        let stagingSize = CGSize(
            width: min(currentSize.width, frame.width),
            height: min(currentSize.height, frame.height)
        )
        var targetOrigin = WindowRecoveryService.accessibilityOrigin(
            forAppKitFrame: frame,
            geometries: geometries
        )
        var stagingSizeValue = stagingSize
        var targetSizeValue = frame.size
        guard let positionValue = AXValueCreate(.cgPoint, &targetOrigin),
              let stagingValue = AXValueCreate(.cgSize, &stagingSizeValue),
              let targetValue = AXValueCreate(.cgSize, &targetSizeValue)
        else { return }

        guard shouldContinue() else { return }
        _ = AXUIElementSetAttributeValue(
            window,
            kAXSizeAttribute as CFString,
            stagingValue
        )
        guard shouldContinue() else { return }
        _ = AXUIElementSetAttributeValue(
            window,
            kAXPositionAttribute as CFString,
            positionValue
        )
        guard shouldContinue() else { return }
        _ = AXUIElementSetAttributeValue(
            window,
            kAXSizeAttribute as CFString,
            targetValue
        )
        // Apps can adjust their top-left while enforcing native minimum and
        // maximum sizes. Reasserting the requested origin makes the final
        // readback authoritative without an animation or zoom fallback.
        guard shouldContinue() else { return }
        _ = AXUIElementSetAttributeValue(
            window,
            kAXPositionAttribute as CFString,
            positionValue
        )
    }
}
