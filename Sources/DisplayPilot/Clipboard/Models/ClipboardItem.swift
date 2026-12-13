import Foundation

enum ClipboardItemKind: String, CaseIterable, Codable, Sendable {
    case text
    case richText
    case link
    case image
    case color
    case files
    case pdf
    case mixed
    case unknown
}

enum ClipboardRepresentationKind: String, Codable, Sendable {
    case plainText
    case richText
    case html
    case url
    case image
    case color
    case fileURLs
    case pdf
    case custom
}

enum ClipboardSourceConfidence: String, Codable, Sendable {
    case exact
    case declared
    case inferred
    case observed
    case unknown
}

enum ClipboardClassification: String, CaseIterable, Codable, Sendable {
    case text
    case link
    case image
    case file
    case color
    case code
    case json
    case email
    case phoneNumber
    case task
    case finance
    case shopping
    case travel
    case event
    case address
    case reference
}

struct ClipboardSource: Codable, Equatable, Sendable {
    var bundleIdentifier: String?
    var applicationName: String?
    var deviceIdentifier: String
    var deviceName: String? = nil
    var displayIdentifier: String? = nil
    var displayName: String? = nil
    var workspaceIdentifier: String?
    var workspaceName: String? = nil
    var projectIdentifier: String?
    var projectName: String? = nil
    var confidence: ClipboardSourceConfidence
    var webURL: String? = nil
}

struct ClipboardRepresentation: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var pasteboardItemIndex: Int
    var representationIndex: Int
    var typeIdentifier: String
    var kind: ClipboardRepresentationKind
    var data: Data

    init(
        id: String = UUID().uuidString,
        pasteboardItemIndex: Int = 0,
        representationIndex: Int = 0,
        typeIdentifier: String,
        kind: ClipboardRepresentationKind,
        data: Data
    ) {
        self.id = id
        self.pasteboardItemIndex = max(pasteboardItemIndex, 0)
        self.representationIndex = max(representationIndex, 0)
        self.typeIdentifier = typeIdentifier
        self.kind = kind
        self.data = data
    }

    var byteCount: Int { data.count }
    var stringValue: String? { String(data: data, encoding: .utf8) }

    private enum CodingKeys: String, CodingKey {
        case id, pasteboardItemIndex, representationIndex, typeIdentifier, kind, data
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        pasteboardItemIndex = max(try container.decodeIfPresent(Int.self, forKey: .pasteboardItemIndex) ?? 0, 0)
        representationIndex = max(try container.decodeIfPresent(Int.self, forKey: .representationIndex) ?? 0, 0)
        typeIdentifier = try container.decode(String.self, forKey: .typeIdentifier)
        kind = try container.decode(ClipboardRepresentationKind.self, forKey: .kind)
        data = try container.decode(Data.self, forKey: .data)
    }
}

struct ClipboardItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var kind: ClipboardItemKind
    var representations: [ClipboardRepresentation]
    var source: ClipboardSource
    var occurredAt: Date
    var observedAt: Date
    var firstCopiedAt: Date
    var lastCopiedAt: Date
    var sequence: Int64
    var copyCount: Int
    var title: String?
    var customName: ClipboardItemName?
    var ocrText: String?
    var classifications: Set<ClipboardClassification>
    var collectionIDs: Set<String>
    var isPinned: Bool

    init(
        id: String = UUID().uuidString,
        kind: ClipboardItemKind,
        representations: [ClipboardRepresentation],
        source: ClipboardSource,
        occurredAt: Date,
        observedAt: Date,
        sequence: Int64,
        copyCount: Int = 1,
        title: String? = nil,
        customName: ClipboardItemName? = nil,
        ocrText: String? = nil,
        classifications: Set<ClipboardClassification> = [],
        collectionIDs: Set<String> = [],
        isPinned: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.representations = representations
        self.source = source
        self.occurredAt = occurredAt
        self.observedAt = observedAt
        self.firstCopiedAt = occurredAt
        self.lastCopiedAt = occurredAt
        self.sequence = sequence
        self.copyCount = max(copyCount, 1)
        self.title = title
        self.customName = customName
        self.ocrText = ocrText
        self.classifications = classifications
        self.collectionIDs = collectionIDs
        self.isPinned = isPinned
    }

    var totalByteCount: Int { representations.reduce(0) { $0 + $1.byteCount } }
    var displayName: String? { customName?.value ?? title }
    var searchableText: String {
        var values: [String] = []
        for representation in representations {
            if let color = ClipboardColorPayload.decode(from: representation) {
                if !color.originalFormattedValue.isEmpty { values.append(color.originalFormattedValue) }
                values.append(color.canonicalHex)
            } else if let value = representation.stringValue {
                values.append(value)
            }
        }
        if let ocrText { values.append(ocrText) }
        return values.joined(separator: "\n")
    }
}
