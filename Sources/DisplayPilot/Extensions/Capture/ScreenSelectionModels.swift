import CoreGraphics
import Foundation

enum ScreenSelectionMode: Sendable {
    case point
    case region
}

struct ScreenSelectionResult: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let globalPoint: CGPoint
    let globalRect: CGRect
    var window: ScreenSelectionWindowTarget? = nil
}

enum ScreenSelectionError: LocalizedError, Equatable {
    case cancelled
    case noDisplays
    case invalidSelection

    var errorDescription: String? {
        switch self {
        case .cancelled:
            L10n.string("extension.selection.error.cancelled", "Die Bildschirmauswahl wurde abgebrochen.")
        case .noDisplays:
            L10n.string("extension.selection.error.noDisplays", "Es ist kein auswählbares Display verfügbar.")
        case .invalidSelection:
            L10n.string("extension.selection.error.invalid", "Der ausgewählte Bereich ist zu klein oder ungültig.")
        }
    }
}

enum ScreenCoordinateMapper {
    static func coreGraphicsPoint(fromAppKit point: CGPoint, mainDisplayHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: mainDisplayHeight - point.y)
    }

    static func coreGraphicsRect(fromAppKit rect: CGRect, mainDisplayHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainDisplayHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static func appKitPoint(fromCoreGraphics point: CGPoint, mainDisplayHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: mainDisplayHeight - point.y)
    }
}
