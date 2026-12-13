import Foundation

@MainActor
extension ExtensionPlatformStore {
    func refreshColorLibrary(executionToken: UUID? = nil) async {
        guard let dataStore, let lifecycle,
              settingsStore.settings.extensions.state(for: .colorSampler).isEnabled
        else { return }
        let generation = runtimeGeneration
        @MainActor func publicationIsCurrent() -> Bool {
            runtimePublicationIsCurrent(generation, lifecycle: lifecycle)
                && (executionToken.map { executionIsCurrent(extensionID: .colorSampler, token: $0) } ?? true)
        }
        guard publicationIsCurrent() else { return }
        do {
            try await dataStore.prepare()
            guard publicationIsCurrent() else { return }
            let library = ColorLibraryService(dataStore: dataStore)
            let recent = try await library.recentColors()
            guard publicationIsCurrent() else { return }
            let palettes = try await library.palettes()
            guard publicationIsCurrent() else { return }
            replaceColorLibrary(recent: recent, palettes: palettes)
        } catch {
            guard publicationIsCurrent() else { return }
            present(error: error, operation: "color-library-load")
        }
    }

    func saveRecentColor(_ color: SavedColor) async {
        guard let dataStore else { return }
        do {
            try await ColorLibraryService(dataStore: dataStore).saveRecentColor(color)
            await refreshColorLibrary()
        } catch {
            present(error: error, operation: "color-save")
        }
    }

    func deleteRecentColor(id: String) async {
        guard let dataStore else { return }
        do {
            try await ColorLibraryService(dataStore: dataStore).deleteRecentColor(id: id)
            await refreshColorLibrary()
        } catch {
            present(error: error, operation: "color-delete")
        }
    }

    func savePalette(_ palette: ColorPalette) async {
        guard let dataStore else { return }
        do {
            try await ColorLibraryService(dataStore: dataStore).savePalette(palette)
            await refreshColorLibrary()
        } catch {
            present(error: error, operation: "palette-save")
        }
    }

    func deletePalette(id: String) async {
        guard let dataStore else { return }
        do {
            try await ColorLibraryService(dataStore: dataStore).deletePalette(id: id)
            await refreshColorLibrary()
        } catch {
            present(error: error, operation: "palette-delete")
        }
    }

    func addColor(_ color: SavedColor, toPaletteID paletteID: String) async {
        guard let dataStore else { return }
        do {
            try await ColorLibraryService(dataStore: dataStore).add(color, toPaletteID: paletteID)
            await refreshColorLibrary()
        } catch {
            present(error: error, operation: "palette-add-color")
        }
    }

    func importASE(from url: URL) async {
        do {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            let palette = try ASEPaletteCodec().decode(
                data,
                fallbackName: url.deletingPathExtension().lastPathComponent
            )
            await savePalette(palette)
        } catch {
            present(error: error, operation: "ase-import")
        }
    }

    func exportASE(palette: ColorPalette, to url: URL) async {
        do {
            let data = try ASEPaletteCodec().encode(palette)
            try data.write(to: url, options: [.atomic])
        } catch {
            present(error: error, operation: "ase-export")
        }
    }
}
