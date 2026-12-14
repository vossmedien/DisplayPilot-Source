import AppKit
import ApplicationServices
import Foundation

extension WindowRecoveryService {
    func revalidatedTarget(_ target: WindowActionTarget) -> WindowActionTarget? {
        WindowTargetResolver.revalidate(target)?.target
    }

    func revalidatedStableTarget(_ target: WindowActionTarget) -> WindowActionTarget? {
        WindowTargetResolver.revalidateStableIdentity(target)?.target
    }

    func windowFrame(for target: WindowActionTarget) -> CGRect? {
        WindowTargetResolver.revalidate(target).flatMap { frame(of: $0.window) }
    }

    func snapWindow(
        _ target: WindowActionTarget,
        action: WindowSnapAction,
        undoFrame: CGRect? = nil
    ) async throws -> WindowSnapResult {
        let resolved = try resolveActionTarget(target, prompt: true)
        guard let currentFrame = frame(of: resolved.window),
              let targetFrame = Self.snapFrame(
                  for: action,
                  currentFrame: currentFrame,
                  screens: NSScreen.screens,
                  snapSpacing: settingsStore.settings.windowManagement.effectiveSnapSpacing
              )
        else { return WindowSnapResult(action: action, didMove: false) }

        let didMove = await applyStable(frame: targetFrame, to: resolved.window)
        recordTargetWindowChange(
            resolved,
            originalFrame: undoFrame ?? currentFrame,
            didMove: didMove
        )
        return WindowSnapResult(action: action, didMove: didMove)
    }

    func moveWindow(
        _ target: WindowActionTarget,
        toDisplayID displayID: String
    ) async throws -> WindowMoveResult {
        let resolved = try resolveActionTarget(target, prompt: true)
        guard let currentFrame = frame(of: resolved.window),
              let currentScreen = Self.bestScreen(for: currentFrame),
              let targetScreen = Self.screen(matching: displayID)
        else { return WindowMoveResult(displayID: displayID, didMove: false) }

        let targetFrame = Self.moveFrame(
            currentFrame: currentFrame,
            fromVisibleFrame: currentScreen.visibleFrame,
            toVisibleFrame: targetScreen.visibleFrame
        )
        let didMove = await applyStable(frame: targetFrame, to: resolved.window)
        recordTargetWindowChange(
            resolved,
            originalFrame: currentFrame,
            didMove: didMove
        )
        return WindowMoveResult(displayID: displayID, didMove: didMove)
    }

    func windowSpaceTargets(for target: WindowActionTarget) -> [WindowSpaceTransferItem] {
        guard isAccessibilityTrusted(prompt: false),
              let resolved = WindowTargetResolver.revalidate(target)
        else { return [] }

        return windowSpaceTargets(for: resolved)
    }

    func windowSpaceTargets(
        for resolved: ResolvedWindowActionTarget
    ) -> [WindowSpaceTransferItem] {
        guard windowSpaceController.isAvailable,
              let windowID = windowSpaceController.windowID(for: resolved.window)
        else { return [] }

        return windowSpaceTargets(forWindowID: windowID)
    }

    func windowSpaceTargets(forWindowID windowID: CGWindowID) -> [WindowSpaceTransferItem] {
        guard windowSpaceController.isAvailable, windowID > 0 else { return [] }

        let currentReference = windowSpaceController.spaceReference(for: windowID)
        return windowSpaceController.availableSpaces().map { reference in
            WindowSpaceTransferItem(
                reference: reference,
                title: reference.displayName,
                isSelected: Self.sameTargetSpace(reference, currentReference)
            )
        }
    }

    func moveWindow(
        _ target: WindowActionTarget,
        toSpace reference: WindowSpaceReference
    ) throws -> WindowSpaceMoveResult {
        let resolved = try resolveActionTarget(target, prompt: true)
        guard let windowID = windowSpaceController.windowID(for: resolved.window) else {
            return WindowSpaceMoveResult(reference: reference, outcome: .failed)
        }
        return WindowSpaceMoveResult(
            reference: reference,
            outcome: windowSpaceController.restore(windowID: windowID, to: reference)
        )
    }

    func captureSnapPreset(
        for target: WindowActionTarget,
        named name: String
    ) throws -> WindowSnapPreset? {
        let resolved = try resolveActionTarget(target, prompt: true)
        guard let currentFrame = frame(of: resolved.window),
              let screen = Self.bestScreen(for: currentFrame)
        else { return nil }
        return WindowSnapPreset(
            name: name,
            normalizedFrame: Self.normalizedFrame(currentFrame, in: screen.visibleFrame)
        ).normalized()
    }

    func applySnapPreset(
        _ preset: WindowSnapPreset,
        to target: WindowActionTarget
    ) async throws -> WindowSnapPresetResult {
        let resolved = try resolveActionTarget(target, prompt: true)
        let preset = preset.normalized()
        guard let currentFrame = frame(of: resolved.window),
              let screen = Self.bestScreen(for: currentFrame)
        else { return WindowSnapPresetResult(preset: preset, didApply: false) }

        let targetFrame = Self.denormalizedFrame(preset.normalizedFrame, in: screen.visibleFrame)
        let didMove = await applyStable(frame: targetFrame, to: resolved.window)
        recordTargetWindowChange(
            resolved,
            originalFrame: currentFrame,
            didMove: didMove
        )
        return WindowSnapPresetResult(preset: preset, didApply: didMove)
    }

    func setWindow(
        _ target: WindowActionTarget,
        minimized: Bool
    ) throws -> Bool {
        let resolved = try resolveActionTarget(target, prompt: true)
        return AXWindowHelpers.setBool(
            minimized,
            element: resolved.window,
            attribute: kAXMinimizedAttribute
        )
    }

    func setWindow(
        _ target: WindowActionTarget,
        fullscreen: Bool
    ) throws -> Bool {
        let resolved = try resolveActionTarget(target, prompt: true)
        return AXWindowHelpers.setBool(
            fullscreen,
            element: resolved.window,
            attribute: "AXFullScreen"
        )
    }

    func canUndoWindowChange(for target: WindowActionTarget) -> Bool {
        guard let resolved = WindowTargetResolver.revalidate(target) else { return false }
        return lastRestorePoint(for: resolved) != nil
    }

    private func lastRestorePoint(for resolved: ResolvedWindowActionTarget) -> WindowRestorePoint? {
        focusedWindowRestorePoints.last { point in
            // A focused command and an explicit HUD target may refer to the same AX object.
            guard let stored = point.target else { return CFEqual(point.window, resolved.window) }
            return stored.windowID == resolved.target.windowID &&
                stored.processIdentifier == resolved.target.processIdentifier &&
                stored.processGeneration == resolved.target.processGeneration
        }
    }

    func undoLastWindowChange(for target: WindowActionTarget) async throws -> WindowUndoResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }
        guard let resolved = WindowTargetResolver.revalidate(target) else {
            return WindowUndoResult(didRestore: false, missingWindow: true)
        }
        guard let restorePoint = lastRestorePoint(for: resolved) else {
            return WindowUndoResult(didRestore: false, missingWindow: false)
        }

        let didRestore = await applyStable(frame: restorePoint.originalFrame, to: resolved.window)
        if didRestore { focusedWindowRestorePoints.removeAll { $0.id == restorePoint.id } }
        return WindowUndoResult(didRestore: didRestore, missingWindow: false)
    }

    private func resolveActionTarget(
        _ target: WindowActionTarget,
        prompt: Bool
    ) throws -> ResolvedWindowActionTarget {
        guard isAccessibilityTrusted(prompt: prompt) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }
        guard let resolved = WindowTargetResolver.revalidate(target) else {
            throw WindowRecoveryError.targetIdentityChanged
        }
        return resolved
    }

    private func recordTargetWindowChange(
        _ resolved: ResolvedWindowActionTarget,
        originalFrame: CGRect,
        didMove: Bool
    ) {
        guard didMove else { return }
        appendFocusedWindowRestorePoint(WindowRestorePoint(
            window: resolved.window,
            originalFrame: originalFrame,
            target: resolved.target
        ))
    }

    private static func sameTargetSpace(
        _ lhs: WindowSpaceReference,
        _ rhs: WindowSpaceReference?
    ) -> Bool {
        guard let rhs, !lhs.isOnAllSpaces, !rhs.isOnAllSpaces else { return false }
        if let lhsID = lhs.managedSpaceID, let rhsID = rhs.managedSpaceID {
            return lhsID == rhsID
        }
        return lhs.stableIdentifier == rhs.stableIdentifier
    }
}
