import Foundation

extension SQLiteClipboardRepository {
    func updateCollectionMemberships(
        itemIDs: [String],
        snippetIDs: [String],
        from sourceCollectionID: String?,
        to destinationCollectionID: String
    ) async throws -> ClipboardCollectionMembershipUpdate {
        try await withSerializedMutation {
            try await updateCollectionMembershipsSerialized(
                itemIDs: itemIDs,
                snippetIDs: snippetIDs,
                from: sourceCollectionID,
                to: destinationCollectionID
            )
        }
    }
}
