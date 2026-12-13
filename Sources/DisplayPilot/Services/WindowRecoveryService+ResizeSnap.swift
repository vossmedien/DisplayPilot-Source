import CoreGraphics
import Foundation

extension WindowRecoveryService {
    static func resizedFrame(
        currentFrame: CGRect,
        visibleFrame: CGRect,
        scale: CGFloat
    ) -> CGRect {
        let minimumWidth = min(visibleFrame.width, 240)
        let minimumHeight = min(visibleFrame.height, 160)
        let width = min(max(currentFrame.width * scale, minimumWidth), visibleFrame.width)
        let height = min(max(currentFrame.height * scale, minimumHeight), visibleFrame.height)
        let centerX = min(max(currentFrame.midX, visibleFrame.minX + width / 2), visibleFrame.maxX - width / 2)
        let centerY = min(max(currentFrame.midY, visibleFrame.minY + height / 2), visibleFrame.maxY - height / 2)

        return CGRect(
            x: centerX - width / 2,
            y: centerY - height / 2,
            width: width,
            height: height
        )
    }
}
