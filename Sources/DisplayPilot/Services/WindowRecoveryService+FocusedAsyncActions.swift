import AppKit
import ApplicationServices
import Foundation

extension WindowRecoveryService {
    /// Async variants are used by automations so a following action observes
    /// the settled AX geometry instead of racing the previous window change.
    func snapFocusedWindowAwaitingCompletion(
        _ action: WindowSnapAction
    ) async throws -> WindowSnapResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }
        guard let window = focusedWindow(),
              let currentFrame = frame(of: window),
              let targetFrame = Self.snapFrame(
                  for: action,
                  currentFrame: currentFrame,
                  screens: NSScreen.screens,
                  snapSpacing: settingsStore.settings.windowManagement.effectiveSnapSpacing
              )
        else {
            return WindowSnapResult(action: action, didMove: false)
        }

        let didMove = await applyFocusedFrame(targetFrame, to: window)
        recordFocusedWindowChange(
            window: window,
            originalFrame: currentFrame,
            didMove: didMove
        )
        return WindowSnapResult(action: action, didMove: didMove)
    }

    func moveFocusedWindowAwaitingCompletion(
        toDisplayID displayID: String
    ) async throws -> WindowMoveResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }
        guard let window = focusedWindow(),
              let currentFrame = frame(of: window),
              let currentScreen = Self.bestScreen(for: currentFrame),
              let targetScreen = Self.screen(matching: displayID)
        else {
            return WindowMoveResult(displayID: displayID, didMove: false)
        }

        let targetFrame = Self.moveFrame(
            currentFrame: currentFrame,
            fromVisibleFrame: currentScreen.visibleFrame,
            toVisibleFrame: targetScreen.visibleFrame
        )
        let didMove = await applyFocusedFrame(targetFrame, to: window)
        recordFocusedWindowChange(
            window: window,
            originalFrame: currentFrame,
            didMove: didMove
        )
        return WindowMoveResult(displayID: displayID, didMove: didMove)
    }

    func applyFocusedWindowSnapPresetAwaitingCompletion(
        _ preset: WindowSnapPreset
    ) async throws -> WindowSnapPresetResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }
        let preset = preset.normalized()
        guard let window = focusedWindow(),
              let currentFrame = frame(of: window),
              let screen = Self.bestScreen(for: currentFrame)
        else {
            return WindowSnapPresetResult(preset: preset, didApply: false)
        }

        let targetFrame = Self.denormalizedFrame(preset.normalizedFrame, in: screen.visibleFrame)
        let didApply = await applyFocusedFrame(targetFrame, to: window)
        recordFocusedWindowChange(
            window: window,
            originalFrame: currentFrame,
            didMove: didApply
        )
        return WindowSnapPresetResult(preset: preset, didApply: didApply)
    }

    func undoLastFocusedWindowChangeAwaitingCompletion() async throws -> WindowUndoResult {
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

        let didRestore = await applyFocusedFrame(
            restorePoint.originalFrame,
            to: restorePoint.window
        )
        if didRestore {
            focusedWindowRestorePoints.removeAll { $0.id == restorePoint.id }
        }
        return WindowUndoResult(didRestore: didRestore, missingWindow: false)
    }
}
