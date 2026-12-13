import Foundation

@MainActor
extension ExtensionPlatformStore {
    func beginSessionSecuritySuspension() {
        sessionSecurityGeneration &+= 1
        runtimeGeneration &+= 1
        invalidateExecutions()
        guard !isSessionSecuritySuspended else {
            if activatesAfterSessionSecurity {
                resumesAfterSessionSecurity = true
                activatesAfterSessionSecurity = false
            }
            return
        }
        isSessionSecuritySuspended = true
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
        resumesAfterSessionSecurity = isStarted || startupTask != nil
        startupTask?.cancel()
        settingsReconcileTask?.cancel()
        unregisterHotKeys()
        colorSessionController.cancel()
        textSessionController.cancel()
        selectionPanelCache.purge()
        executingExtensionIDs.removeAll()
        finderCutPasteIsArmed = false
    }

    func suspendForSessionSecurity() async {
        beginSessionSecuritySuspension()
        guard !sessionSecurityCleanupStarted else { return }
        sessionSecurityCleanupStarted = true
        let pendingStartup = startupTask
        let generation = startupGeneration
        pendingStartup?.cancel()
        await pendingStartup?.value
        if startupGeneration == generation { startupTask = nil }
        await finishSettingsReconciliation()
        await screenCaptureSessionSecurity.suspendForSessionSecurity()
        await lifecycle?.suspendForSessionSecurity()
    }

    func purgeForSessionSecurity() async {
        await suspendForSessionSecurity()
        guard !sessionSecurityPurgeStarted else { return }
        sessionSecurityPurgeStarted = true
        colorSessionController.cancel()
        textSessionController.cancel()
        selectionPanelCache.purge()
        await screenCaptureSessionSecurity.suspendForSessionSecurity()
        await lifecycle?.purgeForSessionSecurity()
        await dataStore?.close()
        runtimeStates.removeAll()
        executingExtensionIDs.removeAll()
        recentColors.removeAll(keepingCapacity: false)
        colorPalettes.removeAll(keepingCapacity: false)
        finderCutPasteIsArmed = false
    }

    func prepareSessionSecurityResume(allowingRuntime: Bool) async {
        guard isSessionSecuritySuspended else { return }
        activatesAfterSessionSecurity = resumesAfterSessionSecurity
            && wantsToRun
            && allowingRuntime
        resumesAfterSessionSecurity = false
    }

    func activateAfterSessionSecurity() async -> Bool {
        guard isSessionSecuritySuspended else { return false }
        let shouldResume = activatesAfterSessionSecurity
        let generation = sessionSecurityGeneration
        _ = await screenCaptureSessionSecurity.resumeAfterSessionSecurity()
        guard sessionActivationCanCommit(generation) else {
            await screenCaptureSessionSecurity.suspendForSessionSecurity()
            return false
        }
        activatesAfterSessionSecurity = false
        isSessionSecuritySuspended = false
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
        guard shouldResume else { return sessionActivationIsCurrent(generation) }
        guard sessionActivationIsCurrent(generation) else { return false }
        if !isStarted {
            await start(reservedShortcuts: reservedShortcuts)
            return sessionActivationIsCurrent(generation)
        }
        guard let lifecycle else { return false }
        runtimeGeneration &+= 1
        let publicationGeneration = runtimeGeneration
        await lifecycle.resumeAfterSessionSecurity(settings: effectiveRuntimeSettings())
        guard sessionActivationIsCurrent(generation) else { return false }
        await publishRuntimeState(generation: publicationGeneration, lifecycle: lifecycle)
        return sessionActivationIsCurrent(generation)
    }

    private func sessionActivationIsCurrent(_ generation: UInt64) -> Bool {
        !Task.isCancelled
            && generation == sessionSecurityGeneration
            && !isSessionSecuritySuspended
            && wantsToRun
    }

    private func sessionActivationCanCommit(_ generation: UInt64) -> Bool {
        !Task.isCancelled
            && generation == sessionSecurityGeneration
            && isSessionSecuritySuspended
    }
}
