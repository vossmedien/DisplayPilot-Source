import Foundation

@MainActor
extension ClipboardLibraryStore {
    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
        resumesAfterPrivacy = isStarted
        stop()
    }

    func suspendForSessionSecurity() async {
        beginSessionSecuritySuspension()
        guard !sessionSecurityCleanupStarted else { return }
        sessionSecurityCleanupStarted = true
        await repositoryProvider.clearSensitiveCache()
    }

    func purgeForSessionSecurity() async {
        await suspendForSessionSecurity()
        guard !sessionSecurityPurgeStarted else { return }
        sessionSecurityPurgeStarted = true
        stop()
        await repositoryProvider.clearSensitiveCache()
    }

    func resumeAfterSessionSecurity(allowingRuntime: Bool = true) async {
        resumeFromSessionSecurityIfAllowed(allowingRuntime: allowingRuntime)
    }

    func suspendForPrivacy() {
        beginSessionSecuritySuspension()
    }

    func resumeAfterPrivacy(allowingRuntime: Bool = true) {
        resumeFromSessionSecurityIfAllowed(allowingRuntime: allowingRuntime)
    }

    private func resumeFromSessionSecurityIfAllowed(allowingRuntime: Bool) {
        guard isSessionSecuritySuspended else { return }
        let shouldResume = resumesAfterPrivacy && allowingRuntime && isEnabled
        resumesAfterPrivacy = false
        isSessionSecuritySuspended = false
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
        if shouldResume { start() }
    }
}
