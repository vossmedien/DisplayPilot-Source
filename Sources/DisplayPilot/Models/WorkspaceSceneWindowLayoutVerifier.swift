import Foundation

struct WorkspaceSceneWindowLayoutVerification: Equatable, Sendable {
    let matched: Int
    let missing: Int
    let misplaced: Int

    var isVerified: Bool { missing == 0 && misplaced == 0 }
}

enum WorkspaceSceneWindowLayoutVerifier {
    static func verify(
        target: WindowLayoutSnapshot,
        actual: WindowLayoutSnapshot,
        tolerance: Double = 0.035
    ) -> WorkspaceSceneWindowLayoutVerification {
        var candidates = actual.windows
        var matched = 0
        var missing = 0
        var misplaced = 0
        for targetWindow in target.windows {
            guard let index = candidates.firstIndex(where: { candidate in
                candidate.appBundleIdentifier == targetWindow.appBundleIdentifier &&
                    (targetWindow.titleHash == nil || candidate.titleHash == targetWindow.titleHash) &&
                    (targetWindow.appWindowSlotIndex == nil || candidate.appWindowSlotIndex == targetWindow.appWindowSlotIndex) &&
                    (targetWindow.displayID == nil || candidate.displayID == targetWindow.displayID)
            }) else {
                if targetWindow.restorationPolicy != .skipIfMissing { missing += 1 }
                continue
            }
            let actualWindow = candidates.remove(at: index)
            if framesMatch(targetWindow.normalizedFrame, actualWindow.normalizedFrame, tolerance: tolerance) {
                matched += 1
            } else {
                misplaced += 1
            }
        }
        return WorkspaceSceneWindowLayoutVerification(matched: matched, missing: missing, misplaced: misplaced)
    }

    private static func framesMatch(_ lhs: CodableRect, _ rhs: CodableRect, tolerance: Double) -> Bool {
        abs(lhs.x - rhs.x) <= tolerance &&
            abs(lhs.y - rhs.y) <= tolerance &&
            abs(lhs.width - rhs.width) <= tolerance &&
            abs(lhs.height - rhs.height) <= tolerance
    }
}
