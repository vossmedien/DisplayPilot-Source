import Foundation

@MainActor
extension InputSwitchStore {
    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        resumesAfterSessionSecurity = true
        isSessionSecuritySuspended = true
        invalidateFeatureRuntimeOperations()
        purgeSessionSecurityState()
    }

    func suspendForSessionSecurity() async {
        beginSessionSecuritySuspension()
    }

    func purgeForSessionSecurity() async {
        await suspendForSessionSecurity()
        cancelRuntimeTasks()
        purgeSessionSecurityState()
    }

    func resumeAfterSessionSecurity() async {
        guard isSessionSecuritySuspended, resumesAfterSessionSecurity else { return }
        resumesAfterSessionSecurity = false
        isSessionSecuritySuspended = false
    }

    func requireSessionSecurityActive() throws {
        guard !isSessionSecuritySuspended, !Task.isCancelled else {
            throw InputSwitchError.sessionSecuritySuspended
        }
    }

    private func purgeSessionSecurityState() {
        isWorking = false
        workingSourceID = nil
        isDiscoveringLG = false
        isReadingInputs = false
        isReadingLGVolume = false
        isProbingDDC = false
        currentSourceIDByDeviceID.removeAll(keepingCapacity: false)
        ddcDiagnostics.removeAll(keepingCapacity: false)
        lgVolume = nil
        lgMuted = nil
        lgVolumeLastReadAt = nil
        activeRoutingProfileID = nil
        ddcLastMessage = nil
        ddcLastError = nil
        lastMessage = nil
        lastError = nil
        focusedVolumeError = nil
    }
}
