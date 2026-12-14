import CoreGraphics
import Foundation

extension WindowRecoveryService {
    func constrainWindow(_ target: WindowActionTarget, toVisibleFrame visibleFrame: CGRect) throws -> Bool {
        guard isAccessibilityTrusted(prompt: false) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        guard let window = WindowTargetResolver.revalidateFocusedWindowDuringDrag(target)?.window,
              let frame = frame(of: window)
        else {
            return false
        }

        let origin = Self.constrainedOrigin(for: frame, in: visibleFrame)
        guard abs(origin.x - frame.minX) > 0.5 || abs(origin.y - frame.minY) > 0.5 else {
            return false
        }

        return apply(position: origin, to: window)
    }

    nonisolated static func constrainedOrigin(for frame: CGRect, in visibleFrame: CGRect) -> CGPoint {
        let maxOriginX = max(visibleFrame.minX, visibleFrame.maxX - min(frame.width, visibleFrame.width))
        let maxOriginY = max(visibleFrame.minY, visibleFrame.maxY - min(frame.height, visibleFrame.height))

        return CGPoint(
            x: min(max(frame.minX, visibleFrame.minX), maxOriginX),
            y: min(max(frame.minY, visibleFrame.minY), maxOriginY)
        )
    }
}
