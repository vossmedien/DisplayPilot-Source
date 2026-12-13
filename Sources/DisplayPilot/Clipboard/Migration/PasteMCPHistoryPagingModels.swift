import Foundation

struct HistorySearchSegment: Sendable {
    private static let minimumDuration: TimeInterval = 0.001
    private static let maximumDepth = 40

    var startDate: Date
    var endDate: Date
    var depth: Int

    func split() -> (older: Self, newer: Self)? {
        let duration = endDate.timeIntervalSince(startDate)
        guard duration > Self.minimumDuration, depth < Self.maximumDepth else { return nil }
        let midpoint = startDate.addingTimeInterval(duration / 2)
        guard midpoint > startDate, midpoint < endDate else { return nil }
        return (
            Self(startDate: startDate, endDate: midpoint, depth: depth + 1),
            Self(startDate: midpoint, endDate: endDate, depth: depth + 1)
        )
    }
}

struct HistorySearchResult: Sendable {
    var items: [PasteMCPHistorySearchItem]
    var malformedCount: Int
    var outOfRangeCount: Int
    var isTruncated: Bool
}

struct HistoryHydrationResult: Sendable {
    var entries: [PasteHistoryEntryDescriptor]
    var failedCount: Int
}

struct HistoryHydrationItem: Sendable {
    var index: Int
    var entry: PasteHistoryEntryDescriptor?
    var error: PastePinboardMigrationError?
}
