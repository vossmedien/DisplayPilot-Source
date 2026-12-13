import AppKit
import SwiftUI

struct ClipboardCollectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var collection: ClipboardCollection
    let save: (ClipboardCollection) -> Void

    private let colors = ["#2F7D68", "#0A84FF", "#D1495B", "#F59E0B", "#7C3AED", "#64748B"]
    private let symbols = [
        "folder.fill", "briefcase.fill", "person.2.fill", "text.quote",
        "sparkles", "bookmark.fill", "tray.full.fill", "paintpalette.fill"
    ]

    init(collection: ClipboardCollection, save: @escaping (ClipboardCollection) -> Void) {
        _collection = State(initialValue: collection)
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.string("clipboard.collection.editor.title", "Sammlung"))
                .font(.title3.weight(.semibold))
            HStack(spacing: 10) {
                ClipboardCollectionIconView(collection: collection, size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(collection.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? L10n.string("clipboard.collection.editor.preview", "Ordner-Vorschau")
                         : collection.name)
                        .font(.headline)
                    Text(L10n.string(
                        "clipboard.collection.editor.preview.detail",
                        "Farbe und Icon werden immer gemeinsam mit dem Ordnernamen gezeigt."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(collection.displayColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            LabeledContent(L10n.string("common.name", "Name")) {
                TextField(L10n.string("clipboard.collection.editor.name", "Zum Beispiel Kunden"), text: $collection.name)
                    .frame(width: 240)
            }
            LabeledContent(L10n.string("common.color", "Farbe")) {
                HStack(spacing: 9) {
                    ForEach(colors, id: \.self) { value in
                        Button { collection.colorHex = value } label: {
                            Circle()
                                .fill(ClipboardCollection(name: "", colorHex: value).displayColor)
                                .frame(width: 20, height: 20)
                                .overlay {
                                    if collection.colorHex.uppercased() == value {
                                        Image(systemName: "checkmark")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .help(value)
                    }
                    ColorPicker("", selection: freeColorBinding, supportsOpacity: false)
                        .labelsHidden()
                        .help(L10n.string("clipboard.collection.editor.color.free", "Eigene Farbe auswählen"))
                }
            }
            LabeledContent(L10n.string("clipboard.collection.editor.icon", "Icon")) {
                Picker("", selection: $collection.iconKind) {
                    Text(L10n.string("clipboard.collection.editor.icon.symbol", "SF Symbol"))
                        .tag(ClipboardCollectionIconKind.sfSymbol)
                    Text(L10n.string("clipboard.collection.editor.icon.emoji", "Emoji"))
                        .tag(ClipboardCollectionIconKind.emoji)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 240)
            }
            iconEditor
            Toggle(
                L10n.string("clipboard.collection.editor.mcp", "Für lokale KI-Tools freigeben"),
                isOn: $collection.isSharedWithMCP
            )
            Text(L10n.string(
                "clipboard.collection.editor.mcp.detail",
                "Nur Snippets in diesem Ordner werden über den optionalen lokalen MCP-Server lesbar. Verlaufseinträge werden nie freigegeben."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            Button {
                collection.colorHex = "#5E5CE6"
                collection.iconKind = .sfSymbol
                collection.iconValue = "folder.fill"
            } label: {
                Label(
                    L10n.string("clipboard.collection.editor.reset", "Erscheinungsbild zurücksetzen"),
                    systemImage: "arrow.counterclockwise"
                )
            }
            .buttonStyle(.link)
            editorActions(canSave: !collection.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                save(collection)
                dismiss()
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    @ViewBuilder
    private var iconEditor: some View {
        switch collection.iconKind {
        case .sfSymbol:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(symbols, id: \.self) { symbol in
                        Button {
                            collection.iconValue = symbol
                        } label: {
                            Image(systemName: symbol)
                                .frame(width: 30, height: 28)
                                .background(
                                    collection.iconValue == symbol
                                        ? collection.displayColor.opacity(0.22)
                                        : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(symbol)
                    }
                }
                TextField("folder.fill", text: $collection.iconValue)
                    .textFieldStyle(.roundedBorder)
                    .help(L10n.string(
                        "clipboard.collection.editor.icon.symbol.help",
                        "Name eines verfügbaren SF Symbols"
                    ))
            }
        case .emoji:
            HStack(spacing: 10) {
                TextField("📁", text: emojiBinding)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 72)
                Text(L10n.string(
                    "clipboard.collection.editor.icon.emoji.help",
                    "Genau ein Emoji"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var emojiBinding: Binding<String> {
        Binding(
            get: { collection.iconValue },
            set: { value in
                collection.iconValue = value.first.map(String.init) ?? ""
            }
        )
    }

    private var freeColorBinding: Binding<Color> {
        Binding(
            get: { collection.displayColor },
            set: { color in
                guard let converted = NSColor(color).usingColorSpace(.sRGB) else { return }
                collection.colorHex = String(
                    format: "#%02X%02X%02X",
                    Int((converted.redComponent * 255).rounded()),
                    Int((converted.greenComponent * 255).rounded()),
                    Int((converted.blueComponent * 255).rounded())
                )
            }
        )
    }

    private func editorActions(canSave: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Spacer()
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) { dismiss() }
            Button(L10n.string("common.save", "Speichern"), action: action)
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
        }
    }
}
