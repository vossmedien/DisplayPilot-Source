import Foundation

extension SQLiteClipboardRepository {
    func updateClassificationsSerialized(
        itemID: String,
        classifications: Set<ClipboardClassification>
    ) async throws {
        guard !classifications.isEmpty else { return }
        let connection = try preparedConnection()
        let read = try connection.statement(
            "SELECT encrypted_payload, storage_bytes FROM clipboard_items WHERE id = ? LIMIT 1",
            operation: "read clipboard classification payload"
        )
        try read.bind(itemID, at: 1)
        guard try read.step() else { throw ClipboardLibraryError.itemUnavailable }
        let previousPayload = read.data(at: 0)
        let previousStorageBytes = read.int64(at: 1)
        let plaintext = try await crypto.open(
            previousPayload,
            purpose: .itemPayload,
            authenticatedContext: itemContext(id: itemID)
        )
        var stored = try PropertyListDecoder().decode(StoredClipboardItem.self, from: plaintext)
        guard stored.id == itemID else { throw ClipboardDatabaseError.corrupt }
        let previousClassifications = stored.classifications
        stored.classifications.formUnion(classifications)
        guard stored.classifications != previousClassifications else { return }

        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let updatedPayload = try await crypto.seal(
            try encoder.encode(stored),
            purpose: .itemPayload,
            authenticatedContext: itemContext(id: itemID)
        )
        let updatedStorageBytes = previousStorageBytes
            - Int64(previousPayload.count)
            + Int64(updatedPayload.count)
        try connection.transaction {
            let update = try connection.statement(
                "UPDATE clipboard_items SET encrypted_payload = ?, storage_bytes = ?, updated_at = ? WHERE id = ?",
                operation: "update clipboard classifications"
            )
            try update.bind(updatedPayload, at: 1)
            try update.bind(updatedStorageBytes, at: 2)
            try update.bind(Date().timeIntervalSince1970, at: 3)
            try update.bind(itemID, at: 4)
            _ = try update.step()
            try recordHistorySyncChange(id: itemID, operation: "upsert", connection: connection)
        }
    }

    func updateOCRTextSerialized(itemID: String, text: String) async throws {
        let normalizedText = String(
            text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200_000)
        )
        guard !normalizedText.isEmpty else { return }
        let connection = try preparedConnection()
        let read = try connection.statement(
            "SELECT encrypted_payload, storage_bytes FROM clipboard_items WHERE id = ? LIMIT 1",
            operation: "read clipboard enrichment payload"
        )
        try read.bind(itemID, at: 1)
        guard try read.step() else { throw ClipboardLibraryError.itemUnavailable }
        let previousPayload = read.data(at: 0)
        let previousStorageBytes = read.int64(at: 1)
        let plaintext = try await crypto.open(
            previousPayload,
            purpose: .itemPayload,
            authenticatedContext: itemContext(id: itemID)
        )
        var stored = try PropertyListDecoder().decode(StoredClipboardItem.self, from: plaintext)
        guard stored.id == itemID else { throw ClipboardDatabaseError.corrupt }
        stored.ocrText = normalizedText
        stored.classifications.insert(.text)

        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let updatedPayload = try await crypto.seal(
            try encoder.encode(stored),
            purpose: .itemPayload,
            authenticatedContext: itemContext(id: itemID)
        )
        let additionalTokens = try await blindIndex.itemTokens(for: normalizedText)
        let updatedStorageBytes = previousStorageBytes
            - Int64(previousPayload.count)
            + Int64(updatedPayload.count)

        try connection.transaction {
            let update = try connection.statement(
                "UPDATE clipboard_items SET encrypted_payload = ?, storage_bytes = ?, updated_at = ? WHERE id = ?",
                operation: "update clipboard OCR enrichment"
            )
            try update.bind(updatedPayload, at: 1)
            try update.bind(updatedStorageBytes, at: 2)
            try update.bind(Date().timeIntervalSince1970, at: 3)
            try update.bind(itemID, at: 4)
            _ = try update.step()

            let insert = try connection.statement(
                "INSERT OR IGNORE INTO clipboard_search_tokens(item_id, token) VALUES(?, ?)",
                operation: "index clipboard OCR enrichment"
            )
            for token in additionalTokens {
                try insert.bind(itemID, at: 1)
                try insert.bind(token, at: 2)
                _ = try insert.step()
                try insert.reset()
            }
            try recordHistorySyncChange(id: itemID, operation: "upsert", connection: connection)
        }
    }
}
