import ApplicationServices
import Foundation

extension WindowRecoveryService {
    var canUndoFocusedWindowChange: Bool {
        !focusedWindowRestorePoints.isEmpty
    }

    func undoLastFocusedWindowChange() throws -> WindowUndoResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        guard let restorePoint = focusedWindowRestorePoints.last else {
            return WindowUndoResult(didRestore: false, missingWindow: false)
        }

        guard frame(of: restorePoint.window) != nil else {
            focusedWindowRestorePoints.removeLast()
            return WindowUndoResult(didRestore: false, missingWindow: true)
        }

        let didRestore = apply(frame: restorePoint.originalFrame, to: restorePoint.window)
        if didRestore {
            focusedWindowRestorePoints.removeLast()
        }
        return WindowUndoResult(didRestore: didRestore, missingWindow: false)
    }

    func recordFocusedWindowChange(
        window: AXUIElement,
        originalFrame: CGRect,
        didMove: Bool
    ) {
        guard didMove else {
            return
        }

        appendFocusedWindowRestorePoint(WindowRestorePoint(
            window: window,
            originalFrame: originalFrame
        ))
    }

    func appendFocusedWindowRestorePoint(_ restorePoint: WindowRestorePoint) {
        focusedWindowRestorePoints.append(restorePoint)
        if focusedWindowRestorePoints.count > Self.maximumFocusedWindowRestorePoints {
            focusedWindowRestorePoints.removeFirst(
                focusedWindowRestorePoints.count - Self.maximumFocusedWindowRestorePoints
            )
        }
    }
}
