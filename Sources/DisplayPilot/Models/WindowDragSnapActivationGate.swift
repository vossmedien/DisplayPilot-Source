import Foundation

struct WindowDragSnapActivationDecision: Equatable, Sendable {
    let candidate: WindowDragSnapTarget?
    let activeTarget: WindowDragSnapTarget?
    let dwellDeadline: TimeInterval?
}

/// Separates spatial edge detection from the user's intent to snap.
///
/// A candidate has to remain the same until its dwell deadline. The optional
/// modifier can expose that candidate immediately, but releasing the modifier
/// before the dwell completed returns it to the pending state.
///
/// A target that was already activated in the current gesture re-arms
/// immediately when the pointer returns to it. The user already expressed the
/// snap intent for that target, so a second deliberate dwell would only make
/// the preview feel broken. A different target still needs its own dwell.
struct WindowDragSnapActivationGate: Equatable, Sendable {
    private(set) var candidate: WindowDragSnapTarget?
    private(set) var candidateSince: TimeInterval?
    private(set) var activeTarget: WindowDragSnapTarget?
    private(set) var previouslyActivatedTarget: WindowDragSnapTarget?

    mutating func update(
        candidate nextCandidate: WindowDragSnapTarget?,
        timestamp: TimeInterval,
        dwellDuration: TimeInterval,
        isInstantModifierActive: Bool
    ) -> WindowDragSnapActivationDecision {
        guard let nextCandidate else {
            reset()
            return WindowDragSnapActivationDecision(
                candidate: nil,
                activeTarget: nil,
                dwellDeadline: nil
            )
        }

        if candidate != nextCandidate {
            candidate = nextCandidate
            candidateSince = timestamp
            activeTarget = nil
        }

        let safeDuration = dwellDuration.isFinite ? max(0, dwellDuration) : 0
        let since = candidateSince ?? timestamp
        candidateSince = since
        let deadline = since + safeDuration
        let wasActivatedInGesture = previouslyActivatedTarget == nextCandidate
        let isDwellReady = timestamp >= deadline || wasActivatedInGesture

        activeTarget = isInstantModifierActive || isDwellReady
            ? nextCandidate
            : nil
        if isDwellReady {
            previouslyActivatedTarget = nextCandidate
        }

        return WindowDragSnapActivationDecision(
            candidate: nextCandidate,
            activeTarget: activeTarget,
            dwellDeadline: isDwellReady ? nil : deadline
        )
    }

    func validatedActiveTarget(candidateAtRelease: WindowDragSnapTarget?) -> WindowDragSnapTarget? {
        guard let activeTarget, activeTarget == candidateAtRelease else {
            return nil
        }
        return activeTarget
    }

    /// Clears the current candidate. The activation memory survives until the
    /// next gesture starts, so leaving and re-entering the same edge keeps its
    /// preview responsive.
    mutating func reset() {
        candidate = nil
        candidateSince = nil
        activeTarget = nil
    }

    /// Starts a new pointer gesture and forgets earlier activations.
    mutating func beginGesture() {
        previouslyActivatedTarget = nil
        reset()
    }
}
