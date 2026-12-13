import Foundation

struct ProtectedVaultSyncRecord: Codable, Equatable, Sendable {
    let id: String
    let text: String
    let title: String
    let customName: ClipboardItemName?
    let sourceWebURL: String?
    let createdAt: Date
    /// Absent in records written by older devices. Then the local record decides
    /// and an existing user-saved entry stays user-saved.
    var origin: SensitiveClipboardVaultRecord.Origin?

    init(_ record: SensitiveClipboardVaultRecord) {
        id = record.id
        text = record.text
        title = record.title
        customName = record.customName
        sourceWebURL = record.sourceWebURL
        createdAt = record.createdAt
        origin = record.origin
    }

    func localRecord(expectedID: String) throws -> SensitiveClipboardVaultRecord {
        if let customName,
           (try? ClipboardItemName.normalized(customName.value)) != customName.value {
            throw ClipboardSyncError.invalidPayload
        }
        guard id == expectedID,
              !id.isEmpty, id.utf8.count <= 128,
              text.utf8.count <= 800_000,
              text.count <= 200_000,
              title.count <= 160,
              (sourceWebURL?.utf8.count ?? 0) <= 8_192
        else { throw ClipboardSyncError.invalidPayload }
        return SensitiveClipboardVaultRecord(
            id: id,
            text: text,
            title: title,
            customName: customName,
            sourceExtensionID: "protected-sync",
            sourceWebURL: sourceWebURL,
            createdAt: createdAt,
            origin: origin ?? .automatic
        )
    }
}

struct ProtectedVaultSyncLocalRecord: Sendable {
    let record: SensitiveClipboardVaultRecord
    let sealedDigest: Data
}
