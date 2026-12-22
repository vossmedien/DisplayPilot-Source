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
            cancelInterruptedGesture() // Recovery belongs to this tap's worker.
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

    /// Runs on the tap's own thread. The event itself is only changed when the
    /// main actor answered in time; otherwise it passes unmodified.
    nonisolated func filterPointerEvent(type: CGEventType, event: CGEvent) {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        defer { inputDiagnostics.recordCallback(.dragSnap, type: type, startedAt: startedAt) }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            DispatchQueue.main.async { [weak self] in self?.cancelInterruptedGesture() }
            return
        }
        // Typing with modifiers must not reach the main actor between drags.
        if type == .flagsChanged, pointerRelay.isCaughtUp,
           !eventTapState.inputSnapshot().isPointerGestureActive { return }
        guard let copy = event.copy() else { return }
        let sample = WindowDragSnapPointerSample(type: type, event: copy, timestamp: Self.continuousNow())
        let isMouseDown = type == .leftMouseDown
        let finished = pointerRelay.deliver(
            budget: isMouseDown
                ? WindowDragSnapPointerRelay.mouseDownBudget
                : WindowDragSnapPointerRelay.followBudget,
            waitsWhileBehind: isMouseDown
        ) { [weak self] isLate in
            self?.processPointerSample(sample, isLate: isLate)
        }
        if finished, copy.location != event.location { event.location = copy.location }
    }

    func processPointerSample(_ sample: WindowDragSnapPointerSample, isLate: Bool = false) {
        let type = sample.type
        let event = sample.event
        if prepareDragEscapeBoundary(type: type, timestamp: event.timestamp) { return }
        // A late sample must neither pull the pointer back nor treat a window
        // that may already have moved as the baseline of this gesture.
        let location = eventTapState.prepare(
            event, type: type, timestamp: sample.timestamp, allowsCursorWarp: !isLate
        )
        let eventWindowID = type == .leftMouseDown ? CGWindowID(exactly: event.getIntegerValueField(
            .mouseEventWindowUnderMousePointer
        )) : nil
        let undoSnapshot = type == .leftMouseDown && !isLate
            ? captureWindowGestureUndoSnapshot(windowID: eventWindowID, at: location)
            : nil
        if type == .leftMouseDragged {
            // Moving the strip here, before the queued samples are handled,
            // keeps it on the same frame as the foreign window. Without an
            // active native stack drag this is a single nil check.
            windowTabGroupDragTracker?.updateNativeDrag(to: location)
        }
        if type == .flagsChanged,
           !eventTapState.inputSnapshot().isPointerGestureActive { return }
        let shouldScheduleDrain = eventDeliveryQueue.enqueue(
            type: type,
            location: location,
            flagsRawValue: event.flags.rawValue,
            timestamp: sample.timestamp,
            undoSnapshot: undoSnapshot
        )
        if shouldScheduleDrain {
            DispatchQueue.main.async { [weak self] in
                self?.drainEventDeliveryQueue()
            }
        }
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
