import Foundation

extension SQLiteClipboardRepository {
    func updateOrganization(
        itemID: String,
        isPinned: Bool,
        collectionIDs: Set<String>
    ) async throws -> ClipboardItem {
        try await withSerializedMutation {
            try await updateOrganizationSerialized(
                itemID: itemID,
                isPinned: isPinned,
                collectionIDs: collectionIDs
            )
        }
    }
}
