import CoreGraphics

enum WindowTargetResolver {
    /// Chromium/Electron can acknowledge the application connection before its
    /// window attributes are ready. Keep the interaction bounded, but use the
    /// same tolerance as the geometry writer so target resolution does not fail
    /// earlier than the action it protects.
    nonisolated static var interactionMessagingTimeout: Float { 0.2 }

    nonisolated static func resolve(
        point: CGPoint,
        candidates: [WindowTargetCandidate]
    ) -> WindowActionTarget? {
        let eligibleCandidates = candidates.filter {
            $0.isStandardWindow &&
                !$0.isDisplayPilotOverlay &&
                $0.target.frameFingerprint.contains(point)
        }
        guard let topmostWindow = eligibleCandidates.min(by: {
            $0.stackingIndex < $1.stackingIndex
        }) else { return nil }

        return topmostWindow.isTitleBarHit ? topmostWindow.target : nil
    }

    nonisolated static func identitiesMatch(
        original: WindowActionTarget,
        refreshed: WindowActionTarget
    ) -> Bool {
        guard stableIdentityMatches(original: original, refreshed: refreshed) else { return false }

        // Window titles are mutable content, not identity. Browsers, editors and
        // document apps can change them between pointer-down and action dispatch.
        // Keep the live CG window number, process generation and geometry as the
        // fail-closed identity boundary instead.
        return WindowRecoveryService.framesMatch(
            original.frameFingerprint,
            refreshed.frameFingerprint,
            tolerance: 24
        )
    }

    nonisolated static func identitiesMatchAfterDrag(
        original: WindowActionTarget,
        refreshed: WindowActionTarget,
        pointerDelta: CGVector
    ) -> Bool {
        guard stableIdentityMatches(original: original, refreshed: refreshed) else { return false }

        // A title-bar drag deliberately changes the origin, so comparing against the
        // mouse-down frame rejects the very gesture we are trying to validate. Bind the
        // expected live frame to the pointer displacement instead. Size, process
        // generation and the live window number still have to match. The title may
        // legitimately change while the gesture is in progress.
        let expectedFrame = original.frameFingerprint.offsetBy(
            dx: pointerDelta.dx,
            dy: pointerDelta.dy
        )
        return WindowRecoveryService.framesMatch(
            expectedFrame,
            refreshed.frameFingerprint,
            tolerance: 36
        )
    }

    nonisolated static func stableIdentityMatches(
        original: WindowActionTarget,
        refreshed: WindowActionTarget
    ) -> Bool {
        original.windowID == refreshed.windowID &&
            original.processIdentifier == refreshed.processIdentifier &&
            original.bundleIdentifier == refreshed.bundleIdentifier &&
            original.processGeneration == refreshed.processGeneration
    }
}
