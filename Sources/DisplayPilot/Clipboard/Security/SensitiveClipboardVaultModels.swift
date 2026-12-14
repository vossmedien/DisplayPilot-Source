import CryptoKit
import Foundation
import Security

struct SensitiveClipboardVaultRecord: Codable, Equatable, Identifiable, Sendable {
    /// Where a protected record came from. Automatic capture may evict only its
    /// own records; anything the user saved or moved in stays protected.
    enum Origin: String, Codable, Sendable {
        case automatic
        case userSaved
    }

    /// The protected formats carry up to 200,000 characters per record. A move
    /// must never silently shorten content, so callers validate against this.
    static let maximumTextCharacters = 200_000

    let id: String
    let text: String
    let title: String
    var customName: ClipboardItemName?
    let sourceExtensionID: String
    let sourceWebURL: String?
    let createdAt: Date
    /// Records written before this field existed decode as `.automatic`, which
    /// keeps every legacy entry readable and evictable exactly as before.
    var origin: Origin

    init(
        id: String = UUID().uuidString,
        text: String,
        title: String,
        customName: ClipboardItemName? = nil,
        sourceExtensionID: String,
        sourceWebURL: String? = nil,
        createdAt: Date = Date(),
        origin: Origin = .automatic
    ) {
        self.id = id
        self.text = Self.boundedText(text)
        self.title = String(title.prefix(160))
        self.customName = customName
        self.sourceExtensionID = String(sourceExtensionID.prefix(256))
        self.sourceWebURL = ClipboardSourceURL.sanitized(sourceWebURL)
        self.createdAt = createdAt
        self.origin = origin
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, title, customName, sourceExtensionID, sourceWebURL, createdAt, origin
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        title = try container.decode(String.self, forKey: .title)
        customName = try container.decodeIfPresent(ClipboardItemName.self, forKey: .customName)
        sourceExtensionID = try container.decode(String.self, forKey: .sourceExtensionID)
        sourceWebURL = try container.decodeIfPresent(String.self, forKey: .sourceWebURL)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        origin = try container.decodeIfPresent(Origin.self, forKey: .origin) ?? .automatic
    }

    var displayName: String { customName?.value ?? title }

    static func fitsUnboundedText(_ text: String) -> Bool {
        text.count <= maximumTextCharacters
    }

    /// Automatic capture keeps its historical truncation; explicit moves check
    /// `fitsUnboundedText` first and therefore never reach this shortening.
    static func boundedText(_ text: String) -> String {
        text.count <= maximumTextCharacters ? text : String(text.prefix(maximumTextCharacters))
    }
}

protocol SensitiveClipboardVaultStoring: Sendable {
    func hasStoredRecords() async -> Bool
    func records(reason: String) async throws -> [SensitiveClipboardVaultRecord]
    /// Returns only a current authenticated snapshot, without requesting authentication.
    func recordsIfUnlocked() async throws -> [SensitiveClipboardVaultRecord]?
    func saveAutomatically(
        text: String,
        title: String,
        sourceExtensionID: String,
        sourceWebURL: String?
    ) async throws -> SensitiveClipboardVaultRecord
    func recordCopy(id: String, at: Date) async throws -> SensitiveClipboardVaultRecord?
    func rename(id: String, name: String?) async throws -> SensitiveClipboardVaultRecord
    func delete(id: String, reason: String) async throws
    func deleteRecords(ids: Set<String>, reason: String) async throws
    func lock() async
    /// Reports whether a planned move fits without evicting existing records.
    func moveCapacity(for texts: [String]) async throws -> SensitiveClipboardVaultMoveCapacity
    /// Stores all records of an explicit move in one atomic write, without
    /// evicting or truncating anything.
    func saveForMove(
        _ drafts: [SensitiveClipboardVaultMoveDraft]
    ) async throws -> [SensitiveClipboardVaultRecord]
}

extension SensitiveClipboardVaultStoring {
    func moveCapacity(for texts: [String]) async throws -> SensitiveClipboardVaultMoveCapacity {
        _ = texts
        return .unlimited
    }

    func saveForMove(
        _ drafts: [SensitiveClipboardVaultMoveDraft]
    ) async throws -> [SensitiveClipboardVaultRecord] {
        var records: [SensitiveClipboardVaultRecord] = []
        for draft in drafts {
            records.append(try await saveAutomatically(
                text: draft.text,
                title: draft.title,
                sourceExtensionID: draft.sourceExtensionID,
                sourceWebURL: draft.sourceWebURL
            ))
        }
        return records
    }
}

extension SensitiveClipboardVaultStoring {
    func deleteRecords(ids: Set<String>, reason: String) async throws {
        guard !ids.isEmpty else { return }
        // Single-record adapters retain their existing contract. A batch needs
        // an atomic implementation; never silently turn it into N deletions.
        guard ids.count == 1, let id = ids.first else {
            throw SensitiveClipboardVaultError.authenticationFailed
        }
        try await delete(id: id, reason: reason)
    }

    func hasStoredRecords() async -> Bool { false }
    func recordsIfUnlocked() async throws -> [SensitiveClipboardVaultRecord]? { nil }
    func recordCopy(id _: String, at _: Date) async throws -> SensitiveClipboardVaultRecord? { nil }
    func rename(id: String, name: String?) async throws -> SensitiveClipboardVaultRecord {
        throw SensitiveClipboardVaultError.authenticationFailed
    }
}

struct SensitiveClipboardVaultFileOperations: Sendable {
    var write: @Sendable (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }
    var remove: @Sendable (URL) throws -> Void = { url in
        try FileManager.default.removeItem(at: url)
    }
}

protocol SensitiveClipboardVaultKeyProviding: Sendable {
    func authenticatedKey(reason: String) async throws -> SymmetricKey
}

protocol SensitiveClipboardVaultSealingKeyProviding: Sendable {
    func sealingPublicKeyDER() async throws -> Data
    func authenticatedOpeningPrivateKey(reason: String) async throws -> Data
}

protocol SensitiveClipboardVaultAuthenticationClearing: Sendable {
    func clearAuthenticationSession() async
}

