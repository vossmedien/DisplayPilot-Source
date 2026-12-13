import AppKit

@MainActor
extension ClipboardShelfStore {
    func openImageWorkflow(itemID: String, pinsDirectly: Bool) {
        guard !ClipboardShelfEntryIdentifier.isProtected(itemID), let token = beginTrackedAction() else { return }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { finishTrackedAction(token) }
            guard let original = rawInspectorItem(itemID: itemID),
                  let representation = original.representations.first(where: { $0.kind == .image }) else { return }
            let artifact: ImageOriginalArtifact
            do { artifact = try await ImageWorkflowFileReader.shared.decode(representation.data) }
            catch { if isTrackedActionCurrent(token) { showNotice(.actionFailed) }; return }
            guard isTrackedActionCurrent(token) else { return }
            let image = artifact.image
            let title = original.displayName ?? L10n.string("image.title", "Bild")
            let availability: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return !isSessionSecuritySuspended && runtimeAccessProvider(.clipboardShelf)
            }
            let copy: @MainActor (CGImage) async throws -> Void = { [weak self] output in
                try Task.checkCancellation()
                guard let self, availability() else { throw ImageReferenceError.unavailable }
                if output === image {
                    try await pasteService.copyOnly(original, asPlainText: false)
                } else {
                    try await ClipboardCopyCenter.shared.copyGeneratedImage(output, title: title)
                }
            }
            do {
                if pinsDirectly {
                    try ImageReferenceCoordinator.shared.present(
                        image: image, title: title, original: artifact, isSourceAvailable: availability, copyImage: copy
                    )
                    hide()
                } else {
                    try ImageActionsCoordinator.shared.present(
                        image: image, title: title, original: artifact, isSourceAvailable: availability, copyImage: copy
                    )
                }
            } catch {
                guard isTrackedActionCurrent(token) else { return }
                showNotice(.actionFailed)
            }
        }
        bindActionTask(task, to: token)
    }
}
