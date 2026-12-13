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
        let flags = CGEventFlags(rawValue: flagsRawValue)
        let needsModifierTarget = settings.isWindowActionClickEnabled &&
            settings.windowActionClickModifier.matches(flags)
        let needsDragTarget = settings.isDragToEdgeSnapEnabled ||
            (settings.isWindowTabGroupsEnabled && (
                settings.isWindowTabGroupDragMergeEnabled || settings.showsWindowTabStrip
            ))
        pendingGestureArmAttempted = settings.isWindowShakeEnabled
        pendingGestureUndoSnapshot = settings.isWindowShakeEnabled ? undoSnapshot : nil
        receivedGestureDrag = false
        lastMergeDiagnostic = nil
        guard needsModifierTarget || settings.isWindowShakeEnabled || needsDragTarget else {
            pendingModifierTarget = nil
            pendingGestureTarget = nil
            pendingDragTarget = nil
            cancelWindowTabGroupMergeSnapshot()
            shakeRecognizer.reset()
            return
        }

        // Native grouped windows are already identified by the live container,
        // so their strip can follow the first drag sample without WindowServer
        // or AX work. A deliberate modifier-click may still use one immediate
        // compositor hit test. Shake mouse-down already captured its undo
        // identity before forwarding native input; other ordinary drag binding
        // happens in the asynchronous snapshot below.
        let target = pendingGestureUndoSnapshot?.target
            ?? windowTabGroupDragTracker?.nativeDragTarget(at: location, receivingWindowID: nil)
            ?? (needsModifierTarget
                ? WindowTargetResolver.geometricTitleBarTarget(at: location)
                : nil)
        pendingModifierTarget = needsModifierTarget ? target : nil
        pendingGestureTarget = settings.isWindowShakeEnabled ? target : nil
        pendingDragTarget = needsDragTarget ? target : nil
        scheduleInteractiveHUDTargetPrewarm(pendingGestureTarget)
        let needsDestinationSnapshot = needsDragTarget &&
            settings.isWindowTabGroupsEnabled &&
            settings.isWindowTabGroupDragMergeEnabled
        if target == nil || needsDestinationSnapshot {
            prepareWindowGestureSnapshot(
                at: location,
                knownSource: target,
                bindsModifierTarget: needsModifierTarget,
                bindsGestureTarget: settings.isWindowShakeEnabled,
                bindsDragTarget: needsDragTarget
            )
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

        let releasedWindowTarget = refreshedDraggedTarget(pendingDragTarget, at: location)
        if let releasedWindowTarget,
           let service = windowLayoutStore.service as? WindowRecoveryService {
            snapAfterDragSettlement(
                releasedWindowTarget,
                action: target.action,
                using: service
            )
        } else {
            Self.logger.info("Drag snap could not bind an exact window; using focused-window fallback")
            windowLayoutStore.snapFocusedWindow(target.action)
        }
    }

    private func snapAfterDragSettlement(
        _ target: WindowActionTarget,
        action: WindowSnapAction,
        using service: WindowRecoveryService
    ) {
        dragCompletionTask?.cancel()
        dragCompletionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.nativeDragSettlementDelayNanoseconds)
            guard let self, !Task.isCancelled else { return }
            defer { dragCompletionTask = nil }
            windowLayoutStore.beginWork()
            do {
                guard let settledTarget = service.revalidatedStableTarget(target) else {
                    throw WindowRecoveryError.targetIdentityChanged
                }
                let result = try await service.snapWindow(
                    settledTarget,
                    action: action
                )
                guard result.didMove else { throw WindowRecoveryError.geometryNotApplied }
                windowLayoutStore.lastMessage = result.message
            } catch {
                windowLayoutStore.lastError = error.localizedDescription
            }
            windowLayoutStore.isWorking = false
            windowLayoutStore.refreshUndoState()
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
