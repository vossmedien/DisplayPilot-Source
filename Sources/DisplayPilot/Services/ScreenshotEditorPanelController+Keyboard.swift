import AppKit
import Combine

@MainActor
extension ScreenshotEditorPanelController {
    func installKeyMonitors() {
        removeKeyMonitors()
        let id = presentationID
        let panel = existingOrCreatePanel()
        // A local monitor only sees events while the app is active; the session
        // tap covers the normal nonactivating panel. The debounce keeps both
        // paths from handling the same Escape twice.
        keyTap = ScreenshotEditorKeyEventTap { [weak self] key in
            guard let self, presentationID == id else { return }
            handlePanelKey(key)
        }
        keyTap?.setActive(panel.isKeyWindow)
        keyObservers = [
            NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: panel,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.keyTap?.setActive(true) }
            },
            NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: panel,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.keyTap?.setActive(false) }
            }
        ]
        if let store { watchTextDraft(of: store) }
        localEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            guard let self, presentationID == id else { return event }
            handleCancel()
            return nil
        }
    }

    func removeKeyMonitors() {
        if let localEscapeMonitor { NSEvent.removeMonitor(localEscapeMonitor) }
        localEscapeMonitor = nil
        keyTap?.stop()
        keyTap = nil
        textDraftWatch = nil
        for observer in keyObservers { NotificationCenter.default.removeObserver(observer) }
        keyObservers.removeAll()
    }

    func handlePanelKey(_ key: ScreenshotEditorPanelKey) {
        guard let store else { return }
        if operation != nil || store.isRendering || store.isProcessingImage {
            if key == .escape { handleCancel() }
            return
        }
        switch key {
        case .escape:
            handleCancel()
        case .undo, .redo:
            performHistory(redo: key == .redo, store: store)
        case .copy:
            if let editor = panel?.firstResponder as? NSTextView, editor.selectedRange().length > 0 {
                editor.copy(nil)
            } else {
                copy()
            }
        case .save:
            saveToDesktop()
        case .saveAs:
            save()
        case .edit:
            showEditor()
        }
    }

    /// The text field's typing history belongs to one draft. Starting, cancelling
    /// or committing a draft resets the field programmatically, so its leftover
    /// redo steps must not be replayed into the next draft by Shift-Cmd-Z.
    func watchTextDraft(of store: ScreenshotEditorStore) {
        textDraftWatch = store.$editingTextID.dropFirst().map { _ in () }
            .merge(with: store.$textInsertionPoint.dropFirst().filter { $0 == nil }.map { _ in () })
            .sink { [weak self] in self?.panel?.undoManager?.removeAllActions() }
    }

    /// Shared by the key tap and the panel fallback, so both route Cmd-Z and
    /// Shift-Cmd-Z the same way. Returns false when neither history applies.
    @discardableResult
    func performHistory(redo: Bool, store: ScreenshotEditorStore) -> Bool {
        let field = panel?.firstResponder as? NSTextView
        let fieldHistory = field?.undoManager
        switch ScreenshotEditorHistoryTarget.resolve(
            redo: redo,
            showsEditor: showsEditor,
            fieldFocused: field != nil,
            fieldCanRedo: fieldHistory?.canRedo == true,
            draftOpen: store.editingTextID != nil || !store.textValue.isEmpty
        ) {
        case .textField: if redo { fieldHistory?.redo() } else { fieldHistory?.undo() }
        case .editor: if redo { store.redo() } else { store.undo() }
        case .ignored: return false
        }
        return true
    }

    /// Escape first leaves the active text edit or element selection, then closes
    /// the capture like before.
    func handleCancel() {
        if let lastCancelAt, Date().timeIntervalSince(lastCancelAt) < 0.15 { return }
        lastCancelAt = Date()
        guard let store else {
            cancel()
            return
        }
        if store.editingTextID != nil {
            store.cancelTextEditing()
            return
        }
        if store.selection != nil {
            store.select(nil)
            return
        }
        cancel()
    }
}

enum ScreenshotEditorHistoryTarget: Equatable {
    case textField, editor, ignored

    /// An open text draft keeps its own typing history in the field. So does a
    /// field emptied by Cmd-Z that can still redo: Shift-Cmd-Z brings the text
    /// back instead of redoing an editor step. A draft without focus touches
    /// neither history, and only the editor view has editor steps.
    static func resolve(redo: Bool, showsEditor: Bool, fieldFocused: Bool, fieldCanRedo: Bool, draftOpen: Bool) -> Self {
        guard showsEditor else { return .ignored }
        if fieldFocused, draftOpen || (redo && fieldCanRedo) { return .textField }
        return draftOpen ? .ignored : .editor
    }
}
