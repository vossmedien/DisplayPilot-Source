import CoreGraphics
import SwiftUI

enum ScreenshotImageAction { case recognizeText, removeBackground, finishEditing }

@MainActor
extension ScreenshotEditorPanelController {
    func renderOutcome(_ outcome: @escaping (CGImage) -> ScreenshotEditorOutcome) {
        guard let store, operation == nil else { return }
        let id = presentationID
        panel?.orderOut(nil)
        operation = Task { @MainActor [weak self] in
            do {
                let image = try await store.render()
                guard let self, presentationID == id, !Task.isCancelled else { return }
                finish(.success(outcome(image)))
            } catch {
                guard let self, presentationID == id, !Task.isCancelled else { return }
                operation = nil
                panel?.orderFront(nil)
            }
        }
    }

    func processImage(_ action: ScreenshotImageAction) {
        guard let store, operation == nil else { return }
        let id = presentationID
        store.error = nil
        store.isProcessingImage = true
        operation = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                store.isProcessingImage = false
                if presentationID == id { operation = nil }
            }
            do {
                let image = try await store.render()
                guard !Task.isCancelled, presentationID == id else { return }
                switch action {
                case .recognizeText:
                    let result = try await textRecognizer.recognizeText(in: image)
                    guard !Task.isCancelled, presentationID == id else { return }
                    showContent(ImageTextReviewView(
                        original: result.text,
                        onCopy: { [weak self] text in self?.finish(.success(.copyText(text))) },
                        onBack: { [weak self] in self?.showQuickActions() },
                        onClose: { [weak self] in self?.cancel() }
                    ), size: .init(width: 880, height: 560))
                case .removeBackground:
                    let output = try await foregroundService.removeBackground(from: image)
                    guard !Task.isCancelled, presentationID == id else { return }
                    if originalBeforeCutout == nil { originalBeforeCutout = store }
                    self.store = ScreenshotEditorStore(image: output)
                    showQuickActions()
                case .finishEditing:
                    self.store = ScreenshotEditorStore(image: image)
                    showQuickActions()
                }
            } catch {
                guard !Task.isCancelled, presentationID == id else { return }
                store.error = (error as? ScreenTextRecognitionError)?.errorDescription
                    ?? (error as? ImageForegroundError)?.errorDescription
                    ?? L10n.string("image.action.failed", "Die Bildaktion konnte nicht abgeschlossen werden. Das Original bleibt erhalten.")
            }
        }
    }

    func restoreOriginal() {
        guard operation == nil, let originalBeforeCutout else { return }
        store = originalBeforeCutout
        self.originalBeforeCutout = nil
        showQuickActions()
    }
}
