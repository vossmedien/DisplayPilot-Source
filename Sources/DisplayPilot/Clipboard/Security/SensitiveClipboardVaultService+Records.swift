import CryptoKit
import Foundation

private enum SensitiveVaultRecordOrigin: Equatable { case sealed, legacy }

private struct SensitiveVaultRecordEntry {
    var record: SensitiveClipboardVaultRecord
    var origin: SensitiveVaultRecordOrigin
    var storagePosition: Int
}

extension SensitiveClipboardVaultService {
    func finishReadingRecords(
        hasSealed: Bool,
        hasLegacy: Bool,
        openingPrivateKey: Data?,
        legacyKey: SymmetricKey?,
        sealingPublicKey: Data?,
        populatesCache: Bool
    ) throws -> [SensitiveClipboardVaultRecord] {
        let sealed = hasSealed ? try sealedFile() : SensitiveClipboardVaultSealedFile()
        let sealedValues = try sealed.records.map { envelope in
            guard let openingPrivateKey else { throw SensitiveClipboardVaultError.invalidKey }
            return try SensitiveClipboardVaultSealedCrypto.open(
                envelope,
                privateKeyData: openingPrivateKey
            )
        }
        let legacyValues: [SensitiveClipboardVaultRecord]
        if hasLegacy {
            guard let legacyKey else { throw SensitiveClipboardVaultError.invalidKey }
            legacyValues = try openLegacy(using: legacyKey)
        } else {
            legacyValues = []
        }
        let entries = sealedValues.enumerated().map {
            SensitiveVaultRecordEntry(record: $0.element, origin: .sealed, storagePosition: $0.offset)
        } + legacyValues.enumerated().map {
            SensitiveVaultRecordEntry(record: $0.element, origin: .legacy, storagePosition: $0.offset)
        }
        var seenIDs: Set<String> = []
        var indexByDigest: [Data: Int] = [:]
        var retained: [SensitiveVaultRecordEntry] = []
        for entry in entries.sorted(by: sensitiveVaultEntryIsNewer) {
            let digest = contentDigest(entry.record.text)
            if let index = indexByDigest[digest] {
                retained[index].record.customName = ClipboardItemName.newest([
                    retained[index].record.customName, entry.record.customName
                ])
                // Merging duplicates must never downgrade a user-saved record
                // into an evictable one.
                if entry.record.origin == .userSaved { retained[index].record.origin = .userSaved }
                continue
            }
            guard !seenIDs.contains(entry.record.id), retained.count < Self.maximumRecords else { continue }
            seenIDs.insert(entry.record.id)
            indexByDigest[digest] = retained.count
            retained.append(entry)
        }
        let records = retained.map(\.record)
        var hasNameChanges = false
        let envelopes = try retained.map { entry in
            if entry.origin == .sealed, entry.record == sealedValues[entry.storagePosition] {
                return sealed.records[entry.storagePosition]
            }
            hasNameChanges = true
            guard let sealingPublicKey else { throw SensitiveClipboardVaultError.invalidKey }
            return try SensitiveClipboardVaultSealedCrypto.seal(entry.record, publicKeyDER: sealingPublicKey)
        }
        if hasLegacy || hasNameChanges || envelopes.count != sealed.records.count {
            // Keep the legacy ciphertext until the complete canonical file is durable.
            // A failed write/removal must not publish a successful cleanup or unlock.
            try Task.checkCancellation()
            var consolidated = sealed
            consolidated.records = envelopes
            let retainedIDs = Set(records.map(\.id))
            consolidated.noteEvictions(entries.map(\.record.id).filter { !retainedIDs.contains($0) })
            try writeSealed(consolidated)
            if hasLegacy {
                try Task.checkCancellation()
                try fileOperations.remove(vaultURL())
            }
        }
        try Task.checkCancellation()
        if populatesCache {
            // Only automatically captured content is recognised by digest; a
            // user-saved record must never be displaced by a later capture.
            automaticRecordIDsByDigest = Dictionary(uniqueKeysWithValues: records
                .filter { $0.customName == nil && $0.origin == .automatic }
                .map { (contentDigest($0.text), $0.id) })
            authenticatedRecordsByID = Dictionary(uniqueKeysWithValues: zip(records, envelopes).map {
                ($0.0.id, AuthenticatedRecord(record: $0.0, envelope: $0.1))
            })
            hasAuthenticatedSnapshot = true
        }
        return records
    }
}

private func sensitiveVaultEntryIsNewer(
    _ lhs: SensitiveVaultRecordEntry,
    _ rhs: SensitiveVaultRecordEntry
) -> Bool {
    if lhs.record.createdAt != rhs.record.createdAt { return lhs.record.createdAt > rhs.record.createdAt }
    if lhs.origin != rhs.origin { return lhs.origin == .sealed }
    return lhs.storagePosition < rhs.storagePosition
}
