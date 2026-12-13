import AppKit
import CoreGraphics
import Foundation

extension FinderCutPasteEventTapService {
    @MainActor
    func start() throws {
        guard eventTap == nil else { return }
        guard !sessionSecurityGate.isSuspended else {
            throw FinderCutPasteServiceError.sessionSecuritySuspended
        }
        guard hasRequiredPermissions() else {
            throw FinderCutPasteServiceError.permissionsRequired
        }

        contextResolver.startMonitoring()
        startLifecycleMonitoring()
        let mask = [CGEventType.keyDown, .keyUp].reduce(CGEventMask(0)) { result, type in
            result | CGEventMask(1 << type.rawValue)
        }
        let tap = InputEventTapWorker(
            eventsOfInterest: mask, diagnostics: inputDiagnostics, kind: .finderCutPaste
        ) { [weak self] type, event in
            guard let self else { return Unmanaged.passUnretained(event) }
            return self.handle(type: type, event: event)
        }
        eventTap = tap
        deferredActionGate.start()
        guard tap.start() else {
            deferredActionGate.stop()
            eventTap = nil
            lifecycleMonitor.stop()
            contextResolver.stopMonitoring()
            throw FinderCutPasteServiceError.eventTapUnavailable
        }

        installPasteboardMonitor()
        shouldResumeAfterSecuritySuspension = false
        DisplayPilotLog.app.info("Finder Cut & Paste event service started")
    }

    @MainActor
    func stop() {
        shouldResumeAfterSecuritySuspension = false
        stopRuntime()
    }

    @MainActor
    func suspendForSessionSecurity() {
        let wasRunning = eventTap != nil
        stopRuntime()
        shouldResumeAfterSecuritySuspension = wasRunning
    }

    @MainActor
    func invalidateForSessionSecurity() {
        purgeSessionSecurityState()
    }

    @MainActor
    func resumeAfterSessionSecurity() throws {
        guard shouldResumeAfterSecuritySuspension else { return }
        try start()
    }

    @MainActor
    private func stopRuntime() {
        ClipboardCutConfirmationFeedbackService.shared.cancel()
        deferredActionGate.stop()
        lifecycleMonitor.stop()
        contextResolver.stopMonitoring()
        pasteboardTimer?.invalidate()
        pasteboardTimer = nil
        // No coordinator/gate lock is held while joining the callback worker.
        eventTap?.stop()
        eventTap = nil
        // A callback already in flight may have registered an original shortcut.
        // Drain only after callbacks have stopped, so none survives this stop.
        replay(shortcuts: pendingActionOwner.drainForReplay())
        consumedKeyTracker.reset()
        coordinator.cancel()
        DisplayPilotLog.app.info("Finder Cut & Paste event service stopped")
    }

    @MainActor
    func cancel() {
        invalidateSecurityState()
    }

    func invalidateSecurityState() {
        Task { @MainActor in ClipboardCutConfirmationFeedbackService.shared.cancel() }
        deferredActionGate.invalidatePendingActions()
        replay(shortcuts: pendingActionOwner.drainForReplay())
        coordinator.cancel()
    }

    func purgeSessionSecurityState() {
        Task { @MainActor in ClipboardCutConfirmationFeedbackService.shared.cancel() }
        deferredActionGate.invalidatePendingActions()
        _ = pendingActionOwner.drainForReplay()
        consumedKeyTracker.reset()
        coordinator.cancel()
    }

    @MainActor
    func startLifecycleMonitoring() {
        lifecycleMonitor.start { [weak self] _ in
            self?.invalidateSecurityState()
        }
    }

    func replayPendingAction(_ identifier: FinderCutPastePendingActionOwner.Identifier) {
        guard let shortcut = pendingActionOwner.claimForReplay(identifier) else { return }
        replay(shortcuts: [shortcut])
    }

    func expirePendingActions() {
        replay(shortcuts: pendingActionOwner.claimExpired(
            nowNanoseconds: clock.nowNanoseconds()
        ))
    }

    private func replay(shortcuts: [FinderCutPasteOriginalShortcut]) {
        for shortcut in shortcuts {
            do {
                try shortcutPoster.postPassthrough(
                    keyCode: shortcut.keyCode,
                    flags: shortcut.flags
                )
            } catch {
                coordinator.cancel()
                DisplayPilotLog.app.error("Finder Cut & Paste could not replay original shortcut")
            }
        }
    }

    @MainActor
    func installPasteboardMonitor() {
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.pollSecurityState()
        }
        RunLoop.main.add(timer, forMode: .common)
        pasteboardTimer = timer
    }

    func pollSecurityState() {
        expirePendingActions()
        guard hasRequiredPermissions(),
              contextResolver.currentFinderProcessIdentifier() != nil
        else {
            invalidateSecurityState()
            return
        }
        coordinator.observePasteboard(pasteboardReader.snapshot())
    }
}
