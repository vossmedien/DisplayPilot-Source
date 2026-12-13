import AppKit
import CoreGraphics

@MainActor
extension WindowDragSnapService {
    func captureWindowGestureUndoSnapshot(
        windowID eventWindowID: CGWindowID?,
        at location: CGPoint
    ) -> WindowGestureUndoSnapshot? {
        guard settings.isWindowShakeEnabled,
              windowTabGroupDragTracker?.ownsInteractiveSurface(at: location) != true
        else { return nil }

        if let eventWindowID, eventWindowID > 0,
           let target = windowTabGroupDragTracker?.nativeDragTarget(at: location, receivingWindowID: eventWindowID) {
            return WindowGestureUndoSnapshot(target: target)
        }

        // This must finish before the native mouse-down is forwarded. One
        // compositor read is the ceiling; prefer the event's single window.
        // AX and all later inventory/merge work remain outside the callback.
        let snapshot = WindowDragMergeSnapshot.capture(
            geometries: WindowDragSnapScreenGeometry.current(),
            excludingProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
            includingWindowID: eventWindowID.flatMap { $0 > 0 ? $0 : nil }
        )
        if let entry = snapshot.titleBarEntry(at: location, titleBarHeight: 56),
           let target = windowTabGroupDragTracker?.nativeDragTarget(at: location, receivingWindowID: entry.windowID) {
            return WindowGestureUndoSnapshot(target: target)
        }
        return snapshot.titleBarTarget(at: location).map { WindowGestureUndoSnapshot(target: $0) }
    }
}
