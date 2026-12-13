import Foundation

extension SQLiteClipboardRepository {
    func saveCollection(_ collection: ClipboardCollection) async throws {
        try await withSerializedMutation {
            try await saveCollectionSerialized(collection)
        }
    }

    func reorderCollections(orderedIDs: [String]) async throws -> [ClipboardCollection] {
        try await withSerializedMutation {
            try await reorderCollectionsSerialized(orderedIDs: orderedIDs)
        }
    }

    func deleteCollection(id: String) async throws {
        try await withSerializedMutation {
            try await deleteCollectionSerialized(id: id)
        }
    }

    func saveSmartCollection(_ collection: SmartCollectionRule) async throws {
        try await withSerializedMutation {
            try await saveSmartCollectionSerialized(collection)
        }
    }

    func deleteSmartCollection(id: String) async throws {
        try await withSerializedMutation {
            try await deleteSmartCollectionSerialized(id: id)
        }
    }

    func saveSnippet(_ snippet: ClipboardSnippet) async throws {
        try await withSerializedMutation {
            try await saveSnippetSerialized(snippet)
        }
    }

    func deleteSnippet(id: String) async throws {
        try await withSerializedMutation {
            try await deleteSnippetSerialized(id: id)
        }
    }
}
