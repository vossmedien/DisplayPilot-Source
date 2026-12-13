import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ColorToolsSettingsView: View {
    @Environment(\.featureCenterTextSize) var featureCenterTextSize
    @ObservedObject var store: ExtensionPlatformStore
    @State var converterInput = "#FF2D55"
    @State var comparisonInput = "#FFFFFF"
    @State private var newPaletteName = ""
    @State private var showsLibrary = false
    @State private var showsConverter = false

    let converter = ColorConversionService()
    let contrastService = ColorContrastService()

    private var rowLayout: AnyLayout {
        featureCenterTextSize.usesStackedControls
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            DisclosureGroup(
                L10n.string("extension.color.library", "Farbbibliothek"),
                isExpanded: $showsLibrary
            ) {
                library
                    .padding(.top, 8)
            }
            DisclosureGroup(
                L10n.string("extension.color.converter", "Konverter und Kontrast"),
                isExpanded: $showsConverter
            ) {
                converterView
                    .padding(.top, 8)
            }
        }
        .task(id: showsLibrary) {
            guard showsLibrary else { return }
            await store.refreshColorLibrary()
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 10) {
            rowLayout {
                Text(L10n.string("extension.color.recent", "Zuletzt aufgenommen"))
                    .featureCenterFont(.caption, weight: .semibold)
                if !featureCenterTextSize.usesStackedControls { Spacer() }
                Button {
                    openASE()
                } label: {
                    Label(L10n.string("extension.color.ase.import", "ASE importieren"), systemImage: "square.and.arrow.down")
                }
                .controlSize(featureCenterTextSize.usesStackedControls ? .regular : .small)
            }

            if store.recentColors.isEmpty {
                Text(L10n.string("extension.color.recent.empty", "Noch keine Farben aufgenommen."))
                    .featureCenterFont(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 176 * featureCenterTextSize.scale), spacing: 8)], spacing: 8) {
                    ForEach(store.recentColors) { color in
                        recentColor(color)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField(
                    L10n.string("extension.color.palette.name", "Neue Palette"),
                    text: $newPaletteName
                )
                .textFieldStyle(.roundedBorder)
                Button {
                    let trimmed = newPaletteName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    Task { await store.savePalette(ColorPalette(name: trimmed)) }
                    newPaletteName = ""
                } label: {
                    Image(systemName: "plus")
                }
                .help(L10n.string("extension.color.palette.create", "Palette erstellen"))
                .disabled(newPaletteName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ForEach(store.colorPalettes) { palette in
                paletteRow(palette)
            }
        }
    }

    private func recentColor(_ color: SavedColor) -> some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 5)
                .fill(Color(
                    red: color.value.clamped.red,
                    green: color.value.clamped.green,
                    blue: color.value.clamped.blue,
                    opacity: color.value.alpha
                ))
                .frame(width: 30, height: 30)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.white.opacity(0.2)))

            VStack(alignment: .leading, spacing: 2) {
                TextField(
                    color.formattedValue,
                    text: Binding(
                        get: { color.name ?? "" },
                        set: { name in
                            var updated = color
                            updated.name = name.isEmpty ? nil : name
                            Task { await store.saveRecentColor(updated) }
                        }
                    )
                )
                .textFieldStyle(.plain)
                .featureCenterFont(.caption, weight: .medium)
                Text(color.formattedValue)
                    .featureCenterFont(.caption2, design: .monospaced)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Menu {
                Button {
                    var updated = color
                    updated.isPinned.toggle()
                    Task { await store.saveRecentColor(updated) }
                } label: {
                    Label(
                        color.isPinned ? L10n.string("common.unpin", "Lösen") : L10n.string("common.pin", "Anheften"),
                        systemImage: color.isPinned ? "pin.slash" : "pin"
                    )
                }
                ForEach(store.colorPalettes) { palette in
                    Button(palette.name) {
                        Task { await store.addColor(color, toPaletteID: palette.id) }
                    }
                }
                Divider()
                Button(role: .destructive) {
                    Task { await store.deleteRecentColor(id: color.id) }
                } label: {
                    Label(L10n.string("common.delete", "Löschen"), systemImage: "trash")
                }
            } label: {
                Image(systemName: color.isPinned ? "pin.fill" : "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(8)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
    }

    private func paletteRow(_ palette: ColorPalette) -> some View {
        rowLayout {
            VStack(alignment: .leading, spacing: 4) {
                Text(palette.name)
                    .featureCenterFont(.caption, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 3) {
                    ForEach(Array(palette.colors.prefix(12))) { color in
                        Circle()
                            .fill(Color(
                                red: color.value.clamped.red,
                                green: color.value.clamped.green,
                                blue: color.value.clamped.blue,
                                opacity: color.value.alpha
                            ))
                            .frame(width: 15, height: 15)
                    }
                    if palette.colors.isEmpty {
                        Text(L10n.string("extension.color.palette.empty", "Leer"))
                            .featureCenterFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !featureCenterTextSize.usesStackedControls { Spacer() }
            HStack(spacing: 9) {
            Text(palette.colors.count.formatted())
                .featureCenterFont(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button {
                saveASE(palette)
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.borderless)
            .help(L10n.string("extension.color.ase.export", "Als ASE exportieren"))
            Button(role: .destructive) {
                Task { await store.deletePalette(id: palette.id) }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    private func openASE() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ase") ?? .data]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await store.importASE(from: url) }
    }

    private func saveASE(_ palette: ColorPalette) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ase") ?? .data]
        panel.nameFieldStringValue = "\(palette.name).ase"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await store.exportASE(palette: palette, to: url) }
    }

}
