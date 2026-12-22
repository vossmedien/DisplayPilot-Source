import Foundation

extension ProtectedVaultSyncService {
    func rekeyJournalIfNeeded(
        _ journal: inout ProtectedVaultSyncJournal,
        operation: UInt64
    ) async throws {
        guard journal.keyEpoch != keyEpoch else { return }
        for id in journal.entries.keys.sorted() {
            try validate(operation)
            guard var entry = journal.entries[id], entry.isEvicted != true else { continue }
            entry.version = ClipboardSyncVersion(
                modifiedAt: Self.transportStableNow(),
                logicalClock: try await repository.reserveSyncLogicalClock(),
                originDeviceIdentifier: localDeviceIdentifier
            )
            entry.isPending = true
            journal.entries[id] = entry
        }
        journal.keyEpoch = keyEpoch
        try await saveJournal(journal)
    }
}
