import AppKit
import CoreGraphics
import Foundation
import OSLog

@MainActor
extension WindowDragSnapService {
    private var allowsEdgeGesture: Bool {
        guard settings.isDragToEdgeSnapEnabled else { return false }
        let rule = settings.exceptions.rule(for: moveSource?.bundleIdentifier)
        return !rule.gaming && !rule.edges
    }

    func updateDragSnapTarget(
        for location: CGPoint,
        flagsRawValue: UInt64,
        timestamp: TimeInterval
    ) {
        guard allowsEdgeGesture, moveConfirmed, let start = dragStartLocation,
              hypot(location.x - start.x, location.y - start.y) >= Self.minimumDragDistance
        else {
            resetDragSnapActivation()
            return
        }

        let lockedVisibleFrame = displayLockVisibleFrame(flagsRawValue: flagsRawValue)
        let resolvedLocation = lockedVisibleFrame.map {
            WindowDragSnapTargetResolver.clampedPoint(location, to: $0, inset: 6)
        } ?? location
        if let lockedVisibleFrame,
           timestamp - lastConstraintEvaluationAt >= Self.evaluationInterval {
            lastConstraintEvaluationAt = timestamp
            if resolvedLocation != location {
                Self.logger.debug(
                    "Constrained drag snap cursor to start display \(lockedVisibleFrame.debugDescription, privacy: .public)"
                )
            }
            if let moveSource, let service = windowLayoutStore.service as? WindowRecoveryService {
                _ = try? service.constrainWindow(moveSource, toVisibleFrame: lockedVisibleFrame)
            }
        }

        let candidate = resolvedDragSnapTarget(
            for: resolvedLocation,
            lockedVisibleFrame: lockedVisibleFrame,
            dragVector: dragDirectionTracker.update(
                to: resolvedLocation,
                fallbackStart: start
            )
        )
        let decision = snapActivationGate.update(
            candidate: candidate,
            timestamp: timestamp,
            dwellDuration: settings.effectiveDragToEdgeActivationDelay,
            isInstantModifierActive: settings.dragToEdgeInstantActivationModifier.matches(
                CGEventFlags(rawValue: flagsRawValue)
            )
        )
        currentTarget = decision.activeTarget
        reconcileSnapActivationTask(with: decision)

        if settings.showsDragToEdgePreview, let currentTarget {
            overlayController.show(target: currentTarget)
        } else {
            overlayController.hideSnap()
        }
    }

    func validatedDragSnapTargetForRelease(
        at location: CGPoint,
        flagsRawValue: UInt64,
        timestamp: TimeInterval
    ) -> WindowDragSnapTarget? {
        guard allowsEdgeGesture,
              let start = dragStartLocation,
              hypot(location.x - start.x, location.y - start.y) >= Self.minimumDragDistance
        else { return nil }

        let lockedVisibleFrame = displayLockVisibleFrame(flagsRawValue: flagsRawValue)
        let resolvedLocation = lockedVisibleFrame.map {
            WindowDragSnapTargetResolver.clampedPoint(location, to: $0, inset: 6)
        } ?? location
        let candidate = resolvedDragSnapTarget(
            for: resolvedLocation,
            lockedVisibleFrame: lockedVisibleFrame,
            dragVector: dragDirectionTracker.vectorForRecheck(
                at: resolvedLocation,
                fallbackStart: start
            )
        )
        // A quick Option-drop may precede the asynchronous probe. Only
        // revalidate on an actual edge and only for the original window.
        if !moveConfirmed {
            guard candidate != nil, let moveSource,
                  settings.dragToEdgeInstantActivationModifier.matches(CGEventFlags(rawValue: flagsRawValue)),
                  permissionChecker.isAccessibilityTrusted(prompt: false),
                  let live = WindowTargetResolver.revalidateFocusedWindowDuringDrag(moveSource)?.target,
                  Self.followsPointer(source: moveSource, live: live, from: start, to: location)
            else { return nil }
        }
        _ = snapActivationGate.update(
            candidate: candidate,
            timestamp: timestamp,
            dwellDuration: settings.effectiveDragToEdgeActivationDelay,
            isInstantModifierActive: settings.dragToEdgeInstantActivationModifier.matches(
                CGEventFlags(rawValue: flagsRawValue)
            )
        )
        return snapActivationGate.validatedActiveTarget(candidateAtRelease: candidate)
    }

    func resetDragSnapActivation() {
        snapActivationGeneration &+= 1
        snapActivationTask?.cancel()
        snapActivationTask = nil
        snapActivationScheduledDeadline = nil
        snapActivationGate.reset()
        currentTarget = nil
        overlayController.hideSnap()
    }

    private func resolvedDragSnapTarget(
        for location: CGPoint,
        lockedVisibleFrame: CGRect?,
        dragVector: CGVector
    ) -> WindowDragSnapTarget? {
        WindowDragSnapTargetResolver.target(
            for: location,
            screenRegions: NSScreen.screens.map {
                WindowDragSnapScreenRegion(
                    visibleFrame: $0.visibleFrame,
                    activationFrame: $0.frame
                )
            },
            lockedVisibleFrame: lockedVisibleFrame,
            threshold: CGFloat(settings.effectiveDragToEdgeThreshold),
            snapSpacing: settings.effectiveSnapSpacing,
            dragVector: dragVector
        )
    }

    private func reconcileSnapActivationTask(
        with decision: WindowDragSnapActivationDecision
    ) {
        guard let deadline = decision.dwellDeadline,
              let candidate = decision.candidate
        else {
            snapActivationGeneration &+= 1
            snapActivationTask?.cancel()
            snapActivationTask = nil
            snapActivationScheduledDeadline = nil
            return
        }

        if snapActivationTask != nil,
           snapActivationScheduledDeadline == deadline {
            return
        }

        snapActivationGeneration &+= 1
        let generation = snapActivationGeneration
        snapActivationTask?.cancel()
        snapActivationScheduledDeadline = deadline
        let remaining = max(0, deadline - Self.continuousNow())
        let nanoseconds = UInt64((remaining * 1_000_000_000).rounded(.up))
        snapActivationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard let self,
                  !Task.isCancelled,
                  snapActivationGeneration == generation,
                  snapActivationGate.candidate == candidate
            else { return }

            snapActivationTask = nil
            snapActivationScheduledDeadline = nil
            let input = eventTapState.inputSnapshot()
            guard dragStartLocation != nil,
                  settings.isDragToEdgeSnapEnabled
            else {
                resetDragSnapActivation()
                return
            }
            // The event-tap thread marks the gesture inactive before its
            // queued mouse-up is handled on the main actor. Preserve the gate
            // here so release validation owns that final state transition.
            guard input.isPointerGestureActive,
                  let location = input.location
            else { return }
            updateDragSnapTarget(
                for: location,
                flagsRawValue: input.flagsRawValue,
                timestamp: Self.continuousNow()
            )
        }
    }

    private func displayLockVisibleFrame(flagsRawValue: UInt64) -> CGRect? {
        guard settings.locksDragSnapToStartDisplay,
              let dragStartVisibleFrame
        else {
            return nil
        }

        let flags = CGEventFlags(rawValue: flagsRawValue)
        guard flags.contains(.maskCommand) else {
            return nil
        }

        return dragStartVisibleFrame
    }

    func visibleFrame(containingOrNear point: CGPoint) -> CGRect? {
        if let containing = NSScreen.screens.first(where: {
            $0.visibleFrame.insetBy(dx: -2, dy: -2).contains(point)
        }) {
            return containing.visibleFrame
        }

        return NSScreen.screens.first {
            $0.frame.insetBy(dx: -2, dy: -2).contains(point)
        }?.visibleFrame
    }
}
