import Foundation

struct CommandPaletteRecentEntry: Codable, Equatable, Sendable {
    var commandID: String
    var useCount: Int

    func normalized() -> CommandPaletteRecentEntry? {
        let trimmedID = commandID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return nil }
        return CommandPaletteRecentEntry(
            commandID: trimmedID,
            useCount: min(max(useCount, 1), 10_000)
        )
    }

    // Intentionally excludes the legacy `lastUsedAt` key. Older payloads are
    // still decodable because unknown keys are ignored, while new ranking data
    // contains only the command ID and its local usage counter.
    private enum CodingKeys: String, CodingKey {
        case commandID, useCount
    }
}

struct CommandPaletteSettings: Codable, Equatable, Sendable {
    var favoriteCommandIDs: [String]
    var recentEntries: [CommandPaletteRecentEntry]
    var isQuickPanelEnabled: Bool
    var quickPanelOriginX: Double?
    var quickPanelOriginY: Double?

    init(
        favoriteCommandIDs: [String] = [],
        recentEntries: [CommandPaletteRecentEntry] = [],
        isQuickPanelEnabled: Bool = false,
        quickPanelOriginX: Double? = nil,
        quickPanelOriginY: Double? = nil
    ) {
        self.favoriteCommandIDs = favoriteCommandIDs
        self.recentEntries = recentEntries
        self.isQuickPanelEnabled = isQuickPanelEnabled
        self.quickPanelOriginX = quickPanelOriginX
        self.quickPanelOriginY = quickPanelOriginY
    }

    func normalized() -> CommandPaletteSettings {
        var seenFavorites = Set<String>()
        let favorites = favoriteCommandIDs.compactMap { value -> String? in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seenFavorites.insert(trimmed).inserted else { return nil }
            return trimmed
        }.prefix(30)

        var orderedIDs: [String] = []
        var useCountByID: [String: Int] = [:]
        for entry in recentEntries.compactMap({ $0.normalized() }) {
            if useCountByID[entry.commandID] == nil {
                orderedIDs.append(entry.commandID)
            }
            useCountByID[entry.commandID] = min(
                (useCountByID[entry.commandID] ?? 0) + entry.useCount,
                10_000
            )
        }

        return CommandPaletteSettings(
            favoriteCommandIDs: Array(favorites),
            recentEntries: orderedIDs.prefix(30).map {
                CommandPaletteRecentEntry(commandID: $0, useCount: useCountByID[$0] ?? 1)
            },
            isQuickPanelEnabled: isQuickPanelEnabled,
            quickPanelOriginX: quickPanelOriginX.flatMap { $0.isFinite ? min(max($0, -100_000), 100_000) : nil },
            quickPanelOriginY: quickPanelOriginY.flatMap { $0.isFinite ? min(max($0, -100_000), 100_000) : nil }
        )
    }

    private enum CodingKeys: String, CodingKey {
        case favoriteCommandIDs, recentEntries, isQuickPanelEnabled, quickPanelOriginX, quickPanelOriginY
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        favoriteCommandIDs = try container.decodeIfPresent([String].self, forKey: .favoriteCommandIDs) ?? []
        recentEntries = try container.decodeIfPresent([CommandPaletteRecentEntry].self, forKey: .recentEntries) ?? []
        isQuickPanelEnabled = try container.decodeIfPresent(Bool.self, forKey: .isQuickPanelEnabled) ?? false
        quickPanelOriginX = try container.decodeIfPresent(Double.self, forKey: .quickPanelOriginX)
        quickPanelOriginY = try container.decodeIfPresent(Double.self, forKey: .quickPanelOriginY)
    }
}
