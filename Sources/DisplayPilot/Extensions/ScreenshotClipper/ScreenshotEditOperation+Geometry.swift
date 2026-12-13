import CoreGraphics
import Foundation

extension ScreenshotNormalizedPoint {
    func offsetBy(x: Double, y: Double) -> ScreenshotNormalizedPoint {
        ScreenshotNormalizedPoint(x: self.x + x, y: self.y + y)
    }
}

extension ScreenshotNormalizedRect {
    func offsetBy(x: Double, y: Double) -> ScreenshotNormalizedRect {
        ScreenshotNormalizedRect(x: self.x + x, y: self.y + y, width: width, height: height)
    }
}

extension ScreenshotEditOperation {
    var tool: ScreenshotAnnotationTool {
        switch self {
        case .arrow: .arrow
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .freehand: .freehand
        case .text: .text
        case .blur: .blur
        case .pixelate: .pixelate
        case .redact: .redact
        }
    }

    /// Axis-aligned normalized box the element occupies. Text reports only its
    /// anchor point here; the view measures the rendered glyph box separately.
    var normalizedBounds: ScreenshotNormalizedRect {
        switch self {
        case .arrow(_, let from, let to):
            return ScreenshotNormalizedRect(
                x: min(from.x, to.x),
                y: min(from.y, to.y),
                width: abs(to.x - from.x),
                height: abs(to.y - from.y)
            )
        case .rectangle(_, let rect), .ellipse(_, let rect), .blur(_, let rect),
             .pixelate(_, let rect), .redact(_, let rect):
            return rect
        case .freehand(_, let points):
            let origin = points.first ?? ScreenshotNormalizedPoint(x: 0, y: 0)
            let minimumX = points.reduce(origin.x) { min($0, $1.x) }
            let maximumX = points.reduce(origin.x) { max($0, $1.x) }
            let minimumY = points.reduce(origin.y) { min($0, $1.y) }
            let maximumY = points.reduce(origin.y) { max($0, $1.y) }
            return ScreenshotNormalizedRect(
                x: minimumX,
                y: minimumY,
                width: maximumX - minimumX,
                height: maximumY - minimumY
            )
        case .text(_, let point, _, _):
            return ScreenshotNormalizedRect(x: point.x, y: point.y, width: 0, height: 0)
        }
    }

    /// Moves the whole element by a normalized delta without changing its shape.
    /// The delta is clamped once so every part of a multi-point element keeps its
    /// relative position and nothing leaves the canvas.
    func translated(by delta: CGSize) -> ScreenshotEditOperation {
        let bounds = normalizedBounds
        let dx = min(max(delta.width, -bounds.x), max(0, 1 - bounds.x - bounds.width))
        let dy = min(max(delta.height, -bounds.y), max(0, 1 - bounds.y - bounds.height))
        guard dx != 0 || dy != 0 else { return self }
        switch self {
        case .arrow(let id, let from, let to):
            return .arrow(id: id, from: from.offsetBy(x: dx, y: dy), to: to.offsetBy(x: dx, y: dy))
        case .rectangle(let id, _):
            return .rectangle(id: id, rect: bounds.offsetBy(x: dx, y: dy))
        case .ellipse(let id, _):
            return .ellipse(id: id, rect: bounds.offsetBy(x: dx, y: dy))
        case .blur(let id, _):
            return .blur(id: id, rect: bounds.offsetBy(x: dx, y: dy))
        case .pixelate(let id, _):
            return .pixelate(id: id, rect: bounds.offsetBy(x: dx, y: dy))
        case .redact(let id, _):
            return .redact(id: id, rect: bounds.offsetBy(x: dx, y: dy))
        case .freehand(let id, let points):
            return .freehand(id: id, points: points.map { $0.offsetBy(x: dx, y: dy) })
        case .text(let id, let point, let value, let fontSize):
            return .text(id: id, point: point.offsetBy(x: dx, y: dy), value: value, fontSize: fontSize)
        }
    }
}
