import Foundation

extension SQLiteClipboardRepository {
    /// Reusing a saved item is a new copy, but must never recreate an item deleted
    /// while the caller still held an older presentation snapshot.
    func recordCopy(itemID: String, at date: Date) async throws -> ClipboardUpsertResult? {
        try await withSerializedMutation {
            try Task.checkCancellation()
            guard var current = try await self.item(id: itemID) else { return nil }
            current.lastCopiedAt = max(current.lastCopiedAt, date)
            current.occurredAt = max(current.occurredAt, date)
            current.observedAt = max(current.observedAt, date)
            return try await upsertSerialized(current, placement: .mostRecent)
        }
    }

    func upsert(_ item: ClipboardItem) async throws -> ClipboardUpsertResult {
        try await withSerializedMutation {
            try await upsertSerialized(item, placement: .mostRecent)
        }
    }

    func importHistorical(_ item: ClipboardItem) async throws -> ClipboardUpsertResult {
        try await withSerializedMutation {
            try await upsertSerialized(item, placement: .historical)
        }
    }

    private func upsertSerialized(
        _ item: ClipboardItem,
        placement: ClipboardUpsertPlacement
    ) async throws -> ClipboardUpsertResult {
        try Task.checkCancellation()
        let connection = try preparedConnection()
        let fingerprint = try await fingerprint(for: item)
        try Task.checkCancellation()

        let semanticID = try itemID(forFingerprint: fingerprint, connection: connection)
        let legacyID: String?
        if semanticID == nil {
            let legacyToken = try await legacyFingerprint(for: item)
            legacyID = try itemID(forFingerprint: legacyToken, connection: connection)
        } else {
            legacyID = nil
        }
        let directIDs = Set([semanticID, legacyID].compactMap { $0 })
        var matches = try await items(withIDs: directIDs)
        if legacyID != nil, legacyID != semanticID {
            let recovered = try await legacySemanticMatches(for: item, connection: connection)
            for candidate in recovered where !matches.contains(where: { $0.id == candidate.id }) {
                matches.append(candidate)
            }
        }
        if let sameID = try await self.item(id: item.id),
           ClipboardContentIdentity().digest(for: sameID) == ClipboardContentIdentity().digest(for: item),
           !matches.contains(where: { $0.id == sameID.id }) {
            matches.append(sameID)
        }

        guard !matches.isEmpty else {
            var inserted = item
            inserted.sequence = try sequenceForNewItem(placement, connection: connection)
            inserted.firstCopiedAt = item.occurredAt
            inserted.lastCopiedAt = item.occurredAt
            try await persist(inserted, fingerprint: fingerprint, connection: connection)
            return ClipboardUpsertResult(itemID: inserted.id, wasInserted: true, copyCount: inserted.copyCount)
        }

        let survivorID = semanticID ?? legacyID ?? stableSurvivor(in: matches).id
        var merged = mergeExisting(matches, survivorID: survivorID)
        let candidates = matches + [item]
        merged.firstCopiedAt = min(merged.firstCopiedAt, item.firstCopiedAt)
        merged.lastCopiedAt = max(merged.lastCopiedAt, item.lastCopiedAt)
        if placement == .mostRecent {
            merged.copyCount += 1
        } else {
            merged.copyCount = max(merged.copyCount, max(item.copyCount, 1))
        }
        merged.classifications.formUnion(item.classifications)
        merged.collectionIDs.formUnion(item.collectionIDs)
        merged.isPinned = merged.isPinned || item.isPinned
        applyPayload(from: newest(candidates), to: &merged, candidates: candidates)
        if placement == .mostRecent {
            merged.sequence = try maximumSequence(connection: connection) + 1
        }
        let duplicateIDs = Set(matches.map(\.id)).subtracting([merged.id])
        let existingSurvivorIsUnchanged = matches.first(where: { $0.id == merged.id })
            .map { $0 == merged } ?? false
        if placement == .historical,
           duplicateIDs.isEmpty,
           semanticID == merged.id,
           existingSurvivorIsUnchanged {
            return ClipboardUpsertResult(itemID: merged.id, wasInserted: false, copyCount: merged.copyCount)
        }
        try Task.checkCancellation()
        try await persist(
            merged,
            fingerprint: fingerprint,
            removingDuplicateIDs: duplicateIDs,
            connection: connection
        )
        return ClipboardUpsertResult(itemID: merged.id, wasInserted: false, copyCount: merged.copyCount)
    }

    func mergeExisting(_ items: [ClipboardItem], survivorID: String) -> ClipboardItem {
        let survivor = items.first(where: { $0.id == survivorID }) ?? stableSurvivor(in: items)
        var merged = survivor
        for item in items where item.id != survivor.id {
            merged.firstCopiedAt = min(merged.firstCopiedAt, item.firstCopiedAt)
            merged.lastCopiedAt = max(merged.lastCopiedAt, item.lastCopiedAt)
            merged.copyCount += item.copyCount
            merged.classifications.formUnion(item.classifications)
            merged.collectionIDs.formUnion(item.collectionIDs)
            merged.isPinned = merged.isPinned || item.isPinned
            merged.sequence = max(merged.sequence, item.sequence)
        }
        applyPayload(from: newest(items), to: &merged, candidates: items)
        return merged
    }

    func newest(_ items: [ClipboardItem]) -> ClipboardItem {
        items.dropFirst().reduce(items[0]) { current, candidate in
            isNewer(candidate, than: current) ? candidate : current
        }
    }

    func stableSurvivor(in items: [ClipboardItem]) -> ClipboardItem {
        items.min {
            $0.sequence == $1.sequence ? $0.id < $1.id : $0.sequence < $1.sequence
        } ?? items[0]
    }

    private func items(withIDs identifiers: Set<String>) async throws -> [ClipboardItem] {
        var result: [ClipboardItem] = []
        for identifier in identifiers.sorted() {
            if let item = try await self.item(id: identifier) { result.append(item) }
        }
        return result
    }

    private func legacySemanticMatches(
        for expected: ClipboardItem,
        connection: ClipboardSQLiteConnection
    ) async throws -> [ClipboardItem] {
        let expectedDigest = ClipboardContentIdentity().digest(for: expected)
        var sequenceCursor: Int64?
        var matches: [ClipboardItem] = []
        while true {
            let sql: String
            if sequenceCursor == nil {
                sql = "SELECT id, sequence FROM clipboard_items ORDER BY sequence ASC, id ASC LIMIT 128"
            } else {
                sql = "SELECT id, sequence FROM clipboard_items WHERE sequence > ? ORDER BY sequence ASC, id ASC LIMIT 128"
            }
            let statement = try connection.statement(sql, operation: "recover pre-semantic clipboard duplicates")
            if let sequenceCursor { try statement.bind(sequenceCursor, at: 1) }
            var page: [(String, Int64)] = []
            while try statement.step() {
                guard let identifier = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
                page.append((identifier, statement.int64(at: 1)))
            }
            guard !page.isEmpty else { break }
            for (identifier, sequence) in page {
                try Task.checkCancellation()
                sequenceCursor = sequence
                guard let candidate = try await self.item(id: identifier) else { continue }
                if ClipboardContentIdentity().digest(for: candidate) == expectedDigest {
                    matches.append(candidate)
                }
            }
        }
        return matches
    }

    private func sequenceForNewItem(
        _ placement: ClipboardUpsertPlacement,
        connection: ClipboardSQLiteConnection
    ) throws -> Int64 {
        if placement == .mostRecent { return try maximumSequence(connection: connection) + 1 }
        let minimum = try minimumSequence(connection: connection)
        guard minimum > Int64.min else { throw ClipboardDatabaseError.corrupt }
        return minimum - 1
    }

    private func applyPayload(
        from winner: ClipboardItem,
        to merged: inout ClipboardItem,
        candidates: [ClipboardItem]
    ) {
        merged.kind = winner.kind
        merged.representations = winner.representations
        merged.source = winner.source
        merged.occurredAt = winner.occurredAt
        merged.observedAt = winner.observedAt
        let ordered = candidates.sorted { isNewer($0, than: $1) }
        merged.title = winner.title ?? ordered.compactMap(\.title).first ?? merged.title
        merged.customName = ClipboardItemName.newest(candidates.map(\.customName) + [merged.customName])
        merged.ocrText = winner.ocrText ?? ordered.compactMap(\.ocrText).first ?? merged.ocrText
    }

    private func isNewer(_ candidate: ClipboardItem, than reference: ClipboardItem) -> Bool {
        if candidate.lastCopiedAt != reference.lastCopiedAt {
            return candidate.lastCopiedAt > reference.lastCopiedAt
        }
        if candidate.observedAt != reference.observedAt {
            return candidate.observedAt > reference.observedAt
        }
        if candidate.sequence != reference.sequence { return candidate.sequence > reference.sequence }
        return candidate.id > reference.id
    }
}

private enum ClipboardUpsertPlacement {
    case mostRecent
    case historical
}
