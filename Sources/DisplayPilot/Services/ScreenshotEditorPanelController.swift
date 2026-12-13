import AppKit
import SwiftUI

@MainActor
final class ScreenshotEditorPanelController {
    private let fileWriter: ScreenshotImageFileWriter
    var panel: ScreenshotEditorPanel?
    private var activeSavePanel: NSSavePanel?
    private var continuation: CheckedContinuation<ScreenshotEditorOutcome, Error>?
    var store: ScreenshotEditorStore?
    var originalBeforeCutout: ScreenshotEditorStore?
    var presentationID = UUID()
    var operation: Task<Void, Never>?
    let textRecognizer = VisionScreenRecognitionService()
    let foregroundService = ImageForegroundService()
    private var imageTitle: String?
    /// Display the capture came from; its backing scale sizes the preview and editor alike.
    private var captureDisplayID: CGDirectDisplayID?
    var localEscapeMonitor: Any?
    var keyTap: ScreenshotEditorKeyEventTap?
    var keyObservers: [NSObjectProtocol] = []
    var lastCancelAt: Date?
    var showsEditor = false
    var textDraftWatch: Any?

    init(encoder: ScreenshotPNGEncoder = ScreenshotPNGEncoder()) {
        self.fileWriter = ScreenshotImageFileWriter(encoder: encoder)
    }
    func present(
        image: CGImage,
        title: String? = nil,
        sourceDisplayID: CGDirectDisplayID? = nil,
        startsEditing: Bool = false
    ) async throws -> ScreenshotEditorOutcome {
        try Task.checkCancellation()
        guard continuation == nil else { throw DisplayPilotExtensionError.unavailable(.screenshotClipper) }
        let store = ScreenshotEditorStore(image: image)
        self.store = store
        imageTitle = title
        // Resolved once so a later pointer move cannot rescale the capture between views.
        captureDisplayID = sourceDisplayID ?? NSScreen.screens
            .first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.displayPilotDirectDisplayID
        let id = UUID()
        presentationID = id
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                installKeyMonitors()
                let panel = existingOrCreatePanel()
                if startsEditing { showEditor() } else { showQuickActions() }
                panel.makeKeyAndOrderFront(nil)
                NSApp.activate()
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard self?.presentationID == id else { return }
                self?.cancel()
            }
        }
    }

    func cancel() {
        activeSavePanel?.cancel(nil)
        finish(.success(.deleted))
    }

    func copy() {
        renderOutcome { .copy($0) }
    }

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

    func finish(_ result: Result<ScreenshotEditorOutcome, Error>) {
        guard let continuation else { return }
        presentationID = UUID()
        operation?.cancel()
        operation = nil
        self.continuation = nil
        removeKeyMonitors()
        panel?.orderOut(nil)
        panel?.contentView = nil
        store = nil
        originalBeforeCutout = nil
        imageTitle = nil
        captureDisplayID = nil
        continuation.resume(with: result)
    }

    func showQuickActions() {
        guard let store else { return }
        let panel = existingOrCreatePanel()
        configureKeyboardActions(editing: false)
        let targetScreen = captureScreen
        let scale = targetScreen?.backingScaleFactor ?? 1
        panel.contentView = NSHostingView(rootView: ScreenshotQuickActionsView(
            store: store,
            title: imageTitle,
            imageScale: scale,
            onCopy: { [weak self] in self?.copy() },
            onSaveToDesktop: { [weak self] in self?.saveToDesktop() },
            onEdit: { [weak self] in self?.showEditor() },
            onPin: { [weak self] in self?.renderOutcome { .pinned($0) } },
            onSave: { [weak self] in self?.save() },
            onExport: { [weak self] in self?.renderOutcome { .export($0) } },
            onRecognizeText: { [weak self] in self?.processImage(.recognizeText) },
            onRemoveBackground: { [weak self] in self?.processImage(.removeBackground) },
            onRestoreOriginal: originalBeforeCutout == nil ? nil : { [weak self] in self?.restoreOriginal() },
            onClose: { [weak self] in self?.cancel() }
        ))
        panel.position(preferredSize: .init(
            width: max(CGFloat(store.originalImage.width) / scale + 24, 800),
            height: max(CGFloat(store.originalImage.height) / scale + 156, 320)
        ), on: targetScreen)
    }

    func showEditor() {
        guard let store else { return }
        let panel = existingOrCreatePanel()
        configureKeyboardActions(editing: true)
        let targetScreen = captureScreen
        let scale = targetScreen?.backingScaleFactor ?? 1
        panel.contentView = NSHostingView(rootView: ScreenshotEditorView(
            store: store,
            imageScale: scale,
            onCopy: { [weak self] in self?.copy() },
            onSave: { [weak self] in self?.saveToDesktop() },
            onDelete: { [weak self] in self?.cancel() },
            onDoneEditing: { [weak self] in self?.processImage(.finishEditing) }
        ))
        panel.position(preferredSize: ScreenshotEditorView.preferredPanelSize(for: store.originalImage, scale: scale), on: targetScreen)
    }

    private var captureScreen: NSScreen? {
        captureDisplayID.flatMap { id in NSScreen.screens.first(where: { $0.displayPilotDirectDisplayID == id }) }
            ?? NSScreen.main ?? NSScreen.screens.first
    }

    func existingOrCreatePanel() -> ScreenshotEditorPanel {
        if let panel { return panel }
        let panel = ScreenshotEditorPanel(
            contentRect: NSRect(x: 0, y: 0, width: 1_080, height: 760),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.onCancel = { [weak self] in self?.handleCancel() }
        self.panel = panel
        return panel
    }

    func showContent<Content: View>(_ content: Content, size: CGSize) {
        let panel = existingOrCreatePanel()
        panel.onKeyboardAction = nil
        panel.contentView = NSHostingView(rootView: content)
        panel.position(preferredSize: size)
    }

    private func configureKeyboardActions(editing: Bool) {
        showsEditor = editing
        existingOrCreatePanel().onKeyboardAction = { [weak self] action in
            guard let self, let store else { return false }
            if !editing && (action == .undo || action == .redo) { return false }
            if editing && action == .edit { return false }
            if action == .deleteElement, store.selectedOperation == nil { return false }
            guard operation == nil, !store.isRendering, !store.isProcessingImage else { return true }
            switch action {
            case .saveAs: save()
            case .copy: copy()
            case .edit: showEditor()
            case .undo, .redo: return performHistory(redo: action == .redo, store: store)
            case .deleteElement: store.deleteSelection()
            }
            return true
        }
    }
}
