import SwiftUI

extension ScreenshotEditorView {
    /// Context row between the tool buttons and the capture: text entry, the
    /// selected element's actions, or the move hint.
    @ViewBuilder var toolOptions: some View {
        if store.editingTextID != nil {
            textOptions
        } else if let operation = store.selectedOperation {
            selectionOptions(operation)
        } else if store.selectedTool == .text {
            textOptions
        } else if store.selectedTool == .select {
            Label(L10n.string("screenshot.editor.select.hint", "Element anklicken und ziehen"), systemImage: "cursorarrow.motionlines")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("screenshot-editor-select-hint")
        }
    }

    private var textOptions: some View {
        HStack(spacing: 8) {
            TextField(
                L10n.string("screenshot.editor.text.placeholder", "Hinweistext"),
                text: $store.textValue
            )
            .textFieldStyle(.roundedBorder)
            .frame(width: 240)
            .focused($isEditingText)
            .onSubmit(commitTextInput)
            .help(L10n.string("screenshot.editor.text.positionHelp", "Klick ins Bild setzt die Textposition"))
            .accessibilityIdentifier("screenshot-editor-text-field")
            Button(store.editingTextID == nil
                ? L10n.string("screenshot.editor.text.add", "Text hinzufügen")
                : L10n.string("screenshot.editor.text.update", "Text aktualisieren")) {
                commitTextInput()
            }
            .disabled(store.textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("screenshot-editor-text-commit")
            if store.editingTextID != nil {
                Button(L10n.string("screenshot.editor.text.cancelEdit", "Abbrechen")) {
                    store.cancelTextEditing()
                }
                .accessibilityIdentifier("screenshot-editor-text-cancel")
            }
        }
    }

    private func selectionOptions(_ operation: ScreenshotEditOperation) -> some View {
        HStack(spacing: 8) {
            Label(
                L10n.format("screenshot.editor.selection.title", "%@ ausgewählt", operation.tool.title),
                systemImage: operation.tool.systemImage
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("screenshot-editor-selection")
            if case .text = operation {
                Button {
                    store.beginTextEditing(operation.id)
                } label: {
                    Label(L10n.string("screenshot.editor.text.edit", "Text bearbeiten"), systemImage: "pencil")
                }
                .accessibilityIdentifier("screenshot-editor-edit-text")
            }
            Button {
                store.deleteSelection()
            } label: {
                Label(L10n.string("screenshot.editor.selection.delete", "Element löschen"), systemImage: "trash")
            }
            .help(L10n.screenshotShortcutHelp(
                L10n.string("screenshot.editor.selection.delete", "Element löschen"),
                keys: "⌫"
            ))
            .accessibilityIdentifier("screenshot-editor-delete-element")
            Button {
                store.select(nil)
            } label: {
                Image(systemName: "xmark.circle")
            }
            .help(L10n.screenshotShortcutHelp(
                L10n.string("screenshot.editor.selection.deselect", "Auswahl aufheben"),
                keys: "Esc"
            ))
            .accessibilityLabel(L10n.string("screenshot.editor.selection.deselect", "Auswahl aufheben"))
            .accessibilityIdentifier("screenshot-editor-deselect")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    func commitTextInput() {
        // Leave the field before the element is committed so the next ⌘Z reaches
        // the editor instead of the field's own typing history.
        isEditingText = false
        store.commitText(at: store.textInsertionPoint ?? visibleCenter)
    }
}
