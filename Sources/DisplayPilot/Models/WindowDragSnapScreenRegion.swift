import CoreGraphics
import Foundation

struct WindowDragSnapScreenRegion: Equatable, Sendable {
    let visibleFrame: CGRect
    let activationFrame: CGRect
}

extension WindowDragSnapTargetResolver {
    static func target(
        for point: CGPoint,
        screenRegions: [WindowDragSnapScreenRegion],
        lockedVisibleFrame: CGRect? = nil,
        threshold: CGFloat,
        snapSpacing: Double,
        dragVector: CGVector? = nil
    ) -> WindowDragSnapTarget? {
        if let lockedVisibleFrame {
            return target(
                for: point,
                visibleFrames: screenRegions.map(\.visibleFrame),
                lockedVisibleFrame: lockedVisibleFrame,
                threshold: threshold,
                snapSpacing: snapSpacing,
                dragVector: dragVector
            )
        }
        let threshold = max(1, threshold)
        guard let region = screenRegion(near: point, in: screenRegions, threshold: threshold) else {
            return nil
        }
        let projectedPoint = projectedEdgePoint(point, in: region, threshold: threshold)
        guard let activationTarget = target(
            for: projectedPoint,
            visibleFrames: screenRegions.map(\.activationFrame),
            threshold: threshold,
            snapSpacing: 0,
            dragVector: dragVector
        ) else {
            return nil
        }
        return WindowDragSnapTarget(
            action: activationTarget.action,
            visibleFrame: region.visibleFrame,
            previewFrame: previewFrame(
                for: activationTarget.action,
                visibleFrame: region.visibleFrame,
                snapSpacing: snapSpacing
            )
        )
    }

    private static func screenRegion(
        near point: CGPoint,
        in regions: [WindowDragSnapScreenRegion],
        threshold: CGFloat
    ) -> WindowDragSnapScreenRegion? {
        if let containing = regions.first(where: {
            $0.activationFrame.insetBy(dx: -2, dy: -2).contains(point)
        }) {
            return containing
        }
        let tolerance = max(threshold, 48)
        return regions
            .filter { $0.activationFrame.insetBy(dx: -tolerance, dy: -tolerance).contains(point) }
            .min {
                activationDistanceSquared(from: point, to: $0.activationFrame)
                    < activationDistanceSquared(from: point, to: $1.activationFrame)
            }
    }

    private static func projectedEdgePoint(
        _ point: CGPoint,
        in region: WindowDragSnapScreenRegion,
        threshold: CGFloat
    ) -> CGPoint {
        let visible = region.visibleFrame
        let activation = region.activationFrame
        let topThreshold = max(threshold, 48)
        var projected = point

        if point.x >= min(visible.minX, activation.minX) - threshold,
           point.x <= visible.minX + threshold {
            projected.x = activation.minX
        } else if point.x <= max(visible.maxX, activation.maxX) + threshold,
                  point.x >= visible.maxX - threshold {
            projected.x = activation.maxX
        }
        if point.y >= min(visible.minY, activation.minY) - threshold,
           point.y <= visible.minY + threshold {
            projected.y = activation.minY
        } else if point.y <= max(visible.maxY, activation.maxY) + topThreshold,
                  point.y >= visible.maxY - topThreshold {
            projected.y = activation.maxY
        }
        return projected
    }

    private static func activationDistanceSquared(from point: CGPoint, to frame: CGRect) -> CGFloat {
        let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
        return dx * dx + dy * dy
    }
}
