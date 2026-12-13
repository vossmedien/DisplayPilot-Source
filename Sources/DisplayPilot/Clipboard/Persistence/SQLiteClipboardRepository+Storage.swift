import CryptoKit
import Foundation

extension SQLiteClipboardRepository {
    func persist(
        _ item: ClipboardItem,
        fingerprint: Data,
        removingDuplicateIDs: Set<String> = [],
        connection: ClipboardSQLiteConnection
    ) async throws {
        try Task.checkCancellation()
        let duplicateIDs = removingDuplicateIDs.subtracting([item.id])
        var oldReferences = try blobReferences(itemID: item.id, connection: connection)
        for identifier in duplicateIDs {
            oldReferences += try blobReferences(itemID: identifier, connection: connection)
        }
        let membershipTimestamps = try collectionMembershipTimestamps(
            itemIDs: duplicateIDs.union([item.id]),
            connection: connection
        )
        var createdReferences: [ClipboardBlobReference] = []
        do {
            let stored = try await storedItem(from: item, createdReferences: &createdReferences)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let encoded = try encoder.encode(stored)
            let encrypted = try await crypto.seal(
                encoded,
                purpose: .itemPayload,
                authenticatedContext: itemContext(id: item.id)
            )
            let tokens = try await blindIndex.itemTokens(for: searchableText(for: item))
            let stackRewrites = try await stackRewrites(
                replacing: duplicateIDs,
                with: item.id,
                connection: connection
            )
            let storageBytes = Int64(encrypted.count) + createdReferences.reduce(0) { $0 + $1.encryptedByteCount }
            try Task.checkCancellation()
            try write(
                item: item,
                fingerprint: fingerprint,
                encryptedPayload: encrypted,
                storageBytes: storageBytes,
                tokens: tokens,
                storedItem: stored,
                removingDuplicateIDs: duplicateIDs,
                stackRewrites: stackRewrites,
                membershipTimestamps: membershipTimestamps,
                connection: connection
            )
        } catch {
            for reference in createdReferences { try? await blobStore.delete(reference) }
            throw error
        }

        let retained = Set(createdReferences.map(\.identifier))
        for reference in oldReferences where !retained.contains(reference.identifier) {
            try? await blobStore.delete(reference)
        }
    }

    func decode(row: StoredClipboardRow) async throws -> ClipboardItem {
        let decrypted = try await crypto.open(
            row.encryptedPayload,
            purpose: .itemPayload,
            authenticatedContext: itemContext(id: row.id)
        )
        let stored = try PropertyListDecoder().decode(StoredClipboardItem.self, from: decrypted)
        guard stored.id == row.id, stored.sequence == row.sequence, stored.kind == row.kind else {
            throw ClipboardDatabaseError.corrupt
        }
        var representations: [ClipboardRepresentation] = []
        representations.reserveCapacity(stored.representations.count)
        for representation in stored.representations {
            let data: Data
            switch representation.storage {
            case .inline(let inline): data = inline
            case .blob(let reference):
                data = try await blobStore.read(
                    reference,
                    authenticatedContext: blobContext(itemID: row.id, representationID: representation.id)
                )
            }
            representations.append(ClipboardRepresentation(
                id: representation.id,
                pasteboardItemIndex: representation.pasteboardItemIndex,
                representationIndex: representation.representationIndex,
                typeIdentifier: representation.typeIdentifier,
                kind: representation.kind,
                data: data
            ))
        }
        var item = ClipboardItem(stored: stored, representations: representations)
        item.collectionIDs = try collectionIDs(itemID: row.id, connection: preparedConnection())
        return item
    }

    func fingerprint(for item: ClipboardItem) async throws -> Data {
        let digest = ClipboardContentIdentity().digest(for: item)
        return try await crypto.blindToken(for: digest, namespace: "fingerprint")
    }

    func legacyFingerprint(for item: ClipboardItem) async throws -> Data {
        var hasher = SHA256()
        for representation in item.representations {
            hasher.update(data: Data(representation.typeIdentifier.utf8))
            hasher.update(data: Data([0]))
            hasher.update(data: representation.data)
            hasher.update(data: Data([255]))
        }
        return try await crypto.blindToken(for: Data(hasher.finalize()), namespace: "fingerprint")
    }

    func storedItem(
        from item: ClipboardItem,
        createdReferences: inout [ClipboardBlobReference]
    ) async throws -> StoredClipboardItem {
        var storedRepresentations: [StoredClipboardRepresentation] = []
        for representation in item.representations {
            try Task.checkCancellation()
            let storage: ClipboardRepresentationStorage
            if representation.data.count <= inlineRepresentationLimit {
                storage = .inline(representation.data)
            } else {
                let identifier = "\(item.id).\(representation.id).\(UUID().uuidString)"
                let reference = try await blobStore.write(
                    representation.data,
                    identifier: identifier,
                    authenticatedContext: blobContext(itemID: item.id, representationID: representation.id)
                )
                createdReferences.append(reference)
                storage = .blob(reference)
            }
            storedRepresentations.append(StoredClipboardRepresentation(
                id: representation.id,
                pasteboardItemIndex: representation.pasteboardItemIndex,
                representationIndex: representation.representationIndex,
                typeIdentifier: representation.typeIdentifier,
                kind: representation.kind,
                storage: storage
            ))
        }
        return StoredClipboardItem(item: item, representations: storedRepresentations)
    }

    func searchableText(for item: ClipboardItem) -> String {
        let parts = [
            item.customName?.value,
            item.title,
            item.source.applicationName,
            item.source.bundleIdentifier,
            item.source.webURL,
            item.searchableText
        ]
        return parts.compactMap { $0 }.joined(separator: "\n")
    }

    func itemContext(id: String) -> Data { Data("item|\(id)|schema:1".utf8) }
    func blobContext(itemID: String, representationID: String) -> Data {
        Data("blob|\(itemID)|\(representationID)|schema:1".utf8)
    }
}

private extension StoredClipboardItem {
    init(item: ClipboardItem, representations: [StoredClipboardRepresentation]) {
        self.init(
            id: item.id, kind: item.kind, representations: representations, source: item.source,
            occurredAt: item.occurredAt, observedAt: item.observedAt,
            firstCopiedAt: item.firstCopiedAt, lastCopiedAt: item.lastCopiedAt,
            sequence: item.sequence, copyCount: item.copyCount, title: item.title,
            customName: item.customName, ocrText: item.ocrText,
            classifications: item.classifications, collectionIDs: item.collectionIDs, isPinned: item.isPinned
        )
    }
}

private extension ClipboardItem {
    init(stored: StoredClipboardItem, representations: [ClipboardRepresentation]) {
        self.init(
            id: stored.id, kind: stored.kind, representations: representations, source: stored.source,
            occurredAt: stored.occurredAt, observedAt: stored.observedAt, sequence: stored.sequence,
            copyCount: stored.copyCount, title: stored.title, customName: stored.customName, ocrText: stored.ocrText,
            classifications: stored.classifications,
            collectionIDs: stored.collectionIDs, isPinned: stored.isPinned
        )
        firstCopiedAt = stored.firstCopiedAt
        lastCopiedAt = stored.lastCopiedAt
    }
}
