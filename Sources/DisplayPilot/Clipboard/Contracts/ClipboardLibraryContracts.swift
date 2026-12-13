import Foundation

struct ClipboardCollectionMembershipUpdate: Equatable, Sendable {
    var items: [ClipboardItem]
    var snippets: [ClipboardSnippet]
}

protocol ClipboardLibraryRepository: Sendable {
    func collections() async throws -> [ClipboardCollection]
    func saveCollection(_ collection: ClipboardCollection) async throws
    func reorderCollections(orderedIDs: [String]) async throws -> [ClipboardCollection]
    func deleteCollection(id: String) async throws

    func smartCollections() async throws -> [SmartCollectionRule]
    func saveSmartCollection(_ collection: SmartCollectionRule) async throws
    func deleteSmartCollection(id: String) async throws

    func snippets() async throws -> [ClipboardSnippet]
    func saveSnippet(_ snippet: ClipboardSnippet) async throws
    func deleteSnippet(id: String) async throws

    func renameItem(itemID: String, name: String?, deviceIdentifier: String) async throws -> ClipboardItem

    func updateOrganization(
        itemID: String,
        isPinned: Bool,
        collectionIDs: Set<String>
    ) async throws -> ClipboardItem
    func updateCollectionMemberships(
        itemIDs: [String],
        snippetIDs: [String],
        from sourceCollectionID: String?,
        to destinationCollectionID: String
    ) async throws -> ClipboardCollectionMembershipUpdate
    func items(
        inCollection collectionID: String,
        matching query: ClipboardSearchQuery,
        beforeSequence: Int64?
    ) async throws -> [ClipboardItem]
    func items(matching rule: SmartCollectionRule, query: ClipboardSearchQuery) async throws -> [ClipboardItem]
}

extension ClipboardLibraryRepository {
    func renameItem(itemID: String, name: String?, deviceIdentifier: String) async throws -> ClipboardItem {
        throw ClipboardLibraryError.itemUnavailable
    }
}

protocol ClipboardLibraryArchiving: Sendable {
    func exportArchive(_ archive: ClipboardLibraryArchive, to url: URL) async throws
    func importArchive(from url: URL) async throws -> ClipboardLibraryArchive
}
