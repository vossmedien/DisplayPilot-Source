import Foundation

@MainActor
extension DisplayHardwareStore {
    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        sessionSecurityGeneration &+= 1
        cancelPendingHardwareOperations()
    }

    func suspendForFeatureAccess() {
        sessionSecurityGeneration &+= 1
        cancelPendingHardwareOperations()
        invalidateCache()
    }

    private func cancelPendingHardwareOperations() {
        restorePendingOptimisticHardwareValues()
        ddcProbeTask?.cancel()
        ddcProbeTask = nil
        nativeBrightnessWriteTasksByDisplayID.values.forEach { $0.cancel() }
        nativeBrightnessRefreshTasksByDisplayID.values.forEach { $0.cancel() }
        ddcControlWriteTasksByID.values.forEach { $0.cancel() }
        ddcControlReadbackTasksByID.values.forEach { $0.cancel() }
        nativeBrightnessWriteTasksByDisplayID.removeAll()
        nativeBrightnessRefreshTasksByDisplayID.removeAll()
        ddcControlWriteTasksByID.removeAll()
        ddcControlReadbackTasksByID.removeAll()
        nativeBrightnessRequestIDByDisplayID.removeAll()
        nativeBrightnessRefreshIDByDisplayID.removeAll()
        ddcControlRequestIDByID.removeAll()
        ddcControlReadbackIDByID.removeAll()
        isProbingDDCControls = false
        workingControlID = nil
        controlWriteStatusByID.removeAll()
    }

    func purgeForSessionSecurity() {
        beginSessionSecuritySuspension()
        controlWriteStatusByID.removeAll(keepingCapacity: false)
        lastMessage = nil
        lastError = nil
    }

    func resumeAfterSessionSecurity() {
        guard isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = false
        invalidateCache()
    }
}
