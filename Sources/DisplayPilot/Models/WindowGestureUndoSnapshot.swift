import CoreGraphics

/// Mouse-down geometry belongs to one window/process lifetime, independently
/// of the later live geometry used to place or revalidate the drag target.
struct WindowGestureUndoSnapshot: Equatable, Sendable {
    let target: WindowActionTarget
    // A cached group can identify the window, but not where this drag began.
    var hasLiveFrame = true

    func frame(for liveTarget: WindowActionTarget) -> CGRect? {
        guard WindowTargetResolver.stableIdentityMatches(
            original: target,
            refreshed: liveTarget
        ) else { return nil }
        return target.frameFingerprint
    }
}
