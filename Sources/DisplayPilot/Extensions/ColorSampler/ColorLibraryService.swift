import Foundation

actor ColorLibraryService {
    private static let recentKey = "recent-colors"
    private static let palettesKey = "palettes"

    private let dataStore: any ExtensionDataStoring
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(dataStore: any ExtensionDataStoring) {
        self.dataStore = dataStore
        encoder = JSONEncoder()
        decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    func recentColors() async throws -> [SavedColor] {
        guard let data = try await dataStore.data(forKey: Self.recentKey, extensionID: .colorSampler) else { return [] }
        return Array(try decoder.decode([SavedColor].self, from: data).prefix(200))
    }

    @discardableResult
    func record(
        value: ColorValue,
        formattedValue: String,
        maximumCount: Int
    ) async throws -> SavedColor {
        var colors = try await recentColors()
        let tolerance = 1.0 / 65_535.0
        colors.removeAll { existing in
            abs(existing.value.red - value.red) <= tolerance &&
                abs(existing.value.green - value.green) <= tolerance &&
                abs(existing.value.blue - value.blue) <= tolerance &&
                abs(existing.value.alpha - value.alpha) <= tolerance
        }
        let entry = SavedColor(value: value, formattedValue: formattedValue)
        colors.insert(entry, at: 0)
        let pinned = colors.filter(\.isPinned)
        let unpinned = colors.filter { !$0.isPinned }
        colors = Array((pinned + unpinned).prefix(min(max(maximumCount, 10), 200)))
        try await dataStore.setData(try encoder.encode(colors), forKey: Self.recentKey, extensionID: .colorSampler)
        return entry
    }

    func palettes() async throws -> [ColorPalette] {
        guard let data = try await dataStore.data(forKey: Self.palettesKey, extensionID: .colorSampler) else { return [] }
        return Array(try decoder.decode([ColorPalette].self, from: data).prefix(100))
    }

    func saveRecentColor(_ color: SavedColor) async throws {
        var colors = try await recentColors()
        guard let index = colors.firstIndex(where: { $0.id == color.id }) else { return }
        var normalized = color
        normalized.name = color.name.map {
            String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        }
        colors[index] = normalized
        try await dataStore.setData(try encoder.encode(colors), forKey: Self.recentKey, extensionID: .colorSampler)
    }

    func deleteRecentColor(id: String) async throws {
        var colors = try await recentColors()
        colors.removeAll { $0.id == id }
        try await dataStore.setData(try encoder.encode(colors), forKey: Self.recentKey, extensionID: .colorSampler)
    }

    func savePalette(_ palette: ColorPalette) async throws {
        var all = try await palettes()
        var normalized = palette
        normalized.name = String(palette.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        normalized.colors = Array(palette.colors.prefix(1_000))
        normalized.updatedAt = Date()
        if let index = all.firstIndex(where: { $0.id == palette.id }) {
            all[index] = normalized
        } else {
            guard all.count < 100 else { throw DisplayPilotExtensionError.storageLimitExceeded }
            all.append(normalized)
        }
        try await dataStore.setData(try encoder.encode(all), forKey: Self.palettesKey, extensionID: .colorSampler)
    }

    func deletePalette(id: String) async throws {
        var all = try await palettes()
        all.removeAll { $0.id == id }
        try await dataStore.setData(try encoder.encode(all), forKey: Self.palettesKey, extensionID: .colorSampler)
    }

    func add(_ color: SavedColor, toPaletteID paletteID: String) async throws {
        var all = try await palettes()
        guard let index = all.firstIndex(where: { $0.id == paletteID }) else { return }
        all[index].colors.removeAll { $0.id == color.id }
        all[index].colors.append(color)
        all[index].colors = Array(all[index].colors.prefix(1_000))
        all[index].updatedAt = Date()
        try await dataStore.setData(try encoder.encode(all), forKey: Self.palettesKey, extensionID: .colorSampler)
    }

    func reset() async throws {
        try await dataStore.reset(extensionID: .colorSampler)
    }
}
