import CoreGraphics
import Foundation

final class WindowDragSnapEscapeState: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var mouseDownTimestamp: CGEventTimestamp = 0
    private var escapeTimestamp: CGEventTimestamp?

    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel(at timestamp: CGEventTimestamp?) {
        lock.withLock {
            guard let timestamp else { cancelled = true; return }
            escapeTimestamp = max(escapeTimestamp ?? timestamp, timestamp)
            if timestamp >= mouseDownTimestamp { cancelled = true }
        }
    }

    func begin(at timestamp: CGEventTimestamp) -> Bool {
        lock.withLock {
            let previousWasCancelled = cancelled
            mouseDownTimestamp = timestamp
            cancelled = escapeTimestamp.map { $0 >= timestamp } ?? false
            return previousWasCancelled
        }
    }

    func reset() {
        lock.withLock { cancelled = false; mouseDownTimestamp = 0; escapeTimestamp = nil }
    }
}

@MainActor
extension WindowDragSnapService {
    func startDragEscapeMonitoring() -> Bool {
        guard escapeEventWorker == nil else { return true }
        // The existing worker's active head tap preserves the OS event order
        // before pointer release reaches our tail tap. Its keyboard callback
        // only sets a flag and queues cleanup; it never waits for MainActor.
        let worker = InputEventTapWorker(
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            diagnostics: inputDiagnostics,
            kind: .dragSnap
        ) { [weak self] type, event in
            self?.observeDragEscape(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }
        guard worker.start() else { return false }
        escapeEventWorker = worker
        return true
    }

    func stopDragEscapeMonitoring() {
        escapeEventWorker?.stop()
        escapeEventWorker = nil
        dragEscapeState.reset()
    }

    nonisolated func observeDragEscape(type: CGEventType, event: CGEvent) {
        guard type == .tapDisabledByTimeout || type == .tapDisabledByUserInput ||
                (type == .keyDown && event.getIntegerValueField(.keyboardEventKeycode) == 53) else { return }
        dragEscapeState.cancel(at: type == .keyDown ? event.timestamp : nil)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.dragEscapeState.isCancelled else { return }
            self.cancelDragWithEscape()
        }
        // No suppression, mutation, retained keyboard sample or diagnostics.
    }

    /// Returns true when this pointer sample belongs to the cancelled drag.
    func prepareDragEscapeBoundary(type: CGEventType, timestamp: CGEventTimestamp) -> Bool {
        if type == .leftMouseDown {
            // An Escape received while down was waiting on MainActor belongs
            // to this drag; a delayed Escape older than down belongs to the last.
            if dragEscapeState.begin(at: timestamp) { cancelDragWithEscape() }
            return dragEscapeState.isCancelled
        }
        guard dragEscapeState.isCancelled else { return false }
        cancelDragWithEscape()
        // Disable notifications must still reach the pointer tap's recovery.
        return type == .leftMouseDragged || type == .leftMouseUp || type == .flagsChanged
    }

    func cancelDragWithEscape() {
        guard dragStartLocation != nil || eventTapState.inputSnapshot().isPointerGestureActive else { return }
        // Run synchronously on the tap's main run loop, before a following
        // mouse-up can validate the old dwell or queued drags can reopen it.
        cancelInterruptedGesture()
    }

    func cancelInterruptedGesture() {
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
