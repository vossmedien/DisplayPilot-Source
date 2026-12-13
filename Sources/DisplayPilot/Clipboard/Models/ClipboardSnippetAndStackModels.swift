import Foundation

enum ClipboardSnippetFormat: String, CaseIterable, Codable, Sendable {
    case plainText
    case richText
}

struct ClipboardSnippet: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var keyword: String?
    var template: String
    var format: ClipboardSnippetFormat
    var collectionIDs: Set<String>
    var isExpansionEnabled: Bool
    var createdAt: Date
    var updatedAt: Date

    init(
        id: String = UUID().uuidString,
        name: String,
        keyword: String? = nil,
        template: String,
        format: ClipboardSnippetFormat = .plainText,
        collectionIDs: Set<String> = [],
        isExpansionEnabled: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.template = template
        self.format = format
        self.collectionIDs = collectionIDs
        self.isExpansionEnabled = isExpansionEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

enum ClipboardStackDirection: String, Codable, Sendable {
    case firstInFirstOut
    case lastInFirstOut
}

struct ClipboardStack: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var itemIDs: [String]
    var nextIndex: Int
    var direction: ClipboardStackDirection
    var isActive: Bool

    init(
        id: String = UUID().uuidString,
        itemIDs: [String],
        direction: ClipboardStackDirection = .firstInFirstOut,
        isActive: Bool = true
    ) {
        self.id = id
        self.itemIDs = Self.unique(itemIDs)
        self.direction = direction
        nextIndex = direction == .firstInFirstOut ? 0 : max(self.itemIDs.count - 1, 0)
        self.isActive = isActive && !self.itemIDs.isEmpty
    }

    var nextItemID: String? {
        guard isActive, itemIDs.indices.contains(nextIndex) else { return nil }
        return itemIDs[nextIndex]
    }

    var remainingItemIDs: [String] {
        guard isActive, itemIDs.indices.contains(nextIndex) else { return [] }
        switch direction {
        case .firstInFirstOut:
            return Array(itemIDs[nextIndex...])
        case .lastInFirstOut:
            return Array(itemIDs[...nextIndex].reversed())
        }
    }

    var remainingCount: Int { remainingItemIDs.count }

    mutating func advance() {
        guard isActive else { return }
        switch direction {
        case .firstInFirstOut:
            nextIndex += 1
            if nextIndex >= itemIDs.count { isActive = false }
        case .lastInFirstOut:
            nextIndex -= 1
            if nextIndex < 0 { isActive = false }
        }
    }

    mutating func consume(itemID: String) {
        guard isActive else { return }
        if nextItemID == itemID {
            advance()
            return
        }
        let remaining = remainingItemIDs.filter { $0 != itemID }
        itemIDs = direction == .firstInFirstOut ? remaining : Array(remaining.reversed())
        nextIndex = direction == .firstInFirstOut ? 0 : max(itemIDs.count - 1, 0)
        isActive = !itemIDs.isEmpty
    }

    mutating func removeMissingItems(_ availableIDs: Set<String>) {
        let remaining = remainingItemIDs.filter(availableIDs.contains)
        itemIDs = direction == .firstInFirstOut ? remaining : Array(remaining.reversed())
        nextIndex = direction == .firstInFirstOut ? 0 : max(itemIDs.count - 1, 0)
        isActive = !itemIDs.isEmpty
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.prefix(100).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
