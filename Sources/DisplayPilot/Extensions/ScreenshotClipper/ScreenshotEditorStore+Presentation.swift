import CoreGraphics
import Foundation

@MainActor
extension ScreenshotEditorStore {
    // MARK: Presentation

    func setBackground(_ value: ScreenshotBackgroundStyle) {
        guard background != value else { return }
        pushUndo()
        background = value
    }

    func setShadow(_ value: Bool) {
        guard addsShadow != value else { return }
        pushUndo()
        addsShadow = value
    }

    func render() async throws -> CGImage {
        try Task.checkCancellation()
        guard originalImage.height > 0, originalImage.width <= ScreenshotEditorRenderer.maximumOutputPixels / originalImage.height else {
            throw ScreenshotEditorRendererError.outputTooLarge
        }
        if crop == .full, operations.isEmpty, background == .none, !addsShadow {
            return originalImage
        }
        isRendering = true
        error = nil
        defer { isRendering = false }
        do {
            return try await renderer.render(originalImage, snapshot: currentSnapshot)
        } catch {
            self.error = L10n.string("screenshot.editor.render.failed", "Die bearbeitete Aufnahme konnte nicht gerendert werden.")
            throw error
        }
    }

    static func defaultTextFontRatio(for image: CGImage) -> Double {
        let width = Double(max(image.width, 1))
        let height = Double(max(image.height, 1))
        let fontPixels = max(18, min(width, height) * 0.035)
        return min(max(fontPixels / height, 0.004), 0.12)
    }
}
