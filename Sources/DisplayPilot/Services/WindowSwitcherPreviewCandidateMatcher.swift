import CoreGraphics
import Foundation

struct WindowSwitcherPreviewCandidateIdentity: Equatable, Sendable {
    let windowID: CGWindowID
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let processGeneration: UInt64
}

enum WindowSwitcherPreviewCandidateMatcher {
    static func matches(
        request: WindowSwitcherPreviewRequest,
        candidate: WindowSwitcherPreviewCandidateIdentity
    ) -> Bool {
        guard request.windowID == candidate.windowID,
              request.processIdentifier > 0,
              request.processIdentifier == candidate.processIdentifier,
              request.processGeneration > 0,
              request.processGeneration == candidate.processGeneration
        else { return false }

        let expectedBundle = normalized(request.bundleIdentifier)
        let candidateBundle = normalized(candidate.bundleIdentifier)
        guard expectedBundle == candidateBundle else { return false }
        return expectedBundle != nil
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value = value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
            !value.isEmpty
        else { return nil }
        return value
    }
}
