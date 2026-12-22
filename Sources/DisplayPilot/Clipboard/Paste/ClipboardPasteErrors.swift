import Foundation

enum ClipboardPasteError: LocalizedError, Equatable {
    case noPasteableRepresentation
    case pasteboardWriteFailed
    case copiedButAccessibilityIsMissing
    case destinationUnavailable
    case destinationFocusFailed
    case eventCreationFailed
    case pasteboardChangedBeforePaste

    var errorDescription: String? {
        switch self {
        case .noPasteableRepresentation:
            L10n.string("clipboard.error.noPasteableRepresentation", "Dieser Eintrag enthält keine einsetzbare Darstellung.")
        case .pasteboardWriteFailed:
            L10n.string("clipboard.error.pasteboardWriteFailed", "Der Eintrag konnte nicht in die Zwischenablage geschrieben werden.")
        case .copiedButAccessibilityIsMissing:
            L10n.string(
                "clipboard.error.accessibilityCopyFallback",
                "Der Eintrag wurde kopiert. Zum direkten Einsetzen benötigt DisplayPilot Bedienungshilfen-Zugriff."
            )
        case .destinationUnavailable:
            L10n.string("clipboard.error.destinationUnavailable", "Die ursprüngliche Ziel-App ist nicht mehr verfügbar.")
        case .destinationFocusFailed:
            L10n.string(
                "clipboard.error.destinationFocusFailed",
                "Die Ziel-App konnte nicht zuverlässig fokussiert werden. Der Eintrag bleibt kopiert."
            )
        case .eventCreationFailed:
            L10n.string("clipboard.error.eventCreationFailed", "Der Einfügebefehl konnte nicht erzeugt werden.")
        case .pasteboardChangedBeforePaste:
            L10n.string(
                "clipboard.error.pasteboardChangedBeforePaste",
                "Die Zwischenablage hat sich vor dem Einsetzen geändert. Es wurde nichts eingefügt."
            )
        }
    }
}
