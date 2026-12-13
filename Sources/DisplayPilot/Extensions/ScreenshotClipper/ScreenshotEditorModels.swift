import CoreGraphics
import Foundation

enum ScreenshotCaptureMode: String, CaseIterable, Identifiable, Sendable {
    case region
    case window
    case display
    case scrolling

    var id: String { rawValue }

    var title: String {
        switch self {
        case .region: L10n.string("screenshot.capture.region", "Bereich")
        case .window: L10n.string("screenshot.capture.window", "Fenster")
        case .display: L10n.string("screenshot.capture.display", "Display")
        case .scrolling: L10n.string("screenshot.capture.scrolling", "Scrolling")
        }
    }
}

enum ScreenshotEditorOutcome: Sendable {
    case copyText(String)
    case copy(CGImage)
    case pinned(CGImage)
    case export(CGImage)
    case saved
    case deleted
}

enum ScreenshotAnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case select
    case crop
    case arrow
    case rectangle
    case ellipse
    case freehand
    case text
    case blur
    case pixelate
    case redact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: L10n.string("screenshot.editor.tool.select", "Auswählen")
        case .crop: L10n.string("screenshot.editor.tool.crop", "Zuschneiden")
        case .arrow: L10n.string("screenshot.editor.tool.arrow", "Pfeil")
        case .rectangle: L10n.string("screenshot.editor.tool.rectangle", "Rechteck")
        case .ellipse: L10n.string("screenshot.editor.tool.ellipse", "Ellipse")
        case .freehand: L10n.string("screenshot.editor.tool.freehand", "Freihand")
        case .text: L10n.string("screenshot.editor.tool.text", "Text")
        case .blur: L10n.string("screenshot.editor.tool.blur", "Unschärfe")
        case .pixelate: L10n.string("screenshot.editor.tool.pixelate", "Pixeln")
        case .redact: L10n.string("screenshot.editor.tool.redact", "Schwärzen")
        }
    }

    var systemImage: String {
        switch self {
        case .select: "cursorarrow"
        case .crop: "crop"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .freehand: "pencil.tip"
        case .text: "textformat"
        case .blur: "drop.halffull"
        case .pixelate: "square.grid.3x3"
        case .redact: "eye.slash.fill"
        }
    }
}

enum ScreenshotBackgroundStyle: String, CaseIterable, Identifiable, Sendable {
    case none
    case light
    case dark
    case accent

    var id: String { rawValue }
}

struct ScreenshotNormalizedPoint: Equatable, Sendable {
    var x: Double
    var y: Double

    init(_ point: CGPoint) {
        x = min(max(point.x, 0), 1)
        y = min(max(point.y, 0), 1)
    }

    init(x: Double, y: Double) {
        self.x = min(max(x, 0), 1)
        self.y = min(max(y, 0), 1)
    }
}

struct ScreenshotNormalizedRect: Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let full = ScreenshotNormalizedRect(x: 0, y: 0, width: 1, height: 1)

    init(x: Double, y: Double, width: Double, height: Double) {
        let minX = min(max(x, 0), 1)
        let minY = min(max(y, 0), 1)
        self.x = minX
        self.y = minY
        self.width = min(max(width, 0), 1 - minX)
        self.height = min(max(height, 0), 1 - minY)
    }

    init(from start: ScreenshotNormalizedPoint, to end: ScreenshotNormalizedPoint) {
        self.init(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }
}

enum ScreenshotEditOperation: Equatable, Sendable, Identifiable {
    case arrow(id: UUID, from: ScreenshotNormalizedPoint, to: ScreenshotNormalizedPoint)
    case rectangle(id: UUID, rect: ScreenshotNormalizedRect)
    case ellipse(id: UUID, rect: ScreenshotNormalizedRect)
    case freehand(id: UUID, points: [ScreenshotNormalizedPoint])
    case text(id: UUID, point: ScreenshotNormalizedPoint, value: String, fontSize: Double)
    case blur(id: UUID, rect: ScreenshotNormalizedRect)
    case pixelate(id: UUID, rect: ScreenshotNormalizedRect)
    case redact(id: UUID, rect: ScreenshotNormalizedRect)

    init?(
        tool: ScreenshotAnnotationTool,
        from start: ScreenshotNormalizedPoint,
        to end: ScreenshotNormalizedPoint,
        points: [ScreenshotNormalizedPoint]
    ) {
        let id = UUID()
        let rect = ScreenshotNormalizedRect(from: start, to: end)
        switch tool {
        case .select, .crop, .text: return nil
        case .arrow: self = .arrow(id: id, from: start, to: end)
        case .rectangle: self = .rectangle(id: id, rect: rect)
        case .ellipse: self = .ellipse(id: id, rect: rect)
        case .freehand:
            guard points.count >= 2 else { return nil }
            self = .freehand(id: id, points: Array(points.prefix(2_000)))
        case .blur: self = .blur(id: id, rect: rect)
        case .pixelate: self = .pixelate(id: id, rect: rect)
        case .redact: self = .redact(id: id, rect: rect)
        }
    }

    var id: UUID {
        switch self {
        case .arrow(let id, _, _), .rectangle(let id, _), .ellipse(let id, _),
             .freehand(let id, _), .text(let id, _, _, _), .blur(let id, _),
             .pixelate(let id, _), .redact(let id, _): id
        }
    }
}

struct ScreenshotEditorSnapshot: Equatable, Sendable {
    var crop: ScreenshotNormalizedRect
    var operations: [ScreenshotEditOperation]
    var background: ScreenshotBackgroundStyle
    var addsShadow: Bool
}
