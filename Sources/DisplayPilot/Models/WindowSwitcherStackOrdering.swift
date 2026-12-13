import CoreGraphics
import Foundation

enum WindowSwitcherStackOrdering {
    static func sorted(
        _ items: [WindowSwitcherItem],
        visibleStackRankByWindowID: [CGWindowID: Int]
    ) -> [WindowSwitcherItem] {
        items.enumerated().sorted { lhs, rhs in
            let lhsRank = lhs.element.windowID.flatMap { visibleStackRankByWindowID[$0] }
            let rhsRank = rhs.element.windowID.flatMap { visibleStackRankByWindowID[$0] }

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
}
