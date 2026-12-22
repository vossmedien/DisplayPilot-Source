import CoreGraphics
import Foundation

@MainActor
extension ClipboardLibraryStore {
    func previewImage(for item: ClipboardItem) async -> CGImage? {
        guard ClipboardVisualPreviewSourceResolver().source(for: item) != nil else { return nil }
        return await previewService.preview(
            for: item,
            maximumPixelSize: 560,
            allowsWebContent: settingsStore.settings.clipboard.showsWebPreviews
        )
    }

    func cancelPreview(for itemID: String) {
        Task { await previewService.cancelPreview(for: itemID) }
    }
}
