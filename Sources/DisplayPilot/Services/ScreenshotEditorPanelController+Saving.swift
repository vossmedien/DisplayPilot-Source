import AppKit

@MainActor
extension ScreenshotEditorPanelController {
    func save() {
        guard let store, operation == nil else { return }
        let id = presentationID
        operation = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if presentationID == id { operation = nil } }
            do {
                let image = try await store.render()
                guard presentationID == id, !Task.isCancelled else { return }
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.png]
                panel.canCreateDirectories = true
                panel.nameFieldStringValue = ScreenshotImageFileWriter.defaultFilename()
                activeSavePanel = panel
                // The native modal panel owns Escape and its text-editing shortcuts.
                removeKeyMonitors()
                defer {
                    activeSavePanel = nil
                    if presentationID == id { installKeyMonitors() }
                }
                guard panel.runModal() == .OK, let url = panel.url else { return }
                guard presentationID == id, !Task.isCancelled else { return }
                try await fileWriter.write(image, to: url)
                guard presentationID == id, !Task.isCancelled else { return }
                finish(.success(.saved))
            } catch {
                guard presentationID == id, !Task.isCancelled else { return }
                store.error = L10n.string("screenshot.editor.save.failed", "Der Screenshot konnte nicht gespeichert werden.")
            }
        }
    }

    func saveToDesktop() {
        guard let store, operation == nil else { return }
        let id = presentationID
        store.isProcessingImage = true
        operation = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                store.isProcessingImage = false
                if presentationID == id { operation = nil }
            }
            do {
                let image = try await store.render()
                guard presentationID == id, !Task.isCancelled else { return }
                let url = try await fileWriter.writeToDesktop(image)
                guard presentationID == id, !Task.isCancelled else {
                    try await fileWriter.discardDesktopSave(at: url)
                    return
                }
                finish(.success(.saved))
            } catch {
                guard presentationID == id, !Task.isCancelled else { return }
                store.error = L10n.string("screenshot.editor.save.failed", "Der Screenshot konnte nicht gespeichert werden.")
            }
        }
    }
}
