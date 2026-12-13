import CoreGraphics
import Foundation

struct WindowDragSnapTarget: Equatable, Sendable {
    let action: WindowSnapAction
    let visibleFrame: CGRect
    let previewFrame: CGRect

    var title: String {
        action.title
    }
}

enum WindowDragSnapTargetResolver {
    static func target(
        for point: CGPoint,
        visibleFrames: [CGRect],
        lockedVisibleFrame: CGRect? = nil,
        threshold: CGFloat,
        snapSpacing: Double,
        dragVector: CGVector? = nil
    ) -> WindowDragSnapTarget? {
        let threshold = max(1, threshold)
        guard let visibleFrame = lockedVisibleFrame ?? visibleFrame(near: point, in: visibleFrames, threshold: threshold) else {
            return nil
        }

        let nearLeft = lockedVisibleFrame == nil
            ? isNearExposedEdge(.left, point: point, visibleFrame: visibleFrame, frames: visibleFrames, threshold: threshold)
            : point.x <= visibleFrame.minX + threshold
        let nearRight = lockedVisibleFrame == nil
            ? isNearExposedEdge(.right, point: point, visibleFrame: visibleFrame, frames: visibleFrames, threshold: threshold)
            : point.x >= visibleFrame.maxX - threshold
        let nearBottom = lockedVisibleFrame == nil
            ? isNearExposedEdge(.bottom, point: point, visibleFrame: visibleFrame, frames: visibleFrames, threshold: threshold)
            : point.y <= visibleFrame.minY + threshold
        let nearTop = lockedVisibleFrame == nil
            ? isNearExposedEdge(.top, point: point, visibleFrame: visibleFrame, frames: visibleFrames, threshold: threshold)
            : point.y >= visibleFrame.maxY - threshold
        let edges = directionAdjustedEdges(
            nearLeft: nearLeft,
            nearRight: nearRight,
            nearBottom: nearBottom,
            nearTop: nearTop,
            dragVector: dragVector
        )

        guard let action = action(
            nearLeft: edges.nearLeft,
            nearRight: edges.nearRight,
            nearBottom: edges.nearBottom,
            nearTop: edges.nearTop
        ) else {
            return nil
        }

        let preview = previewFrame(for: action, visibleFrame: visibleFrame, snapSpacing: snapSpacing)
        return WindowDragSnapTarget(action: action, visibleFrame: visibleFrame, previewFrame: preview)
    }

    static func clampedPoint(_ point: CGPoint, to visibleFrame: CGRect, inset: CGFloat = 1) -> CGPoint {
        let inset = max(1, min(inset, min(visibleFrame.width, visibleFrame.height) / 3))
        return CGPoint(
            x: min(max(point.x, visibleFrame.minX + inset), visibleFrame.maxX - inset),
            y: min(max(point.y, visibleFrame.minY + inset), visibleFrame.maxY - inset)
        )
    }

    private static func visibleFrame(near point: CGPoint, in frames: [CGRect], threshold: CGFloat) -> CGRect? {
        if let containing = frames.first(where: { $0.insetBy(dx: -2, dy: -2).contains(point) }) {
            return containing
        }

        let tolerance = max(threshold, 48)
        return frames
            .filter { $0.insetBy(dx: -tolerance, dy: -tolerance).contains(point) }
            .min { distanceSquared(from: point, to: $0) < distanceSquared(from: point, to: $1) }
    }

    private static func distanceSquared(from point: CGPoint, to frame: CGRect) -> CGFloat {
        let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
        return dx * dx + dy * dy
    }

    private static func isNearExposedEdge(
        _ edge: Edge,
        point: CGPoint,
        visibleFrame: CGRect,
        frames: [CGRect],
        threshold: CGFloat
    ) -> Bool {
        guard distance(from: point, to: edge, of: visibleFrame) <= edgeThreshold(edge, threshold: threshold) else {
            return false
        }

        return frames
            .filter { !$0.equalTo(visibleFrame) }
            .allSatisfy { !isAdjacent($0, to: edge, of: visibleFrame, near: point, tolerance: threshold) }
    }

    private static func distance(from point: CGPoint, to edge: Edge, of frame: CGRect) -> CGFloat {
        switch edge {
        case .left:
            abs(point.x - frame.minX)
        case .right:
            abs(point.x - frame.maxX)
        case .bottom:
            abs(point.y - frame.minY)
        case .top:
            abs(point.y - frame.maxY)
        }
    }

    private static func edgeThreshold(_ edge: Edge, threshold: CGFloat) -> CGFloat {
        switch edge {
        case .top:
            max(threshold, 48)
        case .left, .right, .bottom:
            threshold
        }
    }

    private static func isAdjacent(
        _ other: CGRect,
        to edge: Edge,
        of frame: CGRect,
        near point: CGPoint,
        tolerance: CGFloat
    ) -> Bool {
        switch edge {
        case .left:
            abs(other.maxX - frame.minX) <= tolerance && other.minY - tolerance <= point.y && other.maxY + tolerance >= point.y
        case .right:
            abs(other.minX - frame.maxX) <= tolerance && other.minY - tolerance <= point.y && other.maxY + tolerance >= point.y
        case .bottom:
            abs(other.maxY - frame.minY) <= tolerance && other.minX - tolerance <= point.x && other.maxX + tolerance >= point.x
        case .top:
            abs(other.minY - frame.maxY) <= tolerance && other.minX - tolerance <= point.x && other.maxX + tolerance >= point.x
        }
    }

    private enum Edge {
        case left
        case right
        case bottom
        case top
    }

    private static func directionAdjustedEdges(
        nearLeft: Bool,
        nearRight: Bool,
        nearBottom: Bool,
        nearTop: Bool,
        dragVector: CGVector?
    ) -> (nearLeft: Bool, nearRight: Bool, nearBottom: Bool, nearTop: Bool) {
        guard let dragVector else {
            return (nearLeft, nearRight, nearBottom, nearTop)
        }

        let absX = abs(dragVector.dx)
        let absY = abs(dragVector.dy)
        let dominance = 1.0

        if absY > absX * dominance {
            return (false, false, nearBottom, nearTop)
        }
        if absX > absY * dominance {
            return (nearLeft, nearRight, false, false)
        }

        return (nearLeft, nearRight, nearBottom, nearTop)
    }

    private static func action(
        nearLeft: Bool,
        nearRight: Bool,
        nearBottom: Bool,
        nearTop: Bool
    ) -> WindowSnapAction? {
        switch (nearLeft, nearRight, nearBottom, nearTop) {
        case (true, false, false, true):
            return .topLeftQuarter
        case (false, true, false, true):
            return .topRightQuarter
        case (true, false, true, false):
            return .bottomLeftQuarter
        case (false, true, true, false):
            return .bottomRightQuarter
        case (true, false, false, false):
            return .leftHalf
        case (false, true, false, false):
            return .rightHalf
        case (false, false, false, true):
            return .topHalf
        case (false, false, true, false):
            return .bottomHalf
        default:
            return nil
        }
    }

}
