import AppKit
import CoreGraphics
import Foundation

@MainActor
extension WindowDragSnapService {
    func prepareWindowGesture(
        at location: CGPoint,
        flagsRawValue: UInt64,
        timestamp: TimeInterval,
        undoSnapshot: WindowGestureUndoSnapshot? = nil
    ) {
        let rule = self.settings.exceptions.rule(for: undoSnapshot?.target.bundleIdentifier)
        let settings = rule.applying(to: self.settings)
        let flags = CGEventFlags(rawValue: flagsRawValue)
        let needsModifierTarget = settings.isWindowActionClickEnabled &&
            settings.windowActionClickModifier.matches(flags)
        mouseDownTime = timestamp
        moveSource = undoSnapshot?.hasLiveFrame == true ? undoSnapshot?.target : nil
        let titleTarget = titleBarSource(at: location)
        pendingModifierTarget = needsModifierTarget
            ? (undoSnapshot == nil ? WindowTargetResolver.geometricTitleBarTarget(at: location) : titleTarget)
            : nil
        if let target = pendingModifierTarget {
            let clickRule = settings.exceptions.rule(for: target.bundleIdentifier)
            if clickRule.gaming || clickRule.titleClick { pendingModifierTarget = nil }
        }
        if rule.gaming { moveSource = nil }
        pendingGestureTarget = settings.isWindowShakeEnabled ? titleTarget : nil
        pendingGestureUndoSnapshot = pendingGestureTarget == nil ? nil : undoSnapshot
        pendingGestureArmAttempted = pendingGestureTarget != nil
        receivedGestureDrag = false
        lastMergeDiagnostic = nil
        pendingDragTarget = settings.isWindowTabGroupsEnabled ? titleTarget : nil
        scheduleInteractiveHUDTargetPrewarm(pendingGestureTarget)
        if pendingDragTarget != nil && settings.isWindowTabGroupDragMergeEnabled {
            prepareWindowGestureSnapshot()
        } else {
            cancelWindowTabGroupMergeSnapshot()
        }
        windowTabGroupDragTracker?.cancelNativeDrag()
        if settings.isWindowShakeEnabled {
            shakeRecognizer.begin(at: location, timestamp: timestamp)
        } else {
            shakeRecognizer.reset()
        }
        if settings.isWindowShakeEnabled {
            Self.logger.info(
                "Window shake armed targetBound=\(self.pendingGestureTarget != nil, privacy: .public)"
            )
        }
    }

    func finishDrag(
        at location: CGPoint,
        flagsRawValue: UInt64,
        timestamp releaseTimestamp: TimeInterval
    ) {
        let startLocation = dragStartLocation
        let modifierTarget = pendingModifierTarget
        let releasedSnapTarget = validatedDragSnapTargetForRelease(
            at: location,
            flagsRawValue: flagsRawValue,
            timestamp: releaseTimestamp
        )
        let deliveryMetrics = eventDeliveryQueue.metricsSnapshot()
        if deliveryMetrics.rawSampleCount > 2 {
            Self.logger.info(
                "Window drag delivery raw=\(deliveryMetrics.rawSampleCount, privacy: .public) coalesced=\(deliveryMetrics.coalescedDragSampleCount, privacy: .public) delivered=\(deliveryMetrics.deliveredSampleCount, privacy: .public) maxQueueDepth=\(deliveryMetrics.maximumQueueDepth, privacy: .public)"
            )
        }
        if pendingGestureArmAttempted, receivedGestureDrag {
            Self.logger.info(
                "Window shake released targetBound=\(self.pendingGestureTarget != nil, privacy: .public) recognized=\(self.shakeRecognizer.didRecognize, privacy: .public) hudActive=\(self.isShakeHUDActive, privacy: .public) directionChanges=\(self.shakeRecognizer.diagnosticDirectionChanges, privacy: .public) distance=\(self.shakeRecognizer.diagnosticTotalDistance, privacy: .public) elapsed=\(self.shakeRecognizer.diagnosticElapsed(at: releaseTimestamp), privacy: .public)"
            )
        }
        defer {
            interactiveHUDTargetPrewarmTask?.cancel()
            interactiveHUDTargetPrewarmTask = nil
            dragStartLocation = nil
            dragDirectionTracker.reset()
            resetDragSnapActivation()
            pendingModifierTarget = nil
            pendingGestureTarget = nil
            pendingGestureUndoSnapshot = nil
            pendingDragTarget = nil
            shakeRecognizer.reset()
            isShakeHUDActive = false
            pendingGestureArmAttempted = false
            receivedGestureDrag = false
            isWindowTabStripGesture = false
            hasStartedWindowTabGroupNativeDrag = false
            resetWindowTabGroupMerge()
            cancelWindowTabGroupMergeSnapshot()
            overlayController.hide()
        }

        if isShakeHUDActive {
            let refreshedTarget = refreshedDraggedTarget(
                pendingGestureTarget,
                at: location
            )
            WindowActionTargetPresentationRouter.shared.finishInteractive(
                pointerLocation: location,
                target: refreshedTarget
            )
            return
        }

        if let modifierTarget,
           let startLocation,
           hypot(location.x - startLocation.x, location.y - startLocation.y) <= 6,
           let refreshedTarget = WindowTargetResolver.revalidate(modifierTarget)?.target {
            DiagnosticsEventStore.shared.recordActivity(.titleClick)
            WindowActionTargetPresentationRouter.shared.show(
                target: refreshedTarget,
                anchorPoint: location
            )
            return
        }

        if lastMergeDiagnostic != nil {
            let released = mergeReadyTarget != nil ? "releasedReady" : "releasedNotReady"
            noteMergeDiagnostic(released)
        }
        // Reject an unavailable merge before synchronous AX/WindowServer work.
        if mergeReadyTarget != nil,
           settings.windowTabGroupDragActivationModifier.matches(CGEventFlags(rawValue: flagsRawValue)),
           let releasedWindowTarget = refreshedDraggedTarget(pendingDragTarget, at: location),
           let mergeDestination = validatedWindowTabGroupMergeDestination(
               for: releasedWindowTarget,
               at: location,
               flagsRawValue: flagsRawValue
           ) {
            mergeAfterDragSettlement(
                releasedWindowTarget,
                onto: mergeDestination
            )
            return
        }

        guard let target = releasedSnapTarget else { return }

        guard permissionChecker.isAccessibilityTrusted(prompt: false) else {
            windowLayoutStore.lastError = WindowRecoveryError.accessibilityPermissionRequired.localizedDescription
            return
        }

        guard let moveSource,
              let releasedWindowTarget = refreshedDraggedTarget(moveSource, at: location),
              Self.sameWindowSize(moveSource, releasedWindowTarget),
              let service = windowLayoutStore.service as? WindowRecoveryService
        else { return }
        snapAfterDragSettlement(
            releasedWindowTarget,
            action: target.action,
            undoFrame: moveSource.frameFingerprint,
            using: service
        )
    }

    private func snapAfterDragSettlement(
        _ target: WindowActionTarget,
        action: WindowSnapAction,
        undoFrame: CGRect,
        using service: WindowRecoveryService
    ) {
        dragCompletionTask?.cancel()
        dragCompletionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.nativeDragSettlementDelayNanoseconds)
            guard let self, !Task.isCancelled else { return }
            defer { if !Task.isCancelled { dragCompletionTask = nil } }
            windowLayoutStore.beginWork()
            defer {
                windowLayoutStore.isWorking = false
                windowLayoutStore.refreshUndoState()
            }
            do {
                guard let settledTarget = service.revalidatedStableTarget(target),
                      Self.sameWindowSize(target, settledTarget) else {
                    throw WindowRecoveryError.targetIdentityChanged
                }
                let result = try await service.snapWindow(
                    settledTarget,
                    action: action,
                    undoFrame: undoFrame
                )
                guard !Task.isCancelled else { return }
                guard result.didMove else { throw WindowRecoveryError.geometryNotApplied }
                DiagnosticsEventStore.shared.recordActivity(.snap(action))
                windowLayoutStore.lastMessage = result.message
            } catch {
                guard !Task.isCancelled else { return }
                DiagnosticsEventStore.shared.recordActivity(.snapFailed)
                windowLayoutStore.lastError = error.localizedDescription
            }
        }
    }

    private func refreshedDraggedTarget(
        _ original: WindowActionTarget?,
        at location: CGPoint
    ) -> WindowActionTarget? {
        guard let original else { return nil }
        if let liveTarget = WindowTargetResolver.focusedWindowBeingDragged(
            at: location,
            permissionChecker: permissionChecker
        ),
           WindowTargetResolver.stableIdentityMatches(
               original: original,
               refreshed: liveTarget
           ) {
            return liveTarget
        }
        return WindowTargetResolver.revalidateFocusedWindowDuringDrag(original)?.target
    }
}
