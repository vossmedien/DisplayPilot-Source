import AppKit
import CoreGraphics

@MainActor
extension WindowTabGroupCoordinator {
    func handle(_ event: WindowTabGroupObservationEvent) {
        switch event {
        case .geometryChanged(
            let processIdentifier,
            let windowID,
            let observedWindow,
            let accessibilityFrame
        ):
            guard store.activeSelectionMatchesGeometryEvent(
                processIdentifier: processIdentifier,
                windowID: windowID,
                observedWindow: observedWindow
            ) else { return }
            guard nativeDragSession == nil else { return }
            scheduleGeometryTracking(
                windowID: windowID,
                accessibilityFrame: accessibilityFrame
            )
        case .focusChanged:
            scheduleRefresh(delay: .milliseconds(60))
        case .inventoryChanged:
            reconcileObservers()
            scheduleRefresh(
                delay: .milliseconds(100),
                synchronizesGroups: true
            )
        }
    }

    func scheduleRefresh(
        delay: Duration,
        synchronizesGroups: Bool = false
    ) {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            if synchronizesGroups { await store.synchronizeGroups() }
            guard !Task.isCancelled else { return }
            store.refreshActiveWindow()
            panelController.refresh()
            refreshTask = nil
        }
    }

    func scheduleGeometryTracking(
        windowID: CGWindowID?,
        accessibilityFrame: CGRect?
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now >= ignoresGeometryEventsUntil else { return }
        guard let trackedWindowID = windowID ?? store.presentation?.selectedWindowID
        else {
            panelController.refresh()
            return
        }
        let observedFrame = accessibilityFrame.map {
            WindowRecoveryService.appKitFrame(
                fromAccessibilityPosition: $0.origin,
                size: $0.size,
                geometries: WindowDragSnapScreenGeometry.current()
            )
        }
        guard let frame = observedFrame ?? WindowTabGroupWindowServerSnapshot.frame(
            windowID: trackedWindowID
        ) ?? store.presentation?.frame else {
            panelController.refresh()
            return
        }

        geometryEventSampleCount += 1
        if geometryTrackingStartedAt == nil || geometryTrackingWindowID != trackedWindowID {
            geometryTrackingStartedAt = now
            geometryTrackingWindowID = trackedWindowID
            geometryLastObservedFrame = frame
            geometryEventSampleCount = 1
            geometryPanelFrameUpdateCount = 0
            panelController.beginGeometryTracking(attachedTo: frame)
        } else {
            let frameChanged = geometryLastObservedFrame.map {
                !WindowRecoveryService.framesMatch($0, frame, tolerance: 0.5)
            } ?? true
            geometryLastObservedFrame = frame
            if frameChanged,
               panelController.previewGeometryTracking(attachedTo: frame) {
                geometryPanelFrameUpdateCount += 1
            }

            // Some applications emit duplicate AXMoved/AXResized events long
            // after their frame has settled. Re-arming the debounce for an
            // identical frame leaves the strip permanently transparent even
            // though the foreign window is stationary.
            if !frameChanged, geometryTrackingTask != nil { return }
        }

        // AX move/resize notifications already carry the compositor-bound
        // geometry. Debouncing only the final persistence avoids a 120 Hz
        // WindowServer polling loop on the main actor.
        geometryTrackingTask?.cancel()
        geometryTrackingTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: Self.geometrySettleDelay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled,
                  geometryTrackingWindowID == trackedWindowID
            else { return }
            finishGeometryTracking(windowID: trackedWindowID)
        }
    }

    func finishGeometryTracking(windowID: CGWindowID) {
        if let frame = WindowTabGroupWindowServerSnapshot.frame(windowID: windowID),
           panelController.previewGeometryTracking(attachedTo: frame) {
            geometryPanelFrameUpdateCount += 1
        }
        ignoresGeometryEventsUntil = CFAbsoluteTimeGetCurrent()
            + Self.settledWriteSuppressionInterval
        store.captureActiveFrameIfStable()
        panelController.endGeometryTracking()
        if let startedAt = geometryTrackingStartedAt {
            let performance = WindowTabGroupGeometryPerformance(
                durationMilliseconds: Int(
                    ((CFAbsoluteTimeGetCurrent() - startedAt) * 1_000).rounded()
                ),
                eventSampleCount: geometryEventSampleCount,
                panelFrameUpdateCount: geometryPanelFrameUpdateCount
            )
            lastGeometryPerformance = performance
            DisplayPilotLog.windows.info(
                "Window tab group geometry performance durationMs=\(performance.durationMilliseconds, privacy: .public) events=\(performance.eventSampleCount, privacy: .public) panelFrames=\(performance.panelFrameUpdateCount, privacy: .public)"
            )
        }
        geometryTrackingTask = nil
        resetGeometryTrackingState()
    }

    func resetGeometryTrackingState() {
        geometryTrackingStartedAt = nil
        geometryTrackingWindowID = nil
        geometryLastObservedFrame = nil
        geometryEventSampleCount = 0
        geometryPanelFrameUpdateCount = 0
    }
}

