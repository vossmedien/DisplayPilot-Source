import AppKit
import CoreTransferable
import UniformTypeIdentifiers

struct ClipboardLibraryDragPayload: Codable, Equatable, Sendable, Transferable {
    var itemIDs: [String] = []
    var snippetIDs: [String] = []
    var protectedRecordIDs: [String] = []
    var sourceCollectionID: String? = nil

    var isEmpty: Bool {
        itemIDs.isEmpty && snippetIDs.isEmpty && protectedRecordIDs.isEmpty
    }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .displayPilotClipboardLibraryEntries)
    }
}

struct ClipboardCollectionDragPayload: Codable, Equatable, Sendable, Transferable {
    var collectionID: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .displayPilotClipboardCollection)
    }
}

/// A single, flat AppKit drag envelope is used for all clipboard organization
/// drags. SwiftUI's Transferable-backed drag session proved unreliable inside
/// the nonactivating shelf panel: the drag started but the matching destination
/// was never offered and macOS animated the card back to its source. Publishing
/// one explicit NSItemProvider representation keeps entry moves and collection
/// reordering on the same native pasteboard contract.
struct ClipboardDragPayload: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case entries
        case collection
    }

    let kind: Kind
    var itemIDs: [String] = []
    var snippetIDs: [String] = []
    var protectedRecordIDs: [String] = []
    var sourceCollectionID: String?
    var collectionID: String?

    static func entries(_ payload: ClipboardLibraryDragPayload) -> Self {
        Self(
            kind: .entries,
            itemIDs: payload.itemIDs,
            snippetIDs: payload.snippetIDs,
            protectedRecordIDs: payload.protectedRecordIDs,
            sourceCollectionID: payload.sourceCollectionID
        )
    }

    static func collection(_ payload: ClipboardCollectionDragPayload) -> Self {
        Self(kind: .collection, collectionID: payload.collectionID)
    }

    var entryPayload: ClipboardLibraryDragPayload? {
        guard kind == .entries else { return nil }
        return ClipboardLibraryDragPayload(
            itemIDs: itemIDs,
            snippetIDs: snippetIDs,
            protectedRecordIDs: protectedRecordIDs,
            sourceCollectionID: sourceCollectionID
        )
    }

    var collectionPayload: ClipboardCollectionDragPayload? {
        guard kind == .collection, let collectionID else { return nil }
        return ClipboardCollectionDragPayload(collectionID: collectionID)
    }

    /// JSON is intentionally used as the transport UTI. The payload still
    /// validates all identifiers against the in-process repository before an
    /// operation is applied, while AppKit can reliably negotiate this public
    /// pasteboard type in a nonactivating panel.
    static var contentType: UTType { .json }

    func makeItemProvider() -> NSItemProvider {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        NotificationCenter.default.post(name: .displayPilotClipboardDragDidBegin, object: nil)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: Self.contentType.identifier,
            visibility: .all
        ) { completion in
            completion(data, nil)
            return nil
        }
        DisplayPilotLog.clipboard.notice(
            "Clipboard organization drag began kind=\(kind.rawValue, privacy: .public) json=\(provider.hasItemConformingToTypeIdentifier(Self.contentType.identifier), privacy: .public)"
        )
        return provider
    }

    @discardableResult
    static func loadFirst(
        from providers: [NSItemProvider],
        completion: @escaping @MainActor @Sendable (ClipboardDragPayload?) -> Void
    ) -> Bool {
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(contentType.identifier)
        }) else {
            DisplayPilotLog.clipboard.error("Clipboard organization drop did not contain JSON data")
            return false
        }

        provider.loadDataRepresentation(forTypeIdentifier: contentType.identifier) { data, _ in
            let payload = data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
            Task { @MainActor in
                DisplayPilotLog.clipboard.notice(
                    "Clipboard organization drop decoded=\(payload != nil, privacy: .public)"
                )
                finishSession()
                completion(payload)
            }
        }
        return true
    }

    @MainActor
    static func finishSession() {
        NotificationCenter.default.post(name: .displayPilotClipboardDragDidEnd, object: nil)
    }
}

extension Notification.Name {
    static let displayPilotClipboardDragDidBegin = Notification.Name(
        "DisplayPilotClipboardDragDidBegin"
    )
    static let displayPilotClipboardDragDidEnd = Notification.Name(
        "DisplayPilotClipboardDragDidEnd"
    )
}

extension UTType {
    static let displayPilotClipboardLibraryEntries = UTType(
        exportedAs: "de.vossmedien.displaypilot.clipboard-library-entries"
    )
    static let displayPilotClipboardCollection = UTType(
        exportedAs: "de.vossmedien.displaypilot.clipboard-collection"
    )
}
