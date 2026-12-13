import CoreGraphics
import Foundation

extension WindowDragSnapTargetResolver {
    static func previewFrame(
        for action: WindowSnapAction,
        visibleFrame visible: CGRect,
        snapSpacing: Double
    ) -> CGRect {
        let frame: CGRect
        switch action {
        case .leftHalf:
            frame = CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height)
        case .rightHalf:
            frame = CGRect(x: visible.midX, y: visible.minY, width: visible.width / 2, height: visible.height)
        case .topHalf:
            frame = CGRect(x: visible.minX, y: visible.midY, width: visible.width, height: visible.height / 2)
        case .bottomHalf:
            frame = CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: visible.height / 2)
        case .topLeftQuarter:
            frame = CGRect(x: visible.minX, y: visible.midY, width: visible.width / 2, height: visible.height / 2)
        case .topRightQuarter:
            frame = CGRect(x: visible.midX, y: visible.midY, width: visible.width / 2, height: visible.height / 2)
        case .bottomLeftQuarter:
            frame = CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height / 2)
        case .bottomRightQuarter:
            frame = CGRect(x: visible.midX, y: visible.minY, width: visible.width / 2, height: visible.height / 2)
        default:
            frame = visible
        }

        guard action != .maximize else { return frame }
        let spacing = CGFloat(min(max(snapSpacing, 0), WindowManagementSettings.maximumSnapSpacing))
        let maxInset = min((frame.width - 120) / 2, (frame.height - 90) / 2)
        let inset = min(spacing, max(0, maxInset))
        return inset > 0 ? frame.insetBy(dx: inset, dy: inset) : frame
    }
}
