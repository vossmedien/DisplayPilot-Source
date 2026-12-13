import AppKit

/// Reuses the capture editor for deliberately selected existing images.
@MainActor
final class ImageActionsCoordinator {
    static let shared = ImageActionsCoordinator()
    private let controller = ScreenshotEditorPanelController()
    private weak var overlays: TransientOverlayCoordinator?
    private var accessProvider: @MainActor () -> Bool = { false }
    private var operation: Task<Void, Never>?
    private var generation = UUID()
    private var isCurrentSourceAvailable: (@MainActor () -> Bool)?

    func configure(overlays: TransientOverlayCoordinator, accessProvider: @escaping @MainActor () -> Bool) {
        self.overlays = overlays
        self.accessProvider = accessProvider
        overlays.register(.imageActions) { [weak self] in self?.cancel() }
    }

    func present(
        image: CGImage, title: String,
        original: ImageOriginalArtifact? = nil,
        isSourceAvailable: @escaping @MainActor () -> Bool = { true },
        copyImage: @escaping @MainActor (CGImage) async throws -> Void
    ) throws {
        guard accessProvider(), isSourceAvailable(), operation == nil,
              overlays?.requestPresentation(of: .imageActions) == true else {
            throw ImageReferenceError.unavailable
        }
        let id = UUID()
        generation = id
        isCurrentSourceAvailable = isSourceAvailable
        let previousApp = NSWorkspace.shared.frontmostApplication
        operation = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if generation == id {
                    operation = nil
                    isCurrentSourceAvailable = nil
                    overlays?.didDismiss(.imageActions)
                }
            }
            do {
                let outcome = try await controller.present(image: image, title: title)
                guard !Task.isCancelled, generation == id, accessProvider(), isSourceAvailable() else { return }
                if previousApp?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previousApp?.activate() }
                switch outcome {
                case .copy(let output): try await copyImage(output)
                case .copyText(let text):
                    let result = await DisplayPilotActionRuntime.shared.executeAwaitingCompletion(.copyGeneratedText(text: text, title: title))
                    guard result.succeeded else { throw ImageReferenceError.unavailable }
                case .pinned(let output):
                    try ImageReferenceCoordinator.shared.present(
                        image: output, title: title, original: original, isSourceAvailable: isSourceAvailable, copyImage: copyImage
                    )
                case .export(let output):
                    try await ProjectAssetPanelCoordinator.shared.presentImage(
                        output, original: original, suggestedName: title, isSourceAvailable: isSourceAvailable
                    )
                case .saved, .deleted: break
                }
            } catch {
                guard !Task.isCancelled, generation == id, accessProvider(), isSourceAvailable() else { return }
                let alert = NSAlert()
                alert.messageText = L10n.string("image.action.failedTitle", "Bildaktion nicht abgeschlossen")
                alert.informativeText = L10n.string("image.action.failed", "Die Bildaktion konnte nicht abgeschlossen werden. Das Original bleibt erhalten.")
                alert.addButton(withTitle: L10n.string("common.close", "Schließen"))
                alert.runModal()
            }
        }
    }

    func cancel() {
        generation = UUID()
        operation?.cancel()
        operation = nil
        isCurrentSourceAvailable = nil
        controller.cancel()
        overlays?.didDismiss(.imageActions)
    }

    func revalidateAccess() {
        if !accessProvider() || isCurrentSourceAvailable?() == false { cancel() }
    }
}
