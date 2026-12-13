import Foundation

struct WindowLayoutMatchCandidate: Equatable, Sendable {
    let titleHash: String?
    let appWindowSlotIndex: Int?
}

enum WindowLayoutWindowMatcher {
    static func matchingIndex(
        for item: WindowLayoutItem,
        in candidates: [WindowLayoutMatchCandidate]
    ) -> Int? {
        if let titleHash = item.titleHash,
           let index = candidates.firstIndex(where: { $0.titleHash == titleHash }) {
            return index
        }

        if let slotIndex = item.appWindowSlotIndex,
           let index = candidates.firstIndex(where: { $0.appWindowSlotIndex == slotIndex }) {
            return index
        }

        return candidates.indices.first
    }
}
