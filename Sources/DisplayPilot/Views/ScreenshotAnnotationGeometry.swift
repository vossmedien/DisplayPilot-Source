import AppKit
import CoreGraphics

/// Canvas-space geometry shared by hit-testing and the selection outline. The
/// canvas is drawn in display points, so text measurement uses the same system
/// font and point size the annotation canvas renders with.
enum ScreenshotAnnotationGeometry {
    static let hitTolerance: CGFloat = 9

    static func textFontSize(_ operation: ScreenshotEditOperation, canvasHeight: CGFloat) -> CGFloat {
        guard case .text(_, _, _, let fontSize) = operation else { return 0 }
        return max(1, CGFloat(fontSize) * canvasHeight)
    }

    static func textRect(for operation: ScreenshotEditOperation, canvasSize: CGSize) -> CGRect? {
        guard case .text(_, let point, let value, _) = operation else { return nil }
        let font = NSFont.systemFont(
            ofSize: textFontSize(operation, canvasHeight: canvasSize.height),
            weight: .bold
        )
        let measured = (value as NSString).size(withAttributes: [.font: font])
        return CGRect(
            x: point.x * canvasSize.width,
            y: point.y * canvasSize.height - measured.height,
            width: max(measured.width, 1),
            height: max(measured.height, 1)
        )
    }

    /// Canvas-space box of any element, including the measured text glyphs.
    static func bounds(of operation: ScreenshotEditOperation, canvasSize: CGSize) -> CGRect {
        if let textRect = textRect(for: operation, canvasSize: canvasSize) {
            return textRect
        }
        let normalized = operation.normalizedBounds
        return CGRect(
            x: normalized.x * canvasSize.width,
            y: normalized.y * canvasSize.height,
            width: normalized.width * canvasSize.width,
            height: normalized.height * canvasSize.height
        )
    }

    /// Topmost element under `location`; later operations are drawn on top.
    static func hitTest(
        _ operations: [ScreenshotEditOperation],
        at location: CGPoint,
        canvasSize: CGSize
    ) -> UUID? {
        operations.reversed().first { contains($0, location: location, canvasSize: canvasSize) }?.id
    }

    private static func contains(
        _ operation: ScreenshotEditOperation,
        location: CGPoint,
        canvasSize: CGSize
    ) -> Bool {
        switch operation {
        case .arrow(_, let from, let to):
            let start = canvasPoint(from, canvasSize)
            let end = canvasPoint(to, canvasSize)
            return distance(from: location, toSegmentFrom: start, to: end) <= hitTolerance + 2
        case .freehand(_, let points):
            let canvasPoints = points.map { canvasPoint($0, canvasSize) }
            guard let first = canvasPoints.first else { return false }
            if canvasPoints.count == 1 {
                return distance(from: location, toSegmentFrom: first, to: first) <= hitTolerance
            }
            for index in 1 ..< canvasPoints.count {
                if distance(from: location, toSegmentFrom: canvasPoints[index - 1], to: canvasPoints[index]) <= hitTolerance {
                    return true
                }
            }
            return false
        default:
            return bounds(of: operation, canvasSize: canvasSize)
                .insetBy(dx: -hitTolerance, dy: -hitTolerance)
                .contains(location)
        }
    }

    private static func canvasPoint(_ point: ScreenshotNormalizedPoint, _ canvasSize: CGSize) -> CGPoint {
        CGPoint(x: point.x * canvasSize.width, y: point.y * canvasSize.height)
    }

    private static func distance(from point: CGPoint, toSegmentFrom start: CGPoint, to end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(point.x - start.x, point.y - start.y) }
        let t = max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
        return hypot(point.x - (start.x + t * dx), point.y - (start.y + t * dy))
    }
}
