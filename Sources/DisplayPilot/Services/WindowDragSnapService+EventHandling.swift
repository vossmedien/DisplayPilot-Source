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
            // A new grab always wins over a delayed completion from the prior
            // gesture. This is important when a user immediately corrects a
            // snap or starts dragging another window.
            if dragCompletionTask != nil {
                DiagnosticsEventStore.shared.recordActivity(.interrupted)
            }
            dragCompletionTask?.cancel()
            dragCompletionTask = nil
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
            if pendingGestureArmAttempted {
                receivedGestureDrag = true
                if let shakeSnapshot {
                    shakeRecognizer = shakeSnapshot
                } else {
                    shakeRecognizer.record(point: location, timestamp: timestamp)
                }
            }
            guard moveConfirmed else {
                checkWindowMovement(at: location)
                return
            }
            handleMovingWindow(at: location, flagsRawValue: flagsRawValue, timestamp: timestamp)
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

    func handleMovingWindow(at location: CGPoint, flagsRawValue: UInt64, timestamp: TimeInterval) {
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
        if shakeRecognizer.didRecognize, pendingGestureTarget != nil, !isShakeHUDActive {
            beginInteractiveShake(at: location, timestamp: timestamp)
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
        let location = service.eventTapState.prepare(event, type: type, timestamp: timestamp)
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
}
