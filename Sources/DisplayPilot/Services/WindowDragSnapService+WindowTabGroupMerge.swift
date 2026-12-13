import AppKit
import Foundation

@MainActor
extension WindowDragSnapService {
    func updateWindowTabGroupMergeCandidate(
        at location: CGPoint,
        timestamp: TimeInterval,
        flagsRawValue: UInt64
    ) -> Bool {
        guard settings.windowTabGroupDragActivationModifier.matches(
                  CGEventFlags(rawValue: flagsRawValue)
              ),
              settings.isWindowTabGroupsEnabled,
              settings.isWindowTabGroupDragMergeEnabled,
              let windowTabGroupStore,
              let source = pendingDragTarget,
              let start = dragStartLocation,
              hypot(location.x - start.x, location.y - start.y) >= Self.minimumMergeDragDistance
        else {
            resetWindowTabGroupMerge()
            return false
        }

        if timestamp - lastMergeEvaluationAt < Self.windowTabGroupMergeEvaluationInterval,
           let candidate = mergeCandidateTarget {
            updateMergeReadiness(candidate: candidate, timestamp: timestamp)
            return true
        }
        lastMergeEvaluationAt = timestamp

        guard let destination = windowTabGroupDragTracker?.mergeDestination(at: location)
            ?? mergeSnapshot?.titleBarTarget(below: source, at: location)
        else {
            noteMergeDiagnostic(mergeSnapshot == nil ? "snapshotPending" : "noTitleBarBelow")
            resetWindowTabGroupMerge()
            return false
        }
        guard windowTabGroupStore.canPreviewMerge(dragged: source, onto: destination) else {
            noteMergeDiagnostic("previewRejected")
            resetWindowTabGroupMerge()
            return false
        }
        if lastMergeDiagnostic != "ready" { noteMergeDiagnostic("candidate") }

        if let current = mergeCandidateTarget,
           WindowTargetResolver.stableIdentityMatches(original: current, refreshed: destination) {
            mergeCandidateTarget = destination
        } else {
            mergeCandidateTarget = destination
            mergeCandidateSince = timestamp
            mergeReadyTarget = nil
            scheduleMergeReadiness(destination: destination)
        }
        updateMergeReadiness(candidate: destination, timestamp: timestamp)
        return true
    }

    func resetWindowTabGroupMerge() {
        let hadMergeState = mergeCandidateTarget != nil ||
            mergeCandidateSince != nil ||
            mergeReadyTarget != nil ||
            mergeHoverTask != nil
        mergeHoverTask?.cancel()
        mergeHoverTask = nil
        mergeCandidateTarget = nil
        mergeCandidateSince = nil
        mergeReadyTarget = nil
        lastMergeEvaluationAt = -Double.infinity
        if hadMergeState {
            overlayController.hideMerge()
        }
    }

    /// Starts at most one WindowServer read for the complete native gesture.
    /// The blocking compositor call runs away from the main actor. It can bind
    /// an otherwise unknown source window and supplies all later merge hover
    /// hit tests from one immutable in-memory snapshot.
    func prepareWindowGestureSnapshot(
        at sourceLocation: CGPoint,
        knownSource: WindowActionTarget?,
        bindsModifierTarget: Bool,
        bindsGestureTarget: Bool,
        bindsDragTarget: Bool
    ) {
        mergeSnapshotGeneration &+= 1
        let generation = mergeSnapshotGeneration
        let geometries = WindowDragSnapScreenGeometry.current()
        let processIdentifier = ProcessInfo.processInfo.processIdentifier
        let capturesMergeDestinations = bindsDragTarget &&
            settings.isWindowTabGroupsEnabled &&
            settings.isWindowTabGroupDragMergeEnabled
        mergeSnapshotTask?.cancel()
        mergeSnapshotExecutor.cancel()
        mergeSnapshot = nil
        mergeSnapshotTask = Task { @MainActor [weak self] in
            guard let self,
                  let snapshot = await mergeSnapshotExecutor.capture(
                      geometries: geometries,
                      excludingProcessIdentifier: processIdentifier
                  )
            else { return }
            guard !Task.isCancelled,
                  mergeSnapshotGeneration == generation,
                  dragStartLocation != nil
            else { return }

            if capturesMergeDestinations {
                mergeSnapshot = snapshot
            }
            let currentLocation = NSEvent.mouseLocation
            let sourcePoint = dragStartLocation.map {
                hypot(currentLocation.x - $0.x, currentLocation.y - $0.y) >= 2
                    ? currentLocation
                    : sourceLocation
            } ?? sourceLocation
            let source = knownSource ?? snapshot.titleBarTarget(at: sourcePoint)
            if bindsModifierTarget, pendingModifierTarget == nil {
                pendingModifierTarget = source
            }
            if bindsGestureTarget, pendingGestureTarget == nil {
                pendingGestureTarget = source
                scheduleInteractiveHUDTargetPrewarm(source)
            }
            if bindsDragTarget, pendingDragTarget == nil {
                pendingDragTarget = source
            }
            mergeSnapshotTask = nil

            if bindsDragTarget,
               !hasStartedWindowTabGroupNativeDrag,
               let source,
               let start = dragStartLocation {
                let current = currentLocation
                if hypot(current.x - start.x, current.y - start.y) >= 2 {
                    // This target's frame was captured after mouse-down. Anchor
                    // a late strip bind at the same pointer sample so the
                    // already-travelled delta is never applied a second time.
                    windowTabGroupDragTracker?.beginNativeDrag(
                        of: source,
                        at: current
                    )
                    windowTabGroupDragTracker?.updateNativeDrag(to: current)
                    hasStartedWindowTabGroupNativeDrag = true
                }
            }

            let inputSnapshot = eventTapState.inputSnapshot()
            guard capturesMergeDestinations,
                  source != nil,
                  inputSnapshot.isPointerGestureActive,
                  let inputLocation = inputSnapshot.location
            else { return }
            if updateWindowTabGroupMergeCandidate(
                at: inputLocation,
                timestamp: Self.continuousNow(),
                flagsRawValue: inputSnapshot.flagsRawValue
            ) {
                resetDragSnapActivation()
            }
        }
    }

    func cancelWindowTabGroupMergeSnapshot() {
        mergeSnapshotGeneration &+= 1
        mergeSnapshotTask?.cancel()
        mergeSnapshotExecutor.cancel()
        mergeSnapshotTask = nil
        mergeSnapshot = nil
    }

    func mergeAfterDragSettlement(
        _ source: WindowActionTarget,
        onto destination: WindowActionTarget
    ) {
        dragCompletionTask?.cancel()
        dragCompletionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.nativeDragSettlementDelayNanoseconds)
            guard let self else { return }
            defer { dragCompletionTask = nil }
            guard !Task.isCancelled,
                  let windowTabGroupStore,
                  let liveSource = WindowTargetResolver.revalidateStableIdentity(source)?.target,
                  let liveDestination = WindowTargetResolver.revalidateStableIdentity(destination)?.target
            else {
                Self.logger.info("Window tab group merge state=settlementRevalidationFailed")
                return
            }
            let accepted = windowTabGroupStore.merge(
                dragged: liveSource,
                onto: liveDestination
            )
            let succeeded: Bool
            if accepted {
                succeeded = await windowTabGroupStore.awaitPendingSelectionResult() ?? false
            } else {
                succeeded = false
            }
            Self.logger.info(
                "Window tab group title-bar merge completed succeeded=\(succeeded, privacy: .public)"
            )
        }
    }

    func validatedWindowTabGroupMergeDestination(
        for source: WindowActionTarget,
        at location: CGPoint,
        flagsRawValue: UInt64
    ) -> WindowActionTarget? {
        guard settings.windowTabGroupDragActivationModifier.matches(
                  CGEventFlags(rawValue: flagsRawValue)
              ),
              let readyDestination = mergeReadyTarget,
              let liveDestination = windowTabGroupDragTracker?.mergeDestination(at: location)
                ?? WindowTargetResolver.titleBarTargetBelow(
                    source,
                    at: location,
                    permissionChecker: permissionChecker
                ),
              WindowTargetResolver.stableIdentityMatches(
                  original: readyDestination,
                  refreshed: liveDestination
              ),
              windowTabGroupStore?.canMerge(
                  dragged: source,
                  onto: liveDestination
              ) == true
        else {
            noteMergeDiagnostic("releaseValidationRejected")
            return nil
        }

        return liveDestination
    }
}
