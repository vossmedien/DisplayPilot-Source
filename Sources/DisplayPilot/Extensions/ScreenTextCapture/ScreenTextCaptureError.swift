import Foundation

enum ScreenTextCaptureError: LocalizedError {
    case noPreviousRegion

    var errorDescription: String? {
        L10n.string(
            "extension.ocr.error.noPreviousRegion",
            "Es wurde noch kein Bildschirmbereich gespeichert. Erfasse zuerst einen neuen Bereich."
        )
    }
}
