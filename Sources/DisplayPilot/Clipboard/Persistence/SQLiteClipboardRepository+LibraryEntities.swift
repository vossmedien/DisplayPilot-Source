import Foundation

extension SQLiteClipboardRepository {
    func collections() async throws -> [ClipboardCollection] {
        try await libraryEntities(.collection, as: ClipboardCollection.self)
            .sorted(by: Self.collectionOrdering)
    }

    func saveCollectionSerialized(_ collection: ClipboardCollection) async throws {
        try Task.checkCancellation()
        let existing = try await collections()
        var normalized = collection
        normalized.name = try validatedName(collection.name)
        normalized.colorHex = normalizedColor(collection.colorHex)
        normalizeCollectionIcon(&normalized)
        if let previous = existing.first(where: { $0.id == normalized.id }) {
            normalized.createdAt = previous.createdAt
            if normalized.sortRank == previous.sortRank {
                normalized.orderUpdatedAt = previous.orderUpdatedAt
            } else {
                normalized.orderUpdatedAt = Date()
            }
        } else {
            normalized.sortRank = (existing.map(\.sortRank).max() ?? 0) + 1_024
            normalized.orderUpdatedAt = Date()
        }
        normalized.updatedAt = Date()
        try rejectDuplicateName(normalized.name, id: normalized.id, values: existing.map { ($0.id, $0.name) })
        try await saveLibraryEntity(normalized, kind: .collection, updatedAt: normalized.updatedAt)
    }

    func reorderCollectionsSerialized(orderedIDs: [String]) async throws -> [ClipboardCollection] {
        try Task.checkCancellation()
        let existing = try await collections()
        guard orderedIDs.count == existing.count,
              Set(orderedIDs) == Set(existing.map(\.id))
        else { throw ClipboardLibraryError.collectionUnavailable }
        let byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        let now = Date()
        var reordered = orderedIDs.enumerated().compactMap { index, id -> ClipboardCollection? in
            guard var collection = byID[id] else { return nil }
            collection.sortRank = Double(index + 1) * 1_024
            collection.orderUpdatedAt = now
            collection.updatedAt = now
            return collection
        }
        guard reordered.count == existing.count else { throw ClipboardLibraryError.collectionUnavailable }

        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var rows: [(ClipboardCollection, Data)] = []
        rows.reserveCapacity(reordered.count)
        for collection in reordered {
            let encoded = try encoder.encode(collection)
            let encrypted = try await crypto.seal(
                encoded,
                purpose: .library,
                authenticatedContext: libraryContext(kind: .collection, id: collection.id)
            )
            rows.append((collection, encrypted))
        }
        try Task.checkCancellation()
        let connection = try preparedConnection()
        try connection.transaction {
            for (collection, encrypted) in rows {
                let statement = try connection.statement(
                    """
                    UPDATE clipboard_collections SET encrypted_payload = ?, updated_at = ? WHERE id = ?
                    """,
                    operation: "reorder clipboard collections"
                )
                try statement.bind(encrypted, at: 1)
                try statement.bind(now.timeIntervalSince1970, at: 2)
                try statement.bind(collection.id, at: 3)
                _ = try statement.step()
                try recordSyncChange(id: collection.id, kind: .collection, operation: "upsert", connection: connection)
            }
        }
        reordered.sort(by: Self.collectionOrdering)
        return reordered
    }

    func deleteCollectionSerialized(id: String) async throws {
        try Task.checkCancellation()
        let affectedSnippets = try await snippets().filter { $0.collectionIDs.contains(id) }
        let now = Date()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var preparedSnippets: [(snippet: ClipboardSnippet, encryptedPayload: Data)] = []
        preparedSnippets.reserveCapacity(affectedSnippets.count)
        for var snippet in affectedSnippets {
            snippet.collectionIDs.remove(id)
            snippet.updatedAt = now
            let encoded = try encoder.encode(snippet)
            guard encoded.count <= 2_097_152 else { throw ClipboardLibraryError.oversizedSnippet }
            let encrypted = try await crypto.seal(
                encoded,
                purpose: .library,
                authenticatedContext: libraryContext(kind: .snippet, id: snippet.id)
            )
            preparedSnippets.append((snippet, encrypted))
        }

        try Task.checkCancellation()
        let connection = try preparedConnection()
        try connection.transaction {
            let deletion = try connection.statement(
                "DELETE FROM clipboard_collections WHERE id = ?",
                operation: "delete clipboard collection"
            )
            try deletion.bind(id, at: 1)
            _ = try deletion.step()
            try recordSyncChange(id: id, kind: .collection, operation: "delete", connection: connection)

            for prepared in preparedSnippets {
                let update = try connection.statement(
                    "UPDATE clipboard_snippets SET encrypted_payload = ?, updated_at = ? WHERE id = ?",
                    operation: "remove deleted collection from snippet"
                )
                try update.bind(prepared.encryptedPayload, at: 1)
                try update.bind(prepared.snippet.updatedAt.timeIntervalSince1970, at: 2)
                try update.bind(prepared.snippet.id, at: 3)
                _ = try update.step()
                try recordSyncChange(
                    id: prepared.snippet.id,
                    kind: .snippet,
                    operation: "upsert",
                    connection: connection
                )
            }
        }
    }

    func smartCollections() async throws -> [SmartCollectionRule] {
        try await libraryEntities(.smartCollection, as: SmartCollectionRule.self)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func saveSmartCollectionSerialized(_ collection: SmartCollectionRule) async throws {
        let existing = try await smartCollections()
        var normalized = collection
        normalized.name = try validatedName(collection.name)
        normalized.sourceBundleIdentifiers = normalizedIdentifiers(collection.sourceBundleIdentifiers)
        normalized.deviceIdentifiers = normalizedIdentifiers(collection.deviceIdentifiers)
        normalized.workspaceIdentifiers = normalizedIdentifiers(collection.workspaceIdentifiers)
        try rejectDuplicateName(normalized.name, id: normalized.id, values: existing.map { ($0.id, $0.name) })
        try await saveLibraryEntity(normalized, kind: .smartCollection, updatedAt: Date())
    }

    func deleteSmartCollectionSerialized(id: String) async throws {
        try deleteLibraryEntity(id: id, kind: .smartCollection)
    }

    func snippets() async throws -> [ClipboardSnippet] {
        try await libraryEntities(.snippet, as: ClipboardSnippet.self)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func saveSnippetSerialized(_ snippet: ClipboardSnippet) async throws {
        try Task.checkCancellation()
        let existing = try await snippets()
        var normalized = snippet
        normalized.name = try validatedName(snippet.name)
        normalized.keyword = normalizedKeyword(snippet.keyword)
        try ClipboardSnippetValidator.validate(normalized, existing: existing)
        if let previous = existing.first(where: { $0.id == normalized.id }) {
            normalized.createdAt = previous.createdAt
        }
        normalized.updatedAt = Date()
        let validCollections = Set(try await collections().map(\.id))
        try Task.checkCancellation()
        normalized.collectionIDs.formIntersection(validCollections)
        try rejectDuplicateName(normalized.name, id: normalized.id, values: existing.map { ($0.id, $0.name) })
        try await saveLibraryEntity(normalized, kind: .snippet, updatedAt: normalized.updatedAt)
    }

    func deleteSnippetSerialized(id: String) async throws {
        try Task.checkCancellation()
        try deleteLibraryEntity(id: id, kind: .snippet)
    }

    private func validatedName(_ value: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ClipboardLibraryError.emptyName }
        return String(trimmed.prefix(80))
    }

    private func rejectDuplicateName(_ name: String, id: String, values: [(String, String)]) throws {
        let normalized = normalizedComparisonValue(name)
        guard !values.contains(where: { $0.0 != id && normalizedComparisonValue($0.1) == normalized }) else {
            throw ClipboardLibraryError.duplicateName
        }
    }

    private func normalizedComparisonValue(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    private func normalizedColor(_ value: String) -> String {
        let candidate = value.uppercased()
        let hex = candidate.hasPrefix("#") ? String(candidate.dropFirst()) : candidate
        let isValid = hex.count == 6 && hex.allSatisfy { $0.isHexDigit }
        return isValid ? "#\(hex)" : "#2F7D68"
    }

    private func normalizeCollectionIcon(_ collection: inout ClipboardCollection) {
        let value = collection.iconValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch collection.iconKind {
        case .sfSymbol:
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
            collection.iconValue = !value.isEmpty && value.unicodeScalars.allSatisfy(allowed.contains)
                ? String(value.prefix(80))
                : "folder.fill"
        case .emoji:
            collection.iconValue = value.count == 1 && value.unicodeScalars.contains { $0.properties.isEmoji }
                ? value
                : "📁"
        }
    }

    private static func collectionOrdering(_ lhs: ClipboardCollection, _ rhs: ClipboardCollection) -> Bool {
        if lhs.sortRank != rhs.sortRank { return lhs.sortRank < rhs.sortRank }
        let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
    }

    private func normalizedKeyword(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(80))
    }

    private func normalizedIdentifiers(_ values: Set<String>) -> Set<String> {
        Set(values.compactMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : String(trimmed.prefix(255))
        })
    }
}
