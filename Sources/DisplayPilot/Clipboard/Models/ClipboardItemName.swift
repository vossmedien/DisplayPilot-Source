import Foundation

/// Encrypted user metadata, independent of content identity and copy recency.
/// A nil value with a version represents an explicit return to the automatic title.
struct ClipboardItemName: Codable, Equatable, Sendable {
    static let maximumLength = 160
    var value: String?
    var version: ClipboardSyncVersion

    init(value: String?, version: ClipboardSyncVersion) throws {
        self.value = try Self.normalized(value)
        self.version = version
    }

    static func normalized(_ value: String?) throws -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= maximumLength,
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { throw ClipboardItemNameError.invalidName }
        return trimmed.isEmpty ? nil : trimmed
    }

    static func newest(_ names: [Self?]) -> Self? {
        names.compactMap { $0 }.max { lhs, rhs in
            if lhs.version != rhs.version { return rhs.version.isNewer(than: lhs.version) }
            // Deterministic even for an inconsistent imported version. A reset wins ties.
            if lhs.value == nil { return false }
            if rhs.value == nil { return true }
            return (lhs.value ?? "") < (rhs.value ?? "")
        }
    }

    private enum CodingKeys: String, CodingKey { case value, version }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            value: container.decodeIfPresent(String.self, forKey: .value),
            version: container.decode(ClipboardSyncVersion.self, forKey: .version)
        )
    }
}

enum ClipboardItemNameError: LocalizedError {
    case invalidName

    var errorDescription: String? {
        L10n.string("clipboard.itemName.invalid", "Verwende einen Namen mit höchstens 160 Zeichen ohne Zeilenumbrüche.")
    }
}
