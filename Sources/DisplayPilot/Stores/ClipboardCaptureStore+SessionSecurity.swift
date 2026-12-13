import Foundation

@MainActor
extension ClipboardCaptureStore {
    func beginSessionSecuritySuspension() {
        guard !isPrivacySuspended else { return }
        resumesAfterSessionSecurity = settingsCancellable != nil
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
        isPrivacySuspended = true
        generation += 1
        transitionTask?.cancel()
        resumeTask?.cancel()
        transitionTask = nil
        resumeTask = nil
        state = .disabled
    }

    func suspendForSessionSecurity() async {
        beginSessionSecuritySuspension()
        guard !sessionSecurityCleanupStarted else { return }
        sessionSecurityCleanupStarted = true
        let currentSession = session
        let currentStartingSession = startingSession
        session = nil
        startingSession = nil
        await currentSession?.stop()
        if currentStartingSession !== currentSession {
            await currentStartingSession?.stop()
        }
        await repositoryProvider.clearSensitiveCache()
    }

    func purgeForSessionSecurity() async {
        await suspendForSessionSecurity()
        guard !sessionSecurityPurgeStarted else { return }
        sessionSecurityPurgeStarted = true
        await repositoryProvider.clearSensitiveCache()
    }

    func resumeAfterSessionSecurity(allowingRuntime: Bool = true) async {
        resumeFromSessionSecurity(allowingRuntime: allowingRuntime)
    }

    func suspendForPrivacy() {
        beginSessionSecuritySuspension()
        Task { @MainActor [weak self] in await self?.suspendForSessionSecurity() }
    }

    func resumeAfterPrivacy(allowingRuntime: Bool = true) {
        resumeFromSessionSecurity(allowingRuntime: allowingRuntime)
    }

    private func resumeFromSessionSecurity(allowingRuntime: Bool) {
        guard isPrivacySuspended else { return }
        let shouldResume = resumesAfterSessionSecurity && allowingRuntime
        resumesAfterSessionSecurity = false
        isPrivacySuspended = false
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
        if shouldResume { scheduleTransition(to: settingsStore.settings.clipboard) }
    }
}
