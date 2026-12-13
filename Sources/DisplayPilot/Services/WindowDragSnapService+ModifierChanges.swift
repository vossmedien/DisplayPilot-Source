import AppKit
import Foundation

@MainActor
extension WindowDragSnapService {
    func handleWindowTabGroupModifierChange(
        at location: CGPoint,
        flagsRawValue: UInt64,
        timestamp: TimeInterval
    ) {
        guard dragStartLocation != nil,
              !isWindowTabStripGesture,
              !isShakeHUDActive
        else { return }

        if updateWindowTabGroupMergeCandidate(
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
}
