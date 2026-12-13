enum ClipboardLibraryEntityKind {
    case collection
    case smartCollection
    case snippet

    var tableName: String {
        switch self {
        case .collection: "clipboard_collections"
        case .smartCollection: "clipboard_smart_collections"
        case .snippet: "clipboard_snippets"
        }
    }

    var syncType: String {
        switch self {
        case .collection: "collection"
        case .smartCollection: "smartCollection"
        case .snippet: "snippet"
        }
    }

    var logName: String { syncType }

    var syncKind: ClipboardSyncEntityKind {
        switch self {
        case .collection: .collection
        case .smartCollection: .smartCollection
        case .snippet: .snippet
        }
    }

    init?(syncType: String) {
        switch syncType {
        case "collection": self = .collection
        case "smartCollection": self = .smartCollection
        case "snippet": self = .snippet
        default: return nil
        }
    }
}
