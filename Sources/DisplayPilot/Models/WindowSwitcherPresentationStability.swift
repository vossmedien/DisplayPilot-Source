import CoreGraphics
import Foundation

struct WindowSwitcherPresentationStability: Equatable {
    private var orderedItemIDs: [String] = []
    private var layoutFramesByItemID: [String: CGRect?] = [:]

    var isFrozen: Bool {
        !orderedItemIDs.isEmpty
    }

    mutating func freezeIfNeeded(items: [WindowSwitcherItem]) {
        guard !items.isEmpty else {
            return
        }

        if orderedItemIDs.isEmpty {
            var seenItemIDs = Set<String>()
            orderedItemIDs = items.compactMap { item in
                seenItemIDs.insert(item.id).inserted ? item.id : nil
            }
        }

        for item in items where !layoutFramesByItemID.keys.contains(item.id) {
            layoutFramesByItemID[item.id] = item.frame
        }
    }

    mutating func clear() {
        orderedItemIDs = []
        layoutFramesByItemID = [:]
    }

    mutating func remove(itemIDs: Set<String>) {
        guard !itemIDs.isEmpty else { return }
        orderedItemIDs.removeAll { itemIDs.contains($0) }
        for itemID in itemIDs {
            layoutFramesByItemID.removeValue(forKey: itemID)
        }
    }

    func ordered(_ items: [WindowSwitcherItem]) -> [WindowSwitcherItem] {
        guard !orderedItemIDs.isEmpty else {
            return items
        }

        let rankByID = Dictionary(uniqueKeysWithValues: orderedItemIDs.enumerated().map { index, id in
            (id, index)
        })

        return items.enumerated().sorted { lhs, rhs in
            let lhsRank = rankByID[lhs.element.id]
            let rhsRank = rankByID[rhs.element.id]

            switch (lhsRank, rhsRank) {
            case let (.some(lhsRank), .some(rhsRank)) where lhsRank != rhsRank:
                return lhsRank < rhsRank
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            default:
                return lhs.offset < rhs.offset
            }
        }
        .map(\.element)
    }

    func layoutFrame(for item: WindowSwitcherItem) -> CGRect? {
        guard let layoutFrame = layoutFramesByItemID[item.id] else {
            return item.frame
        }

        return layoutFrame
    }
}
