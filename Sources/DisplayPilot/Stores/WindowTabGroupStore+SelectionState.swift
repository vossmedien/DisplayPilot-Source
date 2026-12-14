import Combine
import CoreGraphics
import Foundation

@MainActor
extension WindowTabGroupStore {
    func recordActivation(_ result: WindowTabGroupActivationResult) {
        lastActivationResult = result
    }

    func resolvedMember(for target: WindowActionTarget) -> WindowTabGroupMember? {
        windowService.cachedMember(for: target, in: groups)
            ?? windowService.member(for: target)
    }

    func beginSelectionTransition() {
        selectionIntent = nil
        isSwitching = true
    }

    func trackSelectionFocus(
        groupID: String,
        memberID: String,
        target: WindowActionTarget
    ) {
        selectionIntent = WindowTabGroupSelectionIntent(
            groupID: groupID,
            memberID: memberID,
            identity: WindowTabGroupRuntimeIdentity(target),
            expiresAt: CFAbsoluteTimeGetCurrent() +
                Self.selectionFocusLeaseDuration
        )
    }

    func cancelSelectionTransition() {
        selectionTask?.cancel()
        failSelectionTransition()
    }

    /// Publishes the committed presentation while the strip is still frozen,
    /// then makes the completed state interactive in one final notification.
    func finishSelectionTransition(frameOverride: CGRect? = nil) {
        refreshPresentation(frameOverride: frameOverride)
        selectionTask = nil
        isSwitching = false
    }

    /// Restores a coherent presentation before ending the frozen state. This
    /// avoids briefly ordering the strip against a stale or parked window.
    func failSelectionTransition() {
        selectionTask = nil
        selectionIntent = nil
        refreshPresentation()
        isSwitching = false
    }

    func awaitPendingSelectionResult() async -> Bool? {
        guard let selectionTask else { return nil }
        return await selectionTask.value
    }
}

