import Foundation

extension SQLiteClipboardRepository {
    func updateClassifications(
        itemID: String,
        classifications: Set<ClipboardClassification>
    ) async throws {
        try await withSerializedMutation {
            try await updateClassificationsSerialized(
                itemID: itemID,
                classifications: classifications
            )
        }
    }

    func updateOCRText(itemID: String, text: String) async throws {
        try await withSerializedMutation {
            try await updateOCRTextSerialized(itemID: itemID, text: text)
        }
    }
}
