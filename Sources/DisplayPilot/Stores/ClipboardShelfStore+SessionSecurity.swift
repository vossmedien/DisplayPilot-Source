import Foundation

@MainActor
extension ClipboardShelfStore {
    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
        hide()
        lockProtectedVault()
        clearSensitiveCache()
        loadState = .disabled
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
        hide()
        clearSensitiveCache()
        destination = nil
        await previewService.clear()
        await repositoryProvider.clearSensitiveCache()
    }

    func prepareSessionSecurityResume(allowingRuntime: Bool) async {
        guard isSessionSecuritySuspended else { return }
        activatesAfterSessionSecurity = allowingRuntime
    }

    func activateAfterSessionSecurity() {
        guard isSessionSecuritySuspended else { return }
        activatesAfterSessionSecurity = false
        isSessionSecuritySuspended = false
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
    }
}
