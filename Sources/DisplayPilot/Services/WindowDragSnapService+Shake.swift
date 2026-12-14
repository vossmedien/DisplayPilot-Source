import AppKit
import Foundation

@MainActor
extension WindowDragSnapService {
    func scheduleInteractiveHUDTargetPrewarm(_ target: WindowActionTarget?) {
        interactiveHUDTargetPrewarmTask?.cancel()
        interactiveHUDTargetPrewarmTask = nil
        guard settings.isWindowShakeEnabled, let target else { return }

        interactiveHUDTargetPrewarmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(40))
            guard let self,
                  !Task.isCancelled,
                  let pendingGestureTarget,
                  WindowTargetResolver.stableIdentityMatches(
                      original: target,
                      refreshed: pendingGestureTarget
                  )
            else { return }
            AppIconCache.shared.prewarm(bundleIdentifiers: [target.bundleIdentifier])
            self.interactiveHUDTargetPrewarmTask = nil
        }
    }

    func beginInteractiveShake(at location: CGPoint, timestamp: TimeInterval) {
        guard WindowShakePresentationPolicy.shouldAttemptPresentation(
            isEnabled: settings.isWindowShakeEnabled,
            didRecognizeShake: shakeRecognizer.didRecognize,
            secondsSinceLastPresentation: timestamp - lastShakePresentationAt,
            hasBoundTarget: pendingGestureTarget != nil,
            hasDragOrigin: dragStartLocation != nil
        ),
        let pendingGestureTarget,
        let undoSnapshot = pendingGestureUndoSnapshot,
        undoSnapshot.frame(for: pendingGestureTarget) != nil,
        dragStartLocation != nil
        else {
            Self.logger.error("Window shake recognized but presentation policy rejected it")
            return
        }
        Self.logger.info(
            "Window shake recognized directionChanges=\(self.shakeRecognizer.diagnosticDirectionChanges, privacy: .public) distance=\(self.shakeRecognizer.diagnosticTotalDistance, privacy: .public) elapsed=\(self.shakeRecognizer.diagnosticElapsed(at: timestamp), privacy: .public)"
        )
        isShakeHUDActive = WindowActionTargetPresentationRouter.shared.showInteractiveDuringDrag(
            target: pendingGestureTarget,
            anchorPoint: location,
            undoSnapshot: undoSnapshot
        )
        if isShakeHUDActive {
            DiagnosticsEventStore.shared.recordActivity(.shake)
            lastShakePresentationAt = timestamp
            resetDragSnapActivation()
            overlayController.hide()
            Self.logger.info("Window shake interactive HUD presented")
        } else {
            Self.logger.error("Window shake interactive HUD presentation was rejected")
        }
    }
}
