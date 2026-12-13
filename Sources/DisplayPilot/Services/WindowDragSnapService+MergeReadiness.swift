import AppKit
import Foundation

@MainActor
extension WindowDragSnapService {
    func updateMergeReadiness(
        candidate: WindowActionTarget,
        timestamp: TimeInterval
    ) {
        let isReady = mergeCandidateSince.map {
            timestamp - $0 >= mergeHoverDuration
        } ?? false
        mergeReadyTarget = isReady ? candidate : nil
        if isReady { noteMergeDiagnostic("ready") }
        overlayController.showMerge(destination: candidate, isReady: isReady)
    }

    func scheduleMergeReadiness(destination: WindowActionTarget) {
        mergeHoverTask?.cancel()
        let hoverDuration = mergeHoverDuration
        mergeHoverTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int64((hoverDuration * 1_000).rounded())))
            guard let self else { return }
            let inputSnapshot = eventTapState.inputSnapshot()
            guard !Task.isCancelled,
                  inputSnapshot.isPointerGestureActive,
                  settings.windowTabGroupDragActivationModifier.matches(
                      CGEventFlags(rawValue: inputSnapshot.flagsRawValue)
                  ),
                  dragStartLocation != nil,
                  let current = mergeCandidateTarget,
                  WindowTargetResolver.stableIdentityMatches(
                      original: destination,
                      refreshed: current
                  ),
                  let source = pendingDragTarget,
                  let liveDestination = windowTabGroupDragTracker?.mergeDestination(
                      at: NSEvent.mouseLocation
                  ) ?? mergeSnapshot?.titleBarTarget(
                      below: source,
                      at: NSEvent.mouseLocation
                  ),
                  WindowTargetResolver.stableIdentityMatches(
                      original: destination,
                      refreshed: liveDestination
                  ),
                  windowTabGroupStore?.canPreviewMerge(
                      dragged: source,
                      onto: liveDestination
                  ) == true
            else { return }
            mergeCandidateTarget = liveDestination
            mergeReadyTarget = liveDestination
            noteMergeDiagnostic("ready")
            overlayController.showMerge(destination: liveDestination, isReady: true)
            mergeHoverTask = nil
        }
    }

    /// Logs each change of the merge decision once per gesture. Reasons are
    /// fixed identifiers; no window titles or identities leave the process.
    func noteMergeDiagnostic(_ reason: String) {
        guard lastMergeDiagnostic != reason else { return }
        lastMergeDiagnostic = reason
        Self.logger.info("Window tab group merge state=\(reason, privacy: .public)")
    }

    static let minimumMergeDragDistance = 24.0
}
