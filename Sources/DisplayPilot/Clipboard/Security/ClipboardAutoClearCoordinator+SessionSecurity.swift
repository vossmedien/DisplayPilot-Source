import Foundation

@MainActor
extension ClipboardAutoClearCoordinator {
    func handleSessionSecurityEvent(_ event: ClipboardAutoClearSessionEvent) {
        guard isRunning else {
            beginSessionSecuritySuspension()
            return
        }
        guard handledSessionEvents.insert(event).inserted else {
            beginSessionSecuritySuspension()
            return
        }

        let clipboard = settingsStore.settings.clipboard
        let shouldClear = clipboard.isEnabled && shouldClearPasteboard(for: event, clipboard: clipboard)
        let snapshot = shouldClear ? pasteboard.snapshot() : nil
        beginSessionSecuritySuspension()
        guard featureRuntimeAccessProvider(.clipboardHygiene),
              let snapshot,
              snapshot.containsItems,
              pasteboard.clear(ifMatches: snapshot.identity)
        else { return }
        DisplayPilotLog.clipboard.info("System pasteboard cleared for configured session event")
    }

    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        cancelRuntimeResources()
    }

    func resumeAfterSessionSecurity(allowingRuntime: Bool) {
        isSessionSecuritySuspended = false
        handledSessionEvents.removeAll()
        guard allowingRuntime,
              featureRuntimeAccessProvider(.clipboardHygiene)
        else {
            isRunning = false
            cancelRuntimeResources()
            return
        }
        isRunning = true
        installSettingsObservation()
        installCleanURLAvailabilityObservation()
        reconcileObservation()
    }

    func cancelRuntimeResources() {
        monitorTask?.cancel()
        monitorTask = nil
        clearTask?.cancel()
        clearTask = nil
        automaticCleanTask?.cancel()
        automaticCleanTask = nil
        settingsCancellable?.cancel()
        settingsCancellable = nil
        cleanURLAvailabilityCancellable?.cancel()
        cleanURLAvailabilityCancellable = nil
        clipboardOperationCancellables.removeAll()
        lastObservedIdentity = nil
        isClipboardDragActive = false
    }

    private func shouldClearPasteboard(
        for event: ClipboardAutoClearSessionEvent,
        clipboard: ClipboardSettings
    ) -> Bool {
        switch event {
        case .sessionLock: clipboard.hygiene.clearsOnSessionLock
        case .sleep: clipboard.hygiene.clearsOnSleep
        }
    }
}
