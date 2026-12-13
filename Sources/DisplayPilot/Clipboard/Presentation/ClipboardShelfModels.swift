import CoreGraphics
import Foundation

enum ClipboardShelfLoadState: Equatable, Sendable {
    case disabled
    case protectedLocked
    case loading
    case ready
    case empty
    case failed
}

enum ClipboardShelfNotice: Equatable, Sendable {
    case copied
    case copiedBecausePastePermissionIsMissing
    case copiedBecauseDestinationFocusFailed
    case pasteFailed
    case savedSnippet
    case deleted
    case organizationUpdated
    case snippetUnavailable
    case movedToProtectedArea
    case movedToProtectedAreaAsPlainText
    case movedToHistory
    case actionFailed
    case actionFailedWithReason(String)
}

enum ClipboardShelfScope: Hashable, Sendable {
    case history
    case pinned
    case protected
    case snippets
    case collection(String)
    case smartCollection(String)
    case stack
}

enum ClipboardShelfEntryIdentifier {
    private static let snippetPrefix = "clipboard-snippet:"
    private static let protectedPrefix = "clipboard-protected:"

    static func snippet(_ id: String) -> String {
        snippetPrefix + id
    }

    static func protected(_ id: String) -> String {
        protectedPrefix + id
    }

    static func isProtected(_ id: String) -> Bool {
        id.hasPrefix(protectedPrefix)
    }

    static func protectedRecordID(_ id: String) -> String? {
        guard isProtected(id) else { return nil }
        let recordID = String(id.dropFirst(protectedPrefix.count))
        return recordID.isEmpty ? nil : recordID
    }
}

struct ClipboardShelfScopeOption: Identifiable, Equatable, Sendable {
    var scope: ClipboardShelfScope
    var title: String
    var systemImage: String
    var collection: ClipboardCollection? = nil

    var id: ClipboardShelfScope { scope }
}

enum ClipboardShelfPreviewStyle: Equatable, Sendable {
    case plain
    case code(language: String?)
    case json
    case color(hex: String)
    case link(host: String?)
    case file(name: String)
    case video(name: String)
}

struct ClipboardShelfPresentationItem: Equatable, Identifiable, Sendable {
    var id: String
    var kind: ClipboardItemKind
    var title: String
    var hasCustomName: Bool = false
    var previewText: String
    var previewStyle: ClipboardShelfPreviewStyle = .plain
    var colorPayload: ClipboardColorPayload? = nil
    var visualPreviewKind: ClipboardShelfVisualPreviewKind? = nil
    var contentMetrics: ClipboardContentMetrics = .empty
    var sourceBundleIdentifier: String?
    var sourceApplicationName: String?
    var sourceWebURL: String? = nil
    var sourceConfidence: ClipboardSourceConfidence
    var sourceDisplayName: String? = nil
    var sourceWorkspaceName: String? = nil
    var sourceProjectName: String? = nil
    var sourceDeviceName: String? = nil
    var isFromCurrentDevice: Bool = true
    var collectionNames: [String] = []
    var copiedAt: Date
    var copyCount: Int
    var isPinned: Bool
    var isSnippet: Bool = false
    var isProtected: Bool = false
}

struct ClipboardShelfSnippetCommitContext: Sendable {
    var renderContext: ClipboardSnippetRenderContext
    var asPlainText: Bool
    var copyOnly: Bool
}

@MainActor
final class ClipboardShelfCellModel: ObservableObject, Identifiable {
    nonisolated let id: String
    @Published private(set) var item: ClipboardShelfPresentationItem
    @Published private(set) var previewImage: CGImage?

    init(item: ClipboardShelfPresentationItem, previewImage: CGImage? = nil) {
        id = item.id
        self.item = item
        self.previewImage = previewImage
    }

    func setPreviewImage(_ image: CGImage?) {
        previewImage = image
    }

    func update(item: ClipboardShelfPresentationItem) {
        guard item.id == id else { return }
        self.item = item
    }
}

enum ClipboardShelfNavigationDirection: Sendable {
    case previous
    case next
}

struct ClipboardShelfSelectionRevealRequest: Equatable, Sendable {
    var itemID: String
    var sequence: Int
}
