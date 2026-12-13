import Foundation

@MainActor
extension ClipboardLibraryStore {
    var isEnabled: Bool {
        settingsStore.settings.clipboard.canAccessHistory
            && runtimeAccessProvider(.clipboardHistory)
    }

    func suspendForRuntimeAccess() {
        let shouldResume = isStarted || resumesAfterRuntimeAccess
        stop()
        resumesAfterRuntimeAccess = shouldResume
    }

    func resumeAfterRuntimeAccess() {
        guard isEnabled else { return }
        let shouldResume = resumesAfterRuntimeAccess
        resumesAfterRuntimeAccess = false
        if shouldResume { start() }
    }

    func settingsDidChange() {
        guard !isSessionSecuritySuspended else { return }
        guard isStarted else {
            if !isEnabled { clearForDisabledState() }
            return
        }
        isEnabled ? reload() : clearForDisabledState()
    }
}
