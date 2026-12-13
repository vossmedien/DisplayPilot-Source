import CoreGraphics
import SwiftUI

struct ScreenshotQuickActionsView: View {
    @ObservedObject var store: ScreenshotEditorStore
    var title: String? = nil
    var imageScale: CGFloat = 1
    let onCopy: () -> Void
    let onSaveToDesktop: () -> Void
    let onEdit: () -> Void
    let onPin: () -> Void
    let onSave: () -> Void
    let onExport: () -> Void
    let onRecognizeText: () -> Void
    let onRemoveBackground: () -> Void
    let onRestoreOriginal: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title ?? L10n.string("screenshot.quick.title", "Aufnahme")).lineLimit(1)
                Text("\(store.originalImage.width) × \(store.originalImage.height) px")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(L10n.string("common.close", "Schließen"))
                    .accessibilityIdentifier("screenshot-quick-close")
            }
            .padding(14)
            HStack(spacing: 10) {
                Text(L10n.string("screenshot.quick.draw", "Zeichnen:"))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach([ScreenshotAnnotationTool.freehand, .arrow, .rectangle, .ellipse, .text]) { tool in
                    Button {
                        store.selectedTool = tool
                        onEdit()
                    } label: {
                        Label(tool.title, systemImage: tool.systemImage)
                    }
                    .accessibilityIdentifier("screenshot-quick-tool-\(tool.rawValue)")
                }
                Spacer(minLength: 0)
            }
            .buttonStyle(.bordered).controlSize(.small)
            .disabled(store.isRendering || store.isProcessingImage)
            .padding(.horizontal, 14).padding(.bottom, 12)
            GeometryReader { viewport in
                ScrollView([.horizontal, .vertical]) {
                    Image(decorative: store.originalImage, scale: imageScale, orientation: .up)
                        .background(ImageTransparencyBackground())
                        .accessibilityLabel(title ?? L10n.string("screenshot.quick.preview", "Aufgenommener Bildausschnitt"))
                        .accessibilityIdentifier("screenshot-quick-preview")
                        .frame(minWidth: viewport.size.width, minHeight: viewport.size.height)
                }
            }
            .padding(.horizontal, 12)
            if let error = store.error {
                StatusMessageView(message: error, style: .error).padding(12)
            }
            HStack(spacing: 12) {
                Button(action: onCopy) {
                    Label(L10n.string("screenshot.editor.copy", "Kopieren"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .help(L10n.screenshotShortcutHelp(L10n.string("screenshot.editor.copy", "Kopieren"), keys: "⌘C / ↩"))
                .accessibilityIdentifier("screenshot-quick-copy")
                Button(action: onSaveToDesktop) {
                    Label(L10n.string("screenshot.quick.save", "Speichern"), systemImage: "square.and.arrow.down")
                }
                .keyboardShortcut("s", modifiers: .command)
                .help(L10n.screenshotShortcutHelp(L10n.string("screenshot.quick.save.desktop", "Als PNG auf dem Schreibtisch speichern"), keys: "⌘S"))
                .accessibilityIdentifier("screenshot-quick-save")
                Button(action: onClose) {
                    Label(L10n.string("common.delete", "Löschen"), systemImage: "trash")
                }
                .help(L10n.screenshotShortcutHelp(L10n.string("screenshot.quick.delete.help", "Aufnahme verwerfen, ohne zu speichern oder zu kopieren"), keys: "Esc"))
                .accessibilityIdentifier("screenshot-quick-delete")
                Button(action: onEdit) {
                    Label(L10n.string("screenshot.quick.edit", "Markieren"), systemImage: "pencil.tip")
                }
                .keyboardShortcut("e", modifiers: .command)
                .help(L10n.screenshotShortcutHelp(L10n.string("screenshot.quick.edit", "Markieren"), keys: "⌘E"))
                .accessibilityIdentifier("screenshot-quick-edit")
                Button(action: onPin) {
                    Label(L10n.string("image.reference.pin", "Als Referenz anheften"), systemImage: "pin")
                }
                .accessibilityIdentifier("screenshot-quick-pin")
                Spacer(minLength: 0)
                if store.isRendering || store.isProcessingImage { ProgressView().controlSize(.small) }
                Menu {
                    Button(action: onRecognizeText) {
                        Label(L10n.string("image.text.action", "Text erkennen und übersetzen"), systemImage: "text.viewfinder")
                    }.accessibilityIdentifier("image-action-recognize-text")
                    Button(action: onRemoveBackground) {
                        Label(L10n.string("image.cutout.action", "Hintergrund entfernen"), systemImage: "person.crop.rectangle")
                    }.accessibilityIdentifier("image-action-remove-background")
                    if let onRestoreOriginal {
                        Button(L10n.string("image.cutout.restore", "Original wiederherstellen"), action: onRestoreOriginal)
                    }
                    Divider()
                    Button(action: onExport) {
                        Label(L10n.string("image.export.action", "Mit Exportrezept ablegen"), systemImage: "tray.and.arrow.down")
                    }.accessibilityIdentifier("image-action-export")
                    Button(action: onSave) {
                        Label(L10n.string("screenshot.quick.saveAs", "Speichern unter …"), systemImage: "square.and.arrow.down")
                    }.keyboardShortcut("s", modifiers: [.command, .shift])
                    .help(L10n.screenshotShortcutHelp(L10n.string("screenshot.quick.saveAs", "Speichern unter …"), keys: "⇧⌘S"))
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel(L10n.string("screenshot.quick.more", "Weitere Bildaktionen"))
            }
            .buttonStyle(.borderless)
            .disabled(store.isRendering || store.isProcessingImage)
            .padding(14)
        }
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.1)))
        .accessibilityIdentifier("screenshot-quick-actions")
    }
}
