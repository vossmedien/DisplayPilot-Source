import Foundation

extension SQLiteClipboardRepository {
    func updateCollectionMembershipsSerialized(
        itemIDs: [String],
        snippetIDs: [String],
        from sourceCollectionID: String?,
        to destinationCollectionID: String
    ) async throws -> ClipboardCollectionMembershipUpdate {
        try Task.checkCancellation()
        struct PreparedItem {
            var item: ClipboardItem
            var encryptedPayload: Data
            var storageBytes: Int64
            var membershipTimestamps: [String: TimeInterval]
        }
        struct PreparedSnippet {
            var snippet: ClipboardSnippet
            var encryptedPayload: Data
        }

        let validCollectionIDs = Set(try await collections().map(\.id))
        guard validCollectionIDs.contains(destinationCollectionID) else {
            throw ClipboardLibraryError.collectionUnavailable
        }
        let normalizedSource = sourceCollectionID.flatMap {
            validCollectionIDs.contains($0) && $0 != destinationCollectionID ? $0 : nil
        }
        let connection = try preparedConnection()
        let now = Date()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary

        var preparedItems: [PreparedItem] = []
        for itemID in Array(Set(itemIDs)).sorted() {
            guard var item = try await item(id: itemID) else {
                throw ClipboardLibraryError.itemUnavailable
            }
            let previousMemberships = item.collectionIDs
            var membershipTimestamps = try collectionMembershipTimestamps(
                itemIDs: Set([item.id]),
                connection: connection
            )
            item.collectionIDs.insert(destinationCollectionID)
            if let normalizedSource { item.collectionIDs.remove(normalizedSource) }
            item.collectionIDs.formIntersection(validCollectionIDs)
            guard item.collectionIDs != previousMemberships else { continue }
            if !previousMemberships.contains(destinationCollectionID) {
                membershipTimestamps[destinationCollectionID] = now.timeIntervalSince1970
            }

            let read = try connection.statement(
                "SELECT encrypted_payload, storage_bytes FROM clipboard_items WHERE id = ? LIMIT 1",
                operation: "read clipboard membership payload"
            )
            try read.bind(item.id, at: 1)
            guard try read.step() else { throw ClipboardLibraryError.itemUnavailable }
            let previousEncryptedPayload = read.data(at: 0)
            let previousStorageBytes = read.int64(at: 1)
            let decrypted = try await crypto.open(
                previousEncryptedPayload,
                purpose: .itemPayload,
                authenticatedContext: itemContext(id: item.id)
            )
            var stored = try PropertyListDecoder().decode(StoredClipboardItem.self, from: decrypted)
            guard stored.id == item.id else { throw ClipboardDatabaseError.corrupt }
            stored.collectionIDs = item.collectionIDs
            let encryptedPayload = try await crypto.seal(
                try encoder.encode(stored),
                purpose: .itemPayload,
                authenticatedContext: itemContext(id: item.id)
            )
            preparedItems.append(PreparedItem(
                item: item,
                encryptedPayload: encryptedPayload,
                storageBytes: previousStorageBytes
                    - Int64(previousEncryptedPayload.count)
                    + Int64(encryptedPayload.count),
                membershipTimestamps: membershipTimestamps
            ))
        }

        let snippetsByID = Dictionary(uniqueKeysWithValues: try await snippets().map { ($0.id, $0) })
        var preparedSnippets: [PreparedSnippet] = []
        for snippetID in Array(Set(snippetIDs)).sorted() {
            guard var snippet = snippetsByID[snippetID] else {
                throw ClipboardLibraryError.itemUnavailable
            }
            let previousMemberships = snippet.collectionIDs
            snippet.collectionIDs.insert(destinationCollectionID)
            if let normalizedSource { snippet.collectionIDs.remove(normalizedSource) }
            snippet.collectionIDs.formIntersection(validCollectionIDs)
            guard snippet.collectionIDs != previousMemberships else { continue }
            snippet.updatedAt = now
            let encoded = try encoder.encode(snippet)
            guard encoded.count <= 2_097_152 else { throw ClipboardLibraryError.oversizedSnippet }
            let encryptedPayload = try await crypto.seal(
                encoded,
                purpose: .library,
                authenticatedContext: libraryContext(kind: .snippet, id: snippet.id)
            )
            preparedSnippets.append(PreparedSnippet(snippet: snippet, encryptedPayload: encryptedPayload))
        }

        try Task.checkCancellation()
        try connection.transaction {
            for prepared in preparedItems {
                let update = try connection.statement(
                    "UPDATE clipboard_items SET encrypted_payload = ?, storage_bytes = ?, updated_at = ? WHERE id = ?",
                    operation: "update clipboard memberships"
                )
                try update.bind(prepared.encryptedPayload, at: 1)
                try update.bind(prepared.storageBytes, at: 2)
                try update.bind(now.timeIntervalSince1970, at: 3)
                try update.bind(prepared.item.id, at: 4)
                _ = try update.step()
                try replaceCollectionMemberships(
                    prepared.item.collectionIDs,
                    itemID: prepared.item.id,
                    addedAtByCollectionID: prepared.membershipTimestamps,
                    connection: connection
                )
                try recordHistorySyncChange(id: prepared.item.id, operation: "upsert", connection: connection)
            }
            for prepared in preparedSnippets {
                let update = try connection.statement(
                    """
                    INSERT INTO clipboard_snippets(id, encrypted_payload, updated_at) VALUES(?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET encrypted_payload=excluded.encrypted_payload, updated_at=excluded.updated_at
                    """,
                    operation: "update snippet memberships"
                )
                try update.bind(prepared.snippet.id, at: 1)
                try update.bind(prepared.encryptedPayload, at: 2)
                try update.bind(now.timeIntervalSince1970, at: 3)
                _ = try update.step()
                try recordSyncChange(
                    id: prepared.snippet.id,
                    kind: .snippet,
                    operation: "upsert",
                    connection: connection
                )
            }
        }

        return ClipboardCollectionMembershipUpdate(
            items: preparedItems.map(\.item),
            snippets: preparedSnippets.map(\.snippet)
        )
    }
}
