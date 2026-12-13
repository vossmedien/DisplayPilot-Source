import Foundation

struct StoredClipboardItem: Codable, Sendable {
    var id: String
    var kind: ClipboardItemKind
    var representations: [StoredClipboardRepresentation]
    var source: ClipboardSource
    var occurredAt: Date
    var observedAt: Date
    var firstCopiedAt: Date
    var lastCopiedAt: Date
    var sequence: Int64
    var copyCount: Int
    var title: String?
    var customName: ClipboardItemName? = nil
    var ocrText: String?
    var classifications: Set<ClipboardClassification>
    var collectionIDs: Set<String>
    var isPinned: Bool
}

struct StoredClipboardRepresentation: Codable, Sendable {
    var id: String
    var pasteboardItemIndex: Int
    var representationIndex: Int
    var typeIdentifier: String
    var kind: ClipboardRepresentationKind
    var storage: ClipboardRepresentationStorage

    init(
        id: String,
        pasteboardItemIndex: Int,
        representationIndex: Int,
        typeIdentifier: String,
        kind: ClipboardRepresentationKind,
        storage: ClipboardRepresentationStorage
    ) {
        self.id = id
        self.pasteboardItemIndex = pasteboardItemIndex
        self.representationIndex = representationIndex
        self.typeIdentifier = typeIdentifier
        self.kind = kind
        self.storage = storage
    }

    private enum CodingKeys: String, CodingKey {
        case id, pasteboardItemIndex, representationIndex, typeIdentifier, kind, storage
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        pasteboardItemIndex = max(try container.decodeIfPresent(Int.self, forKey: .pasteboardItemIndex) ?? 0, 0)
        representationIndex = max(try container.decodeIfPresent(Int.self, forKey: .representationIndex) ?? 0, 0)
        typeIdentifier = try container.decode(String.self, forKey: .typeIdentifier)
        kind = try container.decode(ClipboardRepresentationKind.self, forKey: .kind)
        storage = try container.decode(ClipboardRepresentationStorage.self, forKey: .storage)
    }
}

enum ClipboardRepresentationStorage: Codable, Sendable {
    case inline(Data)
    case blob(ClipboardBlobReference)
}

struct StoredClipboardRow: Sendable {
    var id: String
    var sequence: Int64
    var occurredAt: Date
    var observedAt: Date
    var firstCopiedAt: Date
    var lastCopiedAt: Date
    var kind: ClipboardItemKind
    var isPinned: Bool
    var copyCount: Int
    var fingerprint: Data
    var encryptedPayload: Data
    var storageBytes: Int64
}

extension StoredClipboardRow {
    init(statement: ClipboardSQLiteStatement) throws {
        guard let id = statement.text(at: 0),
              let rawKind = statement.text(at: 6),
              let kind = ClipboardItemKind(rawValue: rawKind)
        else { throw ClipboardDatabaseError.corrupt }
        self.init(
            id: id,
            sequence: statement.int64(at: 1),
            occurredAt: Date(timeIntervalSince1970: statement.double(at: 2)),
            observedAt: Date(timeIntervalSince1970: statement.double(at: 3)),
            firstCopiedAt: Date(timeIntervalSince1970: statement.double(at: 4)),
            lastCopiedAt: Date(timeIntervalSince1970: statement.double(at: 5)),
            kind: kind,
            isPinned: statement.int64(at: 7) != 0,
            copyCount: Int(statement.int64(at: 8)),
            fingerprint: statement.data(at: 9),
            encryptedPayload: statement.data(at: 10),
            storageBytes: statement.int64(at: 11)
        )
    }
}
