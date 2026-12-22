import AppKit

@MainActor
extension ScreenshotEditorPanelController {
    struct DeliveredCapture {
        var store: ScreenshotEditorStore
        var originalBeforeCutout: ScreenshotEditorStore?
        var title: String?
        var displayID: CGDirectDisplayID?
        var showsEditor: Bool
    }

    /// Returns nil when the delivered capture was already released, for example
    /// by a lock.
    func reopen(errorMessage: String) async throws -> ScreenshotEditorOutcome? {
        try Task.checkCancellation()
        guard continuation == nil, let delivered = deliveredCapture else { return nil }
        deliveredCapture = nil
        store = delivered.store
        originalBeforeCutout = delivered.originalBeforeCutout
        imageTitle = delivered.title
        captureDisplayID = delivered.displayID
        delivered.store.error = errorMessage
        return try await awaitOutcome(startsEditing: delivered.showsEditor)
    }

    func releaseDeliveredCapture() {
        deliveredCapture = nil
    }

    var isPresenting: Bool { continuation != nil }

    /// Takes the editor off screen without ending it.
    func hide() -> Bool {
        guard isPresenting else { return false }
        // A modal save panel owns the screen until the user answers it.
        guard activeSavePanel == nil else { return true }
        isHidden = true
        removeKeyMonitors()
        panel?.orderOut(nil)
        return true
    }

    func unhide() {
        guard isPresenting, isHidden else { return }
        isHidden = false
        installKeyMonitors()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
