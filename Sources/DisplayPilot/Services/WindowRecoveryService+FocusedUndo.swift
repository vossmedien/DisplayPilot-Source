import ApplicationServices
import Foundation

extension WindowRecoveryService {
    var canUndoFocusedWindowChange: Bool {
        focusedWindowRestorePoint != nil
    }

    func undoLastFocusedWindowChange() throws -> WindowUndoResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        guard let restorePoint = focusedWindowRestorePoint else {
            return WindowUndoResult(didRestore: false, missingWindow: false)
        }

        guard frame(of: restorePoint.window) != nil else {
            focusedWindowRestorePoint = nil
            return WindowUndoResult(didRestore: false, missingWindow: true)
        }

        let didRestore = apply(frame: restorePoint.originalFrame, to: restorePoint.window)
        if didRestore {
            focusedWindowRestorePoint = nil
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

        focusedWindowRestorePoint = WindowRestorePoint(
            window: window,
            originalFrame: originalFrame
        )
    }
}
