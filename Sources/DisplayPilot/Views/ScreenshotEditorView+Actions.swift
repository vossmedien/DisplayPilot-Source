import AppKit
import SwiftUI

extension ScreenshotEditorView {
    static func displaySize(of image: CGImage, scale: CGFloat) -> CGSize {
        let scale = max(scale, 1)
        return CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    }

    /// Header, tool rows, footer and dividers around the canvas; the panel grows by
    /// this so the native-size canvas fits wherever the screen allows.
    static let chromeHeight: CGFloat = 200

    static func preferredPanelSize(for image: CGImage, scale: CGFloat) -> CGSize {
        let size = displaySize(of: image, scale: scale)
        return CGSize(width: max(size.width, 1_080), height: max(size.height + chromeHeight, 760))
    }

    var footer: some View {
        HStack(spacing: 12) {
            Label(
                L10n.string(
                    "screenshot.editor.redaction.notice",
                    "Schwärzungen werden beim Kopieren oder Speichern endgültig in Pixel abgeflacht."
                ),
                systemImage: "checkmark.shield"
            )
            .font(.caption2)
            .foregroundStyle(.secondary)
            Spacer()
            if store.isRendering { ProgressView().controlSize(.small) }
            if let onDoneEditing {
                Button(L10n.string("image.editor.done", "Bearbeitung übernehmen"), action: onDoneEditing)
                    .disabled(store.isRendering || store.isProcessingImage)
                    .accessibilityIdentifier("screenshot-editor-done")
            }
            Button(role: .destructive, action: onDelete) {
                Label(L10n.string("common.delete", "Löschen"), systemImage: "trash")
            }
            .disabled(store.isRendering)
            Button(action: onSave) {
                Label(L10n.string("screenshot.quick.save", "Speichern"), systemImage: "square.and.arrow.down")
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(store.isRendering || store.isProcessingImage)
            .help(L10n.screenshotShortcutHelp(L10n.string("screenshot.quick.save.desktop", "Als PNG auf dem Schreibtisch speichern"), keys: "⌘S") + " · " + L10n.screenshotShortcutHelp(L10n.string("screenshot.quick.saveAs", "Speichern unter …"), keys: "⇧⌘S"))
            .accessibilityIdentifier("screenshot-editor-save")
            Button(action: onCopy) {
                Label(L10n.string("screenshot.editor.copy", "Kopieren"), systemImage: "doc.on.doc")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(isEditingText ? nil : .defaultAction)
            .disabled(store.isRendering || store.isProcessingImage)
            .help(L10n.screenshotShortcutHelp(L10n.string("screenshot.editor.copy", "Kopieren"), keys: "⌘C / ↩"))
            .accessibilityIdentifier("screenshot-editor-copy")
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 58)
    }
}

enum ScreenshotEditorKeyboardAction: Equatable {
    case saveAs, copy, edit, undo, redo, deleteElement

    static func match(_ event: NSEvent) -> Self? {
        guard event.type == .keyDown else { return nil }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option, .function])
        if modifiers.isEmpty, event.keyCode == 51 || event.keyCode == 117 {
            return .deleteElement
        }
        let key = event.charactersIgnoringModifiers?.lowercased()
        if modifiers == [.command, .shift] {
            return key == "s" ? .saveAs : key == "z" ? .redo : nil
        }
        guard modifiers == .command else { return nil }
        return switch key {
        case "c": .copy
        case "e": .edit
        case "z": .undo
        default: nil
        }
    }
}

final class ScreenshotEditorPanel: NSPanel {
    func position(preferredSize: CGSize, on targetScreen: NSScreen? = nil) {
        // Replaced hosting content must not inherit the previous field editor.
        makeFirstResponder(nil)
        let screen = targetScreen ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1_200, height: 800)
        let size = CGSize(width: min(preferredSize.width, visible.width - 30), height: min(preferredSize.height, visible.height - 40))
        setFrame(NSRect(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2,
            width: size.width,
            height: size.height
        ), display: true)
    }

    var onCancel: (() -> Void)?
    var onKeyboardAction: ((ScreenshotEditorKeyboardAction) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        if performKeyEquivalent(with: event) { return }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let editingText = firstResponder is NSTextView || firstResponder is NSTextField
        if editingText, event.type == .keyDown, event.keyCode == 36 || event.keyCode == 76 {
            // Deliver Return to the field editor before SwiftUI's default Copy button.
            return false
        }
        if event.type == .keyDown, event.keyCode == 53 {
            onCancel?()
            return true
        }
        if let action = ScreenshotEditorKeyboardAction.match(event), shouldForward(action, editingText: editingText) {
            if onKeyboardAction?(action) == true { return true }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// A focused field keeps Copy, Delete and text editing. Undo and redo are
    /// decided by the editor, which knows whether a text draft is still open, so
    /// undoing an element no longer depends on leaving the text field first.
    private func shouldForward(_ action: ScreenshotEditorKeyboardAction, editingText: Bool) -> Bool {
        guard editingText else { return true }
        return switch action {
        case .saveAs, .undo, .redo: true
        case .copy, .edit, .deleteElement: false
        }
    }
}
