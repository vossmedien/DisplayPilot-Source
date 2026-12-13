import Foundation

extension SQLiteClipboardRepository {
    func updateOrganizationSerialized(
        itemID: String,
        isPinned: Bool,
        collectionIDs: Set<String>
    ) async throws -> ClipboardItem {
        try Task.checkCancellation()
        guard var item = try await item(id: itemID) else { throw ClipboardLibraryError.itemUnavailable }
        let validCollectionIDs = Set(try await collections().map(\.id))
        try Task.checkCancellation()
        item.isPinned = isPinned
        item.collectionIDs = collectionIDs.intersection(validCollectionIDs)
        let connection = try preparedConnection()
        try await persistOrganization(for: item, connection: connection)
        return item
    }

    func items(
        inCollection collectionID: String,
        matching query: ClipboardSearchQuery,
        beforeSequence: Int64?
    ) async throws -> [ClipboardItem] {
        let reader = try preparedSearchReader()
        let tokens = try await blindIndex.queryTokens(for: query.text)
        let rows = try await reader.collectionCandidateRows(
            collectionID: collectionID,
            tokens: tokens,
            beforeSequence: beforeSequence,
            limit: query.limit
        )
        var items: [ClipboardItem] = []
        for row in rows {
            let item = try await decode(row: row)
            guard matches(item, query: query) else { continue }
            items.append(item)
            if items.count == query.limit { break }
        }
        return items
    }

    func items(matching rule: SmartCollectionRule, query: ClipboardSearchQuery) async throws -> [ClipboardItem] {
        var merged = query
        merged.kinds = mergedFilter(merged.kinds, rule.kinds)
        merged.classifications = mergedFilter(merged.classifications, rule.classifications)
        merged.sourceBundleIdentifiers = mergedFilter(
            merged.sourceBundleIdentifiers,
            rule.sourceBundleIdentifiers
        )
        merged.deviceIdentifiers = mergedFilter(merged.deviceIdentifiers, rule.deviceIdentifiers)
        merged.displayIdentifiers = mergedFilter(merged.displayIdentifiers, rule.displayIdentifiers)
        merged.workspaceIdentifiers = mergedFilter(merged.workspaceIdentifiers, rule.workspaceIdentifiers)
        merged.projectIdentifiers = mergedFilter(merged.projectIdentifiers, rule.projectIdentifiers)
        if let range = rule.dateScope.dateRange() {
            merged.dateRange = intersect(merged.dateRange, range)
        }
        if rule.requiresPinned == true { merged.pinnedOnly = true }
        let candidates = try await search(merged)
        return candidates.filter { item in
            rule.requiresPinned != false || !item.isPinned
        }
    }

    func collectionIDs(itemID: String, connection: ClipboardSQLiteConnection) throws -> Set<String> {
        let statement = try connection.statement(
            "SELECT collection_id FROM clipboard_collection_items WHERE item_id = ?",
            operation: "read collection memberships"
        )
        try statement.bind(itemID, at: 1)
        var values: Set<String> = []
        while try statement.step() {
            guard let id = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            values.insert(id)
        }
        return values
    }

    func collectionMembershipTimestamps(
        itemIDs: Set<String>,
        connection: ClipboardSQLiteConnection
    ) throws -> [String: TimeInterval] {
        guard !itemIDs.isEmpty else { return [:] }
        let statement = try connection.statement(
            "SELECT collection_id, added_at FROM clipboard_collection_items WHERE item_id = ?",
            operation: "read collection membership timestamps"
        )
        var values: [String: TimeInterval] = [:]
        for itemID in itemIDs.sorted() {
            try statement.bind(itemID, at: 1)
            while try statement.step() {
                guard let collectionID = statement.text(at: 0) else {
                    throw ClipboardDatabaseError.corrupt
                }
                let timestamp = statement.double(at: 1)
                values[collectionID] = min(values[collectionID] ?? timestamp, timestamp)
            }
            try statement.reset()
        }
        return values
    }

    func replaceCollectionMemberships(
        _ collectionIDs: Set<String>,
        itemID: String,
        addedAtByCollectionID: [String: TimeInterval] = [:],
        connection: ClipboardSQLiteConnection
    ) throws {
        let delete = try connection.statement(
            "DELETE FROM clipboard_collection_items WHERE item_id = ?",
            operation: "delete collection memberships"
        )
        try delete.bind(itemID, at: 1)
        _ = try delete.step()
        guard !collectionIDs.isEmpty else { return }

        let insert = try connection.statement(
            "INSERT INTO clipboard_collection_items(collection_id, item_id, added_at) VALUES(?, ?, ?)",
            operation: "insert collection membership"
        )
        let fallbackTimestamp = Date().timeIntervalSince1970
        for collectionID in collectionIDs.sorted() {
            try insert.bind(collectionID, at: 1)
            try insert.bind(itemID, at: 2)
            try insert.bind(addedAtByCollectionID[collectionID] ?? fallbackTimestamp, at: 3)
            _ = try insert.step()
            try insert.reset()
        }
    }

    private func persistOrganization(
        for item: ClipboardItem,
        connection: ClipboardSQLiteConnection
    ) async throws {
        let membershipTimestamps = try collectionMembershipTimestamps(
            itemIDs: Set([item.id]),
            connection: connection
        )
        let read = try connection.statement(
            "SELECT encrypted_payload, storage_bytes FROM clipboard_items WHERE id = ? LIMIT 1",
            operation: "read clipboard organization payload"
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
        stored.isPinned = item.isPinned
        stored.collectionIDs = item.collectionIDs
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let updatedPayload = try await crypto.seal(
            try encoder.encode(stored),
            purpose: .itemPayload,
            authenticatedContext: itemContext(id: item.id)
        )
        try Task.checkCancellation()
        let updatedStorageBytes = previousStorageBytes
            - Int64(previousEncryptedPayload.count)
            + Int64(updatedPayload.count)

        try connection.transaction {
            let update = try connection.statement(
                "UPDATE clipboard_items SET is_pinned = ?, encrypted_payload = ?, storage_bytes = ?, updated_at = ? WHERE id = ?",
                operation: "update clipboard organization"
            )
            try update.bind(Int64(item.isPinned ? 1 : 0), at: 1)
            try update.bind(updatedPayload, at: 2)
            try update.bind(updatedStorageBytes, at: 3)
            try update.bind(Date().timeIntervalSince1970, at: 4)
            try update.bind(item.id, at: 5)
            _ = try update.step()
            try replaceCollectionMemberships(
                item.collectionIDs,
                itemID: item.id,
                addedAtByCollectionID: membershipTimestamps,
                connection: connection
            )
            try recordHistorySyncChange(id: item.id, operation: "upsert", connection: connection)
        }
    }

    private func mergedFilter<Value: Hashable>(_ lhs: Set<Value>, _ rhs: Set<Value>) -> Set<Value> {
        if lhs.isEmpty { return rhs }
        if rhs.isEmpty { return lhs }
        return lhs.intersection(rhs)
    }

    private func intersect(_ lhs: ClosedRange<Date>?, _ rhs: ClosedRange<Date>) -> ClosedRange<Date> {
        guard let lhs else { return rhs }
        let lower = max(lhs.lowerBound, rhs.lowerBound)
        let upper = max(lower, min(lhs.upperBound, rhs.upperBound))
        return lower...upper
    }
}
