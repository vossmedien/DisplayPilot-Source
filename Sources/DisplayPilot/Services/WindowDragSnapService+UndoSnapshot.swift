import AppKit
import CoreGraphics

@MainActor
extension WindowDragSnapService {
    func captureWindowGestureUndoSnapshot(
        windowID eventWindowID: CGWindowID?,
        at location: CGPoint
    ) -> WindowGestureUndoSnapshot? {
        guard settings.isWindowShakeEnabled || settings.isDragToEdgeSnapEnabled || settings.isWindowTabGroupsEnabled,
              windowTabGroupDragTracker?.ownsInteractiveSurface(at: location) != true
        else { return nil }

        // This must finish before the native mouse-down is forwarded. One
        // compositor read is the ceiling; prefer the event's single window.
        // AX and all later inventory/merge work remain outside the callback.
        let snapshot = WindowDragMergeSnapshot.capture(
            geometries: WindowDragSnapScreenGeometry.current(),
            excludingProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
            includingWindowID: eventWindowID.flatMap { $0 > 0 ? $0 : nil }
        )
        // A group can still identify a cached target when the compositor
        // misses, but never use a previous gesture's position as the baseline.
        if let entry = snapshot.titleBarEntry(at: location, titleBarHeight: .infinity),
           let live = snapshot.target(for: entry) {
            return WindowGestureUndoSnapshot(target: live)
        }
        guard let eventWindowID, eventWindowID > 0,
              let cached = windowTabGroupDragTracker?.nativeDragTarget(
                  at: location, receivingWindowID: eventWindowID
              ) else { return nil }
        return WindowGestureUndoSnapshot(target: cached, hasLiveFrame: false)
    }

    func titleBarSource(at point: CGPoint) -> WindowActionTarget? {
        guard let source = moveSource else { return nil }
        let distance = source.frameFingerprint.maxY - point.y
        if (0...48).contains(distance) { return source }
        guard (48...56).contains(distance),
              let group = windowTabGroupDragTracker?.nativeDragTarget(
                  at: point, receivingWindowID: source.windowID
              ), WindowTargetResolver.stableIdentityMatches(original: source, refreshed: group)
        else { return nil }
        return source
    }

    static func sameWindowSize(_ original: WindowActionTarget, _ live: WindowActionTarget) -> Bool {
        let start = original.frameFingerprint
        let now = live.frameFingerprint
        return abs(start.width - now.width) <= 1 && abs(start.height - now.height) <= 1
    }

    static func followsPointer(
        source: WindowActionTarget, live: WindowActionTarget, from start: CGPoint, to point: CGPoint
    ) -> Bool {
        guard WindowTargetResolver.stableIdentityMatches(original: source, refreshed: live),
              sameWindowSize(source, live) else { return false }
        let dx = live.frameFingerprint.minX - source.frameFingerprint.minX
        let dy = live.frameFingerprint.minY - source.frameFingerprint.minY
        let px = point.x - start.x
        let py = point.y - start.y
        // Allow compositor lag and an axis pinned by the menu bar, but require
        // real translation in the direction of this drag, never just a resize.
        let distance = hypot(dx, dy)
        return distance >= 4 && distance <= hypot(px, py) + 12 &&
            dx * px + dy * py >= distance * distance * 0.5
    }

    func checkWindowMovement(at point: CGPoint) {
        guard let start = dragStartLocation, let source = moveSource,
              movementRetry == nil, shouldProbe(from: start, to: point) else { return }
        let startedAt = mouseDownTime
        let geometries = WindowDragSnapScreenGeometry.current()
        movementRetry = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer { if !Task.isCancelled { movementRetry = nil } }
            while !Task.isCancelled {
                // A trailing probe always reads the latest sample. The final
                // pointer move may have arrived while the compositor was busy.
                if movementChecks > 0 { try? await Task.sleep(for: .milliseconds(50)) }
                let input = eventTapState.inputSnapshot(startedAt: startedAt)
                guard !Task.isCancelled, input.isPointerGestureActive,
                      let location = input.location, shouldProbe(from: start, to: location) else { return }
                movementChecks += 1
                guard let snapshot = await movementExecutor.capture(
                    geometries: geometries,
                    excludingProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
                    includingWindowID: source.windowID
                ), !Task.isCancelled, mouseDownTime == startedAt else { return }

                let latest = eventTapState.inputSnapshot(startedAt: startedAt)
                guard latest.isPointerGestureActive, let current = latest.location else { return }
                if let entry = snapshot.entries.first, entry.windowLayer == 0,
                   let live = snapshot.target(for: entry),
                   Self.followsPointer(source: source, live: live, from: start, to: current) {
                    moveConfirmed = true
                    eventTapState.confirmWindowMove(startedAt: startedAt)
                    handleMovingWindow(at: current, flagsRawValue: latest.flagsRawValue,
                                       timestamp: Self.continuousNow())
                    return
                }
                if movementChecks >= 4 { return }
            }
        }
    }

    private func shouldProbe(from start: CGPoint, to point: CGPoint) -> Bool {
        let travel = hypot(point.x - start.x, point.y - start.y)
        // Keep two checks for a slow start, bound the cost of long game drags.
        return travel >= 4 && movementChecks < (travel < Self.minimumMergeDragDistance ? 2 : 4)
    }
}
