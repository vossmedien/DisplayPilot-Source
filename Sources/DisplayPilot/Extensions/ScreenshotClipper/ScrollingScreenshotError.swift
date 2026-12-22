import Foundation

enum ScrollingScreenshotError: LocalizedError, Equatable {
    case accessibilityRequired
    case unsupportedView
    case cancelled
    case noOverlap
    case outputTooLarge
    case storageFailed
    case compositionFailed

    var errorDescription: String? {
        switch self {
        case .accessibilityRequired:
            L10n.string("screenshot.scrolling.error.accessibility", "Scrolling-Aufnahmen benötigen Bedienungshilfen-Zugriff.")
        case .unsupportedView:
            L10n.string("screenshot.scrolling.error.unsupported", "Die ausgewählte Ansicht unterstützt kein geführtes seitenweises Scrollen.")
        case .cancelled:
            L10n.string("screenshot.scrolling.error.cancelled", "Scrolling-Aufnahme abgebrochen.")
        case .noOverlap:
            L10n.string("screenshot.scrolling.error.overlap", "Zwischen zwei Aufnahmen wurde keine verlässliche Überlappung gefunden.")
        case .outputTooLarge:
            L10n.string("screenshot.scrolling.error.size", "Die Aufnahme hat das sichere Größenlimit erreicht.")
        case .storageFailed, .compositionFailed:
            L10n.string("screenshot.scrolling.error.compose", "Die Scrolling-Aufnahme konnte nicht atomar zusammengesetzt werden.")
        }
    }
}
