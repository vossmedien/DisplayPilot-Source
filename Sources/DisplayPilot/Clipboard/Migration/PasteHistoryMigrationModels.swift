import Foundation

struct PasteHistoryImportRequest: Equatable, Sendable {
    static let allowedMaximumItemCounts = [100, 250, 500, 1_000]

    var startDate: Date
    var endDate: Date
    var maximumItemCount: Int

    init(startDate: Date, endDate: Date, maximumItemCount: Int) throws {
        guard startDate < endDate else { throw PastePinboardMigrationError.invalidDateRange }
        self.startDate = startDate
        self.endDate = endDate
        self.maximumItemCount = Self.allowedMaximumItemCounts.contains(maximumItemCount)
            ? maximumItemCount
            : 250
    }
}

struct PasteHistoryEntryDescriptor: Equatable, Identifiable, Sendable {
    var id: String
    var occurredAt: Date
    var sourceBundleIdentifier: String?
    var sourceApplicationName: String?
    var sourceDeviceName: String? = nil
    var representations: [ClipboardRepresentation]
    var pasteboardTypes: Set<String>
    var sourcePinboardIdentifiers: Set<String> = []
    var collectionIDs: Set<String> = []
}

struct PasteMCPHistorySearchItem: Equatable, Identifiable, Sendable {
    var id: String
    var occurredAt: Date
    var sourceApplicationName: String?
    var sourceDeviceName: String?
    var sourceType: String
    var sourcePinboardIdentifiers: Set<String> = []
    var hasSourceTimestamp: Bool = true
}

struct PasteMCPHistorySearchPage: Equatable, Sendable {
    var items: [PasteMCPHistorySearchItem]
    var malformedCount: Int
    var outOfRangeCount: Int
    var hasMore: Bool
}

struct PasteHistoryDiscoveryResult: Equatable, Sendable {
    var entries: [PasteHistoryEntryDescriptor]
    var malformedCount: Int
    var outOfRangeCount: Int
    var protectedCount: Int
    var isTruncated: Bool

    var sourceApplicationNames: [String] {
        Array(Set(entries.compactMap(\.sourceApplicationName))).sorted()
    }

    var representationKinds: Set<ClipboardRepresentationKind> {
        Set(entries.flatMap(\.representations).map(\.kind))
    }
}

struct PastePinboardSearchPage: Equatable, Sendable {
    var items: [PasteMCPHistorySearchItem]
    var malformedCount: Int
    var hasMore: Bool
}

struct PastePinboardContentDiscoveryResult: Equatable, Sendable {
    var entries: [PasteHistoryEntryDescriptor]
    var expectedMembershipCount: Int
    var discoveredMembershipCount: Int
    var malformedCount: Int
    var failedItemCount: Int
    var truncatedPinboardCount: Int
}

protocol PasteHistoryDiscovering: Sendable {
    func history(
        using connection: PasteMCPConnection,
        request: PasteHistoryImportRequest
    ) async throws -> PasteHistoryDiscoveryResult
}
