import Foundation

extension ScreenshotClipperSessionController {
    /// Another overlay takes the screen. An open editor is only hidden; a
    /// running selection ends. Pinned images are not part of either.
    func yieldOverlay() -> Bool {
        if editorController.hide() { return true }
        cancelCapture()
        return false
    }

    func resumeOverlay() {
        editorController.unhide()
    }

    func userRequestedAgain() {
        contentPicker.requestNativeFallback()
    }

    func reopenEditor(errorMessage: String) async throws -> ScreenshotEditorOutcome? {
        let generation = captureGeneration
        let outcome = try await editorController.reopen(errorMessage: errorMessage)
        try requireCurrentCapture(generation)
        return outcome
    }

    func finishDelivery() {
        editorController.releaseDeliveredCapture()
    }
}
