import Foundation

extension SensitiveClipboardVaultService {
    func recordsIfUnlocked() async throws -> [SensitiveClipboardVaultRecord]? {
        try Task.checkCancellation()
        guard cacheResetDepth == 0, hasAuthenticatedSnapshot else { return nil }
        do {
            guard try !hasStoredData(at: vaultURL()) else {
                invalidateAuthenticatedSnapshot()
                return nil
            }
            let file = try sealedFile()
            guard authenticatedSnapshotMatches(file) else {
                invalidateAuthenticatedSnapshot()
                return nil
            }
            // Match every envelope before exposing any cached plaintext. A changed
            // or unknown payload requires a new explicit unlock, never a background prompt.
            let records = file.records.enumerated().sorted {
                if $0.element.createdAt != $1.element.createdAt {
                    return $0.element.createdAt > $1.element.createdAt
                }
                return $0.offset < $1.offset
            }.compactMap { authenticatedRecordsByID[$0.element.id]?.record }
            try Task.checkCancellation()
            let retainedIDs = Set(file.records.map(\.id))
            authenticatedRecordsByID = authenticatedRecordsByID.filter { retainedIDs.contains($0.key) }
            automaticRecordIDsByDigest = automaticRecordIDsByDigest.filter { retainedIDs.contains($0.value) }
            return records
        } catch {
            invalidateAuthenticatedSnapshot()
            throw error
        }
    }

    func authenticatedSnapshotMatches(_ file: SensitiveClipboardVaultSealedFile) -> Bool {
        guard hasAuthenticatedSnapshot,
              Set(file.records.map(\.id)).count == file.records.count else { return false }
        return file.records.allSatisfy { envelope in
            authenticatedRecordsByID[envelope.id]?.matches(envelope) == true
        }
    }

    func invalidateAuthenticatedSnapshot() {
        hasAuthenticatedSnapshot = false
        authenticatedRecordsByID.removeAll()
    }
}
