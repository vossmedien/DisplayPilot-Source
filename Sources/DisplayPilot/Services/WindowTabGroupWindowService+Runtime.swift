import AppKit
import ApplicationServices
import Foundation

@MainActor
extension NativeWindowTabGroupWindowService {
    func runningProcessIdentifiers(for bundleIdentifiers: Set<String>) -> Set<pid_t> {
        Set(NSWorkspace.shared.runningApplications.compactMap { application in
            guard let bundleID = WindowTargetResolver.normalized(application.bundleIdentifier),
                  bundleIdentifiers.contains(bundleID) else { return nil }
            return application.processIdentifier
        })
    }

    func resolvedFrame(_ placement: WindowTabGroupPlacement, fallback: CGRect) -> CGRect? {
        let screen = placement.displayID.flatMap { WindowRecoveryService.screen(matching: $0) }
            ?? WindowRecoveryService.bestScreen(for: fallback)
            ?? NSScreen.main
        return screen.map {
            WindowRecoveryService.denormalizedFrame(placement.normalizedFrame, in: $0.visibleFrame)
        }
    }

    func runtimeWindowForSelection(
        _ member: WindowTabGroupMember
    ) -> WindowTabGroupLiveWindow? {
        if let cached = liveWindowByMemberID[member.id],
           let identity = runtimeIdentityByMemberID[member.id],
           identity.matches(cached.target),
           let application = NSRunningApplication(
               processIdentifier: cached.target.processIdentifier
           ),
           WindowTargetResolver.normalized(application.bundleIdentifier) == member.bundleIdentifier {
            let descriptor = WindowSwitcherProcessDescriptor(
                processIdentifier: application.processIdentifier,
                bundleIdentifier: application.bundleIdentifier,
                launchDate: application.launchDate
            )
            if WindowSwitcherProcessGenerationRegistry.shared.matches(
                descriptor: descriptor,
                generation: cached.target.processGeneration
            ) {
                return cached
            }
        }
        return resolve(member)
    }

    func placementForFrame(
        _ frame: CGRect,
        preserving spaceReference: WindowSpaceReference?
    ) -> WindowTabGroupPlacement? {
        guard let screen = WindowRecoveryService.bestScreen(for: frame) else { return nil }
        return WindowTabGroupPlacement(
            normalizedFrame: WindowRecoveryService.normalizedFrame(
                frame,
                in: screen.visibleFrame
            ),
            displayID: screen.displayPersistentID,
            spaceReference: spaceReference
        ).normalized()
    }

    struct WindowState {
        let member: WindowTabGroupMember
        let live: WindowTabGroupLiveWindow
        let wasMinimized: Bool
        let originalFrame: CGRect
        let originalSpace: WindowSpaceReference?
    }

    func minimizedState(of window: AXUIElement) -> Bool? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window,
            kAXMinimizedAttribute as CFString,
            &raw
        ) == .success else { return nil }
        return raw as? Bool
    }

    /// Focus convergence must happen after the initiating DisplayPilot overlay has
    /// returned from its action and can close. Otherwise an active command palette
    /// can prevent Chromium from becoming frontmost and deadlock the transaction.
    func scheduleFocus(
        _ live: WindowTabGroupLiveWindow,
        application: NSRunningApplication,
        stackWindows: [WindowTabGroupLiveWindow]
    ) {
        let identity = WindowTabGroupRuntimeIdentity(live.target)
        let request = WindowTabGroupFocusRequest(
            selectedWindow: live.window,
            selectedWindowID: live.target.windowID,
            processIdentifier: application.processIdentifier,
            stackWindowIDs: Set(stackWindows.map { $0.target.windowID })
        )
        let cancellation = transactionCancellationRegistry.makeCancellation()
        focusGeneration &+= 1
        let scheduledGeneration = focusGeneration
        focusTask?.cancel()
        focusTask = nil

        // Start on the next AppKit turn. The store can commit its selection
        // intent before workspace activation notifications arrive, and the
        // originating HUD/menu has time to close without an arbitrary sleep.
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  focusGeneration == scheduledGeneration,
                  !cancellation.isCancelled,
                  !application.isTerminated
            else { return }
            focusTask = Task { @MainActor [weak self] in
                guard let self,
                      focusGeneration == scheduledGeneration,
                      !Task.isCancelled,
                      !cancellation.isCancelled,
                      !application.isTerminated
                else { return }
                application.unhide()
                _ = application.activate(options: [])
                let succeeded = await focusExecutor.focus(
                    request,
                    cancellation: cancellation
                )
                guard focusGeneration == scheduledGeneration,
                      !Task.isCancelled,
                      !cancellation.isCancelled
                else { return }
                if !succeeded {
                    DisplayPilotLog.windows.error(
                        "Window tab group focus readback failed for process \(application.processIdentifier, privacy: .public)"
                    )
                }
                onFocusOutcome?(WindowTabGroupFocusOutcome(
                    identity: identity,
                    succeeded: succeeded
                ))
                focusTask = nil
            }
        }
    }

    func currentSpace(of window: AXUIElement) -> WindowSpaceReference? {
        recoveryService.windowSpaceController
            .windowID(for: window)
            .flatMap(recoveryService.windowSpaceController.spaceReference(for:))
    }

    func restoreSpace(
        _ reference: WindowSpaceReference,
        for window: AXUIElement
    ) -> WindowSpaceRestoreOutcome {
        guard !reference.isOnAllSpaces else { return .unchanged }
        guard recoveryService.windowSpaceController.isAvailable else { return .unsupported }
        guard let windowID = recoveryService.windowSpaceController.windowID(for: window) else {
            return .failed
        }
        return recoveryService.windowSpaceController.restore(windowID: windowID, to: reference)
    }

    func recordSpaceRestore(
        _ outcome: WindowSpaceRestoreOutcome,
        in result: inout WindowTabGroupVisibilityResult
    ) {
        if outcome.movedWindow {
            result.movedBetweenSpaces += 1
        } else if outcome.unresolved {
            result.unresolvedSpaces += 1
        }
    }
}
