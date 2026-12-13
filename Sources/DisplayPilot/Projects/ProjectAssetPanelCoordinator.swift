import AppKit
import Combine
import SwiftUI

@MainActor
final class ProjectAssetPanelCoordinator: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = ProjectAssetPanelCoordinator()
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    private var window: NSWindow?
    private var store: ProjectAssetWorkflowStore?
    private weak var overlays: TransientOverlayCoordinator?
    private var accessProvider: @MainActor () -> Bool = { false }
    private var sourceAccessProvider: @MainActor () -> Bool = { true }
    private var inputTask: Task<Void, Never>?
    private var activePicker: NSOpenPanel?
    private var ownedDirectory: URL?
    private var generation = UUID()

    func configure(overlays: TransientOverlayCoordinator, accessProvider: @escaping @MainActor () -> Bool) {
        self.overlays = overlays
        self.accessProvider = accessProvider
        overlays.register(.projectAssets) { [weak self] in self?.close() }
    }

    @discardableResult func presentEmpty() -> Bool {
        guard accessProvider(), !isLoading, store?.isWorking != true else { return false }
        do { try present(files: [], isSourceAvailable: { true }); return true }
        catch { return false }
    }

    func presentImage(_ image: CGImage, original: ImageOriginalArtifact? = nil, suggestedName: String? = nil,
                      isSourceAvailable: @escaping @MainActor () -> Bool = { true }) async throws {
        guard accessProvider(), isSourceAvailable(), !isLoading, store?.isWorking != true else { throw ImageReferenceError.unavailable }
        let id = UUID()
        generation = id
        isLoading = true
        defer { if generation == id { isLoading = false } }
        let inputs = try await ImageWorkflowInputStorage.shared.imageFile(image, original: original)
        do {
            try Task.checkCancellation()
            guard generation == id, accessProvider(), isSourceAvailable() else { throw ImageReferenceError.unavailable }
            try present(files: inputs.files, ownedDirectory: inputs.directory, suggestedName: suggestedName,
                        isSourceAvailable: isSourceAvailable)
        } catch {
            await ImageWorkflowInputStorage.shared.remove(inputs.directory)
            throw error
        }
    }

    func chooseFiles() {
        guard accessProvider(), !isLoading, store?.isWorking != true else { return }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = false
        picker.canChooseFiles = true
        picker.allowsMultipleSelection = true
        activePicker = picker
        defer { activePicker = nil }
        guard picker.runModal() == .OK else { return }
        guard picker.urls.count <= 8 else { showInputError(); return }
        do { try present(files: picker.urls, isSourceAvailable: { true }) }
        catch { showInputError() }
    }

    @discardableResult func receive(_ providers: [NSItemProvider]) -> Bool {
        guard accessProvider(), !isLoading, store?.isWorking != true, !providers.isEmpty else { return false }
        guard providers.count <= 8 else { showInputError(); return false }
        isLoading = true
        error = nil
        let id = UUID()
        generation = id
        inputTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if generation == id { isLoading = false; inputTask = nil } }
            do {
                let inputs = try await ImageDropLoader.load(providers)
                guard !Task.isCancelled, generation == id, accessProvider() else {
                    await ImageWorkflowInputStorage.shared.remove(inputs.directory)
                    return
                }
                do { try present(files: inputs.files, ownedDirectory: inputs.directory, isSourceAvailable: { true }) }
                catch { await ImageWorkflowInputStorage.shared.remove(inputs.directory); throw error }
            } catch {
                guard !Task.isCancelled, generation == id else { return }
                showInputError()
            }
        }
        return true
    }

    private func present(files: [URL], ownedDirectory: URL? = nil, suggestedName: String? = nil,
                         isSourceAvailable: @escaping @MainActor () -> Bool) throws {
        guard accessProvider(), isSourceAvailable(), files.count <= 8,
              overlays?.requestPresentation(of: .projectAssets) == true else { throw ImageReferenceError.unavailable }
        releaseInputs()
        self.ownedDirectory = ownedDirectory
        sourceAccessProvider = isSourceAvailable
        let store = ProjectAssetWorkflowStore(
            sourceURLs: files,
            suggestedDestination: ProjectWorkflowCoordinator.shared.store.projectAssetDestinationURL,
            accessProvider: { [weak self] in self?.accessProvider() == true && isSourceAvailable() }
        )
        if let suggestedName, store.items.count == 1 {
            // Only seed the editable proposal. The existing recipe/path validator
            // decides whether it is a valid destination; the source file is untouched.
            let suffix = store.items[0].sourceURL.pathExtension
            store.items[0].requestedName = suggestedName + (suffix.isEmpty ? "" : "." + suffix)
        }
        self.store = store
        let panel = window ?? NSWindow(
            contentRect: .init(x: 0, y: 0, width: 680, height: 650),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        panel.title = L10n.string("project.asset.title", "Dateien ablegen")
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let content = NSHostingView(rootView: VStack(spacing: 0) {
            ImageFileDropTargetView(coordinator: self).padding(14)
            if !files.isEmpty {
                ProjectAssetWorkflowView(store: store, onOpenImage: { [weak self] in self?.openImage($0) },
                                         onClose: { [weak self] in self?.close() }).formStyle(.grouped)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        // The empty drop target must not constrain the later scrollable form.
        content.sizingOptions = []
        panel.contentView = content
        panel.contentMinSize = .init(width: 560, height: files.isEmpty ? 140 : 480)
        let currentSize = panel.contentRect(forFrameRect: panel.frame).size
        if window == nil || (!files.isEmpty && currentSize.height < 480) {
            panel.setContentSize(.init(width: max(680, currentSize.width), height: files.isEmpty ? 140 : 650))
        }
        if window == nil { panel.center() }
        window = panel
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        activePicker?.cancel(nil)
        generation = UUID()
        inputTask?.cancel()
        inputTask = nil
        isLoading = false
        store?.cancelCurrentOperation()
        releaseInputs()
        window?.delegate = nil
        window?.close()
        window?.contentView = nil
        window = nil
        store = nil
        overlays?.didDismiss(.projectAssets)
    }

    func windowWillClose(_ notification: Notification) { close() }
    func revalidateAccess() { if !accessProvider() || !sourceAccessProvider() { close() } }

    private func openImage(_ url: URL) {
        guard accessProvider(), sourceAccessProvider(), !isLoading, store?.isWorking != true else { return }
        isLoading = true
        let id = UUID()
        generation = id
        let sourceAccess = sourceAccessProvider
        inputTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if generation == id { isLoading = false; inputTask = nil } }
            do {
                let original = try await ImageWorkflowFileReader.shared.read(url)
                guard !Task.isCancelled, generation == id, accessProvider(), sourceAccess() else { return }
                try ImageActionsCoordinator.shared.present(
                    image: original.image, title: url.lastPathComponent, original: original, isSourceAvailable: sourceAccess,
                    copyImage: { image in
                        guard sourceAccess() else { throw ImageReferenceError.unavailable }
                        try await ClipboardCopyCenter.shared.copyGeneratedImage(image, title: url.lastPathComponent, original: original)
                    }
                )
            } catch {
                guard !Task.isCancelled, generation == id else { return }
                self.error = L10n.string("image.file.unsupported", "Die Bildvorschau benötigt ein einzelnes Bild bis 48 Megapixel und 80 MB. Die Originaldatei kann weiter abgelegt werden.")
            }
        }
    }

    private func releaseInputs() {
        guard let directory = ownedDirectory else { return }
        ownedDirectory = nil
        let operation = store?.operation
        Task {
            await operation?.value
            await ImageWorkflowInputStorage.shared.remove(directory)
        }
    }

    private func showInputError() {
        error = L10n.string("project.asset.inputFailed", "Die Dateien konnten nicht übernommen werden. Wähle bis zu acht erreichbare Dateien oder Bilder.")
    }
}
