import AppKit
import CoreGraphics

@MainActor
extension WindowTabGroupCoordinator {
    func ownsInteractiveSurface(at pointerLocation: CGPoint) -> Bool {
        panelController.containsInteractiveSurface(at: pointerLocation)
            || passivePanels.containsInteractiveSurface(at: pointerLocation)
    }

    func nativeDragTarget(at pointerLocation: CGPoint, receivingWindowID: CGWindowID?) -> WindowActionTarget? {
        // A tap caller supplies its receiving window ID; only callers outside
        // the callback may fall back to the WindowServer hit test.
        guard let presentation = store.presentation,
              let target = presentation.selectedTarget,
              presentation.frame.contains(pointerLocation),
              (0...56).contains(presentation.frame.maxY - pointerLocation.y),
              (receivingWindowID ?? WindowTabGroupWindowServerSnapshot.frontmostForeignWindowNumber(
                  at: pointerLocation
              )) == target.windowID
        else { return nil }
        return target
    }

    /// The visible strip is the stack's own drop zone: releasing a dragged
    /// window on it joins the stack exactly like a drop on the title bar.
    func mergeDestination(at pointerLocation: CGPoint) -> WindowActionTarget? {
        if store.presentation != nil,
           panelController.containsInteractiveSurface(at: pointerLocation) {
            return store.presentation?.selectedTarget
        }
        return passivePanels.mergeDestination(at: pointerLocation)
    }

    func beginNativeDrag(of target: WindowActionTarget, at pointerLocation: CGPoint) {
        nativeDragSettleTask?.cancel()
        nativeDragSettleTask = nil
        guard store.activeSelectionMatches(target),
              store.presentation != nil
        else {
            cancelNativeDrag()
            return
        }

        geometryTrackingTask?.cancel()
        geometryTrackingTask = nil
        if geometryTrackingStartedAt != nil {
            panelController.endGeometryTracking()
        }
        resetGeometryTrackingState()
        nativeDragSession = NativeDragSession(
            windowID: target.windowID,
            initialPointerLocation: pointerLocation,
            initialWindowFrame: target.frameFingerprint,
            startedAt: CFAbsoluteTimeGetCurrent(),
            previewWindowFrame: target.frameFingerprint,
            inputSampleCount: 0,
            panelFrameUpdateCount: 0
        )
        ignoresGeometryEventsUntil = .greatestFiniteMagnitude
        panelController.beginNativeDrag(attachedTo: target.frameFingerprint)
    }

    func updateNativeDrag(to pointerLocation: CGPoint) {
        // The global mouse tap observes every drag on the Mac. Do no allocation
        // or task scheduling unless the dragged window is the active group
        // member. This keeps ordinary, ungrouped window movement untouched.
        guard var session = nativeDragSession else { return }
        session.inputSampleCount += 1
        nativeDragSession = session
        applyNativeDragPreview(to: pointerLocation)
    }

    func applyNativeDragPreview(to pointerLocation: CGPoint) {
        guard var session = nativeDragSession else { return }
        // A native title-bar drag is pointer-locked. Projecting from the
        // mouse-down frame keeps the panel on the same event cadence without
        // synchronously asking WindowServer for every 8 ms sample.
        let proposedFrame = session.initialWindowFrame.offsetBy(
            dx: pointerLocation.x - session.initialPointerLocation.x,
            dy: pointerLocation.y - session.initialPointerLocation.y
        )
        session.previewWindowFrame = proposedFrame
        if panelController.previewNativeDrag(attachedTo: proposedFrame) {
            session.panelFrameUpdateCount += 1
        }
        nativeDragSession = session
    }

    func endNativeDrag(at pointerLocation: CGPoint) {
        guard nativeDragSession != nil else { return }
        applyNativeDragPreview(to: pointerLocation)
        let settledWindowID = nativeDragSession?.windowID
        if let session = nativeDragSession {
            let performance = WindowTabGroupDragPerformance(
                durationMilliseconds: Int(
                    ((CFAbsoluteTimeGetCurrent() - session.startedAt) * 1_000).rounded()
                ),
                inputSampleCount: session.inputSampleCount,
                panelFrameUpdateCount: session.panelFrameUpdateCount
            )
            lastNativeDragPerformance = performance
            DisplayPilotLog.windows.info(
                "Window tab group drag performance durationMs=\(performance.durationMilliseconds, privacy: .public) inputSamples=\(performance.inputSampleCount, privacy: .public) panelFrames=\(performance.panelFrameUpdateCount, privacy: .public)"
            )
        }
        nativeDragSession = nil
        ignoresGeometryEventsUntil = CFAbsoluteTimeGetCurrent()
            + Self.settledWriteSuppressionInterval

        nativeDragSettleTask?.cancel()
        nativeDragSettleTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: Self.nativeDragSettleDelay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            if let settledWindowID,
               let settledFrame = WindowTabGroupWindowServerSnapshot.frame(
                   windowID: settledWindowID
               ) {
                _ = panelController.previewNativeDrag(attachedTo: settledFrame)
            }
            store.captureActiveFrameIfStable()
            panelController.endNativeDrag()
            nativeDragSettleTask = nil
        }
    }

    func cancelNativeDrag() {
        nativeDragSettleTask?.cancel()
        nativeDragSettleTask = nil
        nativeDragSession = nil
        ignoresGeometryEventsUntil = 0
        panelController.endNativeDrag()
    }
}
