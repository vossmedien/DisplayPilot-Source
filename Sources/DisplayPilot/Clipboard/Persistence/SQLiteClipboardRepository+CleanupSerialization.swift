import Foundation

extension SQLiteClipboardRepository {
    func delete(id: String) async throws {
        _ = try await withSerializedMutation {
            try Task.checkCancellation()
            return try await deleteItemsSerialized(ids: [id])
        }
    }

    func deleteItems(ids: Set<String>) async throws -> ClipboardRepositoryCleanupResult {
        try await withSerializedMutation {
            try await deleteItemsSerialized(ids: ids)
        }
    }

    func deleteHistory(copiedAfter date: Date) async throws -> ClipboardRepositoryCleanupResult {
        try await withSerializedMutation {
            try await deleteHistorySerialized(copiedAfter: date)
        }
    }

    func deleteAll() async throws {
        try await withSerializedMutation {
            try await deleteAllSerialized()
        }
    }

    func resetStorageAndEncryption() async throws {
        try await withSerializedMutation {
            try await resetStorageAndEncryptionSerialized()
        }
    }

    func cleanup(
        expiredBefore: Date?,
        maximumStorageBytes: Int64
    ) async throws -> ClipboardRepositoryCleanupResult {
        try await withSerializedMutation {
            try await cleanupSerialized(
                expiredBefore: expiredBefore,
                maximumStorageBytes: maximumStorageBytes
            )
        }
    }
}
