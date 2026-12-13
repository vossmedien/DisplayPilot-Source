import AppKit
import CoreGraphics
import Foundation

@MainActor
extension WindowDragSnapService {
    func handle(
        type: CGEventType,
        location: CGPoint,
        flagsRawValue: UInt64,
        timestamp: TimeInterval,
        undoSnapshot: WindowGestureUndoSnapshot? = nil,
        shakeSnapshot: WindowShakeGestureRecognizer? = nil
    ) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            cancelInterruptedGesture()
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
                inputDiagnostics.recordRecoveryAttempt(.dragSnap)
            }
            return
        }

        switch type {
        case .leftMouseDown:
            isWindowTabStripGesture = windowTabGroupDragTracker?.ownsInteractiveSurface(
                at: location
            ) == true
            hasStartedWindowTabGroupNativeDrag = false
            if isWindowTabStripGesture {
                dragStartLocation = nil
                dragDirectionTracker.reset()
                dragStartVisibleFrame = nil
                resetDragSnapActivation()
                snapActivationGate.beginGesture()
                pendingModifierTarget = nil
                pendingGestureTarget = nil
                pendingGestureUndoSnapshot = nil
                pendingDragTarget = nil
                cancelWindowTabGroupMergeSnapshot()
                windowTabGroupDragTracker?.cancelNativeDrag()
                return
            }
            dragStartLocation = location
            dragDirectionTracker.begin(at: location)
            dragStartVisibleFrame = visibleFrame(containingOrNear: location)
            resetDragSnapActivation()
            snapActivationGate.beginGesture()
            lastConstraintEvaluationAt = -Double.infinity
            prepareWindowGesture(
                at: location,
                flagsRawValue: flagsRawValue,
                timestamp: timestamp,
                undoSnapshot: undoSnapshot
            )
        case .leftMouseDragged:
            guard !isWindowTabStripGesture else { return }
            if !hasStartedWindowTabGroupNativeDrag,
               let pendingDragTarget,
               let dragStartLocation,
               hypot(location.x - dragStartLocation.x, location.y - dragStartLocation.y) >= 2 {
                windowTabGroupDragTracker?.beginNativeDrag(
                    of: pendingDragTarget,
                    at: dragStartLocation
                )
                hasStartedWindowTabGroupNativeDrag = true
                windowTabGroupDragTracker?.updateNativeDrag(to: location)
            }
            // Later samples already moved the strip inside the tap callback;
            // replaying these queued (older) samples would pull it backwards.
            if pendingGestureArmAttempted {
                receivedGestureDrag = true
            }
            if pendingGestureArmAttempted {
                if let shakeSnapshot {
                    shakeRecognizer = shakeSnapshot
                } else {
                    shakeRecognizer.record(point: location, timestamp: timestamp)
                }
                if shakeRecognizer.didRecognize,
                   pendingGestureTarget != nil,
                   !isShakeHUDActive {
                    beginInteractiveShake(at: location, timestamp: timestamp)
                }
            }
            if isShakeHUDActive {
                resetDragSnapActivation()
                overlayController.hide()
                WindowActionTargetPresentationRouter.shared.updateInteractive(pointerLocation: location)
            } else if updateWindowTabGroupMergeCandidate(
                at: location,
                timestamp: timestamp,
                flagsRawValue: flagsRawValue
            ) {
                resetDragSnapActivation()
            } else if settings.isDragToEdgeSnapEnabled {
                updateDragSnapTarget(
                    for: location,
                    flagsRawValue: flagsRawValue,
                    timestamp: timestamp
                )
            } else {
                resetDragSnapActivation()
            }
        case .flagsChanged:
            handleWindowTabGroupModifierChange(
                at: location,
                flagsRawValue: flagsRawValue,
                timestamp: timestamp
            )
        case .leftMouseUp:
            if isWindowTabStripGesture {
                isWindowTabStripGesture = false
                hasStartedWindowTabGroupNativeDrag = false
                windowTabGroupDragTracker?.cancelNativeDrag()
                return
            }
            if hasStartedWindowTabGroupNativeDrag {
                windowTabGroupDragTracker?.endNativeDrag(at: location)
            } else {
                windowTabGroupDragTracker?.cancelNativeDrag()
            }
            hasStartedWindowTabGroupNativeDrag = false
            finishDrag(
                at: location,
                flagsRawValue: flagsRawValue,
                timestamp: timestamp
            )
        default:
            break
        }
    }

    static let eventCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let service = Unmanaged<WindowDragSnapService>
            .fromOpaque(userInfo)
            .takeUnretainedValue()
        let eventTimestamp = event.timestamp
        if MainActor.assumeIsolated({ service.prepareDragEscapeBoundary(type: type, timestamp: eventTimestamp) }) {
            return Unmanaged.passUnretained(event)
        }
        let startedAt = DispatchTime.now().uptimeNanoseconds
        defer { service.inputDiagnostics.recordCallback(.dragSnap, type: type, startedAt: startedAt) }
        let timestamp = WindowDragSnapService.continuousNow()
        let location = service.eventTapState.prepare(event, type: type)
        let eventWindowID = type == .leftMouseDown ? CGWindowID(exactly: event.getIntegerValueField(
            .mouseEventWindowUnderMousePointer
        )) : nil
        let undoSnapshot = type == .leftMouseDown ? MainActor.assumeIsolated {
            service.captureWindowGestureUndoSnapshot(windowID: eventWindowID, at: location)
        } : nil
        if type == .leftMouseDragged {
            // The tap source is attached to the main run loop. Moving the strip
            // here, before the queued main-actor hop, keeps it on the same
            // frame as the foreign window instead of one run-loop turn behind.
            // Without an active native stack drag this is a single nil check.
            MainActor.assumeIsolated {
                service.windowTabGroupDragTracker?.updateNativeDrag(to: location)
            }
        }
        if type == .flagsChanged,
           !service.eventTapState.inputSnapshot().isPointerGestureActive {
            return Unmanaged.passUnretained(event)
        }
        let flagsRawValue = event.flags.rawValue
        let shouldScheduleDrain = service.eventDeliveryQueue.enqueue(
            type: type,
            location: location,
            flagsRawValue: flagsRawValue,
            timestamp: timestamp,
            undoSnapshot: undoSnapshot
        )
        if shouldScheduleDrain {
            DispatchQueue.main.async { [weak service] in
                service?.drainEventDeliveryQueue()
            }
        }
        return Unmanaged.passUnretained(event)
    }

    private func drainEventDeliveryQueue() {
        while let sample = eventDeliveryQueue.dequeue() {
            handle(
                type: sample.type,
                location: sample.location,
                flagsRawValue: sample.flagsRawValue,
                timestamp: sample.timestamp,
                undoSnapshot: sample.undoSnapshot,
                shakeSnapshot: sample.shakeSnapshot
            )
        }
    }

    func cancelDragWithEscape() {
        guard dragStartLocation != nil || eventTapState.inputSnapshot().isPointerGestureActive else { return }
        // Run synchronously on the tap's main run loop, before a following
        // mouse-up can validate the old dwell or queued drags can reopen it.
        cancelInterruptedGesture()
    }

    private func cancelInterruptedGesture() {
        dragCompletionTask?.cancel()
        dragCompletionTask = nil
        interactiveHUDTargetPrewarmTask?.cancel()
        interactiveHUDTargetPrewarmTask = nil
        if isShakeHUDActive {
            WindowActionTargetPresentationRouter.shared.cancelInteractive()
        }
        dragStartLocation = nil
        dragDirectionTracker.reset()
        dragStartVisibleFrame = nil
        resetDragSnapActivation()
        pendingModifierTarget = nil
        pendingGestureTarget = nil
        pendingGestureUndoSnapshot = nil
        pendingDragTarget = nil
        shakeRecognizer.reset()
        isShakeHUDActive = false
        pendingGestureArmAttempted = false
        receivedGestureDrag = false
        resetWindowTabGroupMerge()
        cancelWindowTabGroupMergeSnapshot()
        overlayController.hide()
        windowTabGroupDragTracker?.cancelNativeDrag()
        isWindowTabStripGesture = false
        hasStartedWindowTabGroupNativeDrag = false
        eventTapState.reset()
        eventDeliveryQueue.reset()
    }
}
