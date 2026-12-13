import Foundation

enum ExtensionScreenCaptureError: LocalizedError {
    case screenRecordingPermissionRequired
    case invalidRegion
    case regionTooLarge
    case displayUnavailable

    var errorDescription: String? {
        switch self {
        case .screenRecordingPermissionRequired:
            L10n.string(
                "extension.capture.error.permission",
                "Bildschirmaufnahme ist für diese Erweiterung nicht freigegeben. Erlaube DisplayPilot den Zugriff in den Systemeinstellungen."
            )
        case .invalidRegion:
            L10n.string("extension.capture.error.invalidRegion", "Der ausgewählte Bildschirmbereich ist ungültig.")
        case .regionTooLarge:
            L10n.string("extension.capture.error.regionTooLarge", "Der ausgewählte Bildschirmbereich ist zu groß.")
        case .displayUnavailable:
            L10n.string("extension.capture.error.displayUnavailable", "Das ausgewählte Display ist nicht mehr verfügbar.")
        }
    }
}
