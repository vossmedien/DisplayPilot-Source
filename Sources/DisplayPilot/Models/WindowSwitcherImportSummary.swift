import Carbon.HIToolbox
import Foundation

struct AltTabPreferenceImportSummary: Codable, Equatable, Sendable {
    var importedAt: Date
    var sourceVersion: String?
    var importedKeys: [String]

    init(
        importedAt: Date = Date(),
        sourceVersion: String? = nil,
        importedKeys: [String] = []
    ) {
        self.importedAt = importedAt
        self.sourceVersion = sourceVersion
        self.importedKeys = importedKeys.sorted()
    }
}

extension AppHotKey {
    static let defaultWindowSwitcher = AppHotKey(
        keyCode: 48,
        modifiers: UInt32(optionKey),
        keyLabel: "Tab"
    )
}
