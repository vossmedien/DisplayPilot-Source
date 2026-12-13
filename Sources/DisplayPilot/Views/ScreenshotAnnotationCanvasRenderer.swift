import CoreGraphics
import SwiftUI

enum ScreenshotAnnotationCanvasRenderer {
    static func draw(
        _ operation: ScreenshotEditOperation,
        context: inout GraphicsContext,
        size: CGSize
    ) {
        let color = Color(red: 1, green: 0.19, blue: 0.27)
        switch operation {
        case .arrow(_, let from, let to):
            var path = Path()
            path.move(to: point(from, size: size))
            path.addLine(to: point(to, size: size))
            context.stroke(path, with: .color(color), lineWidth: 4)
            let head = ScreenshotEditorRenderer.arrowHeadPath(
                from: point(from, size: size), to: point(to, size: size), lineWidth: 4
            )
            context.stroke(Path(head), with: .color(color), lineWidth: 4)
        case .rectangle(_, let value):
            context.stroke(Path(rect(value, size: size)), with: .color(color), lineWidth: 4)
        case .ellipse(_, let value):
            context.stroke(Path(ellipseIn: rect(value, size: size)), with: .color(color), lineWidth: 4)
        case .freehand(_, let points):
            guard let first = points.first else { return }
            var path = Path()
            path.move(to: point(first, size: size))
            for value in points.dropFirst() {
                path.addLine(to: point(value, size: size))
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        case .text(_, let position, let value, _):
            context.draw(
                Text(value)
                    .font(.system(size: ScreenshotAnnotationGeometry.textFontSize(operation, canvasHeight: size.height), weight: .bold))
                    .foregroundStyle(color),
                at: point(position, size: size),
                anchor: .bottomLeading
            )
        case .blur(_, let value):
            context.fill(Path(rect(value, size: size)), with: .color(.white.opacity(0.25)))
            context.stroke(Path(rect(value, size: size)), with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        case .pixelate(_, let value):
            context.fill(Path(rect(value, size: size)), with: .color(.gray.opacity(0.5)))
        case .redact(_, let value):
            context.fill(Path(rect(value, size: size)), with: .color(.black))
        }
    }

    static func rect(_ value: ScreenshotNormalizedRect, size: CGSize) -> CGRect {
        CGRect(
            x: value.x * size.width,
            y: value.y * size.height,
            width: value.width * size.width,
            height: value.height * size.height
        )
    }

    /// Dashed box around the element being moved; a dark halo keeps the white
    /// dashes readable on light and dark captures.
    static func drawSelection(
        _ operation: ScreenshotEditOperation,
        context: inout GraphicsContext,
        size: CGSize
    ) {
        let canvasRect = CGRect(origin: .zero, size: size)
        let box = ScreenshotAnnotationGeometry.bounds(of: operation, canvasSize: size)
            .insetBy(dx: -4, dy: -4)
            .intersection(canvasRect)
        guard !box.isNull, box.width > 0, box.height > 0 else { return }
        let path = Path(roundedRect: box, cornerRadius: 3)
        context.stroke(path, with: .color(.black.opacity(0.45)), style: StrokeStyle(lineWidth: 3))
        context.stroke(
            path,
            with: .color(.white.opacity(0.95)),
            style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
        )
    }

    /// Marks the point where the next text element will be placed.
    static func drawTextCaret(
        _ point: ScreenshotNormalizedPoint,
        context: inout GraphicsContext,
        size: CGSize
    ) {
        let position = CGPoint(x: point.x * size.width, y: point.y * size.height)
        var path = Path()
        path.move(to: CGPoint(x: position.x, y: max(0, position.y - 20)))
        path.addLine(to: position)
        context.stroke(path, with: .color(.black.opacity(0.45)), style: StrokeStyle(lineWidth: 3.5))
        context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.5))
    }

    private static func point(_ value: ScreenshotNormalizedPoint, size: CGSize) -> CGPoint {
        CGPoint(x: value.x * size.width, y: value.y * size.height)
    }
}
