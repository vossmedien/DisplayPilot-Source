import Foundation

/// Only opaque identifiers, versions and sealed-file digests are stored here.
/// Vault plaintext remains in memory during an authenticated sync operation.
struct ProtectedVaultSyncJournal: Codable, Sendable {
    static let metadataKey = "protectedVaultJournalV1"
    var keyEpoch: Int?
    var entries: [String: Entry] = [:]

    struct Entry: Codable, Sendable {
        var version: ClipboardSyncVersion
        var sealedDigest: Data?
        var isDeleted: Bool
        var isPending: Bool
        var transportRevision: String?
        var transportMetadata: Data?
        /// Dropped or never stored by this Mac: absent locally without being deleted.
        var isEvicted: Bool?
    }
}

enum ProtectedVaultSyncState: Equatable, Sendable {
    case disabled
    case preparing
    case syncing
    case waitingForUnlock
    case upToDate
    case failed
}
