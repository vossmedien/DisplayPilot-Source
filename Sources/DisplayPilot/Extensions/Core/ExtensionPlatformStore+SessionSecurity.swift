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
        let epoch = sessionSecurityActivationEpoch
        let pendingStartup = startupTask
        let generation = startupGeneration
        pendingStartup?.cancel()
        await pendingStartup?.value
        guard sessionSecurityCleanupIsCurrent(epoch) else { return }
        if startupGeneration == generation { startupTask = nil }
        await finishSettingsReconciliation()
        guard sessionSecurityCleanupIsCurrent(epoch) else { return }
        await screenCaptureSessionSecurity.suspendForSessionSecurity()
        guard sessionSecurityCleanupIsCurrent(epoch) else { return }
        await lifecycle?.suspendForSessionSecurity()
    }

    func purgeForSessionSecurity() async {
        let epoch = sessionSecurityActivationEpoch
        await suspendForSessionSecurity()
        guard sessionSecurityCleanupIsCurrent(epoch), !sessionSecurityPurgeStarted else { return }
        sessionSecurityPurgeStarted = true
        colorSessionController.cancel()
        textSessionController.cancel()
        selectionPanelCache.purge()
        await screenCaptureSessionSecurity.suspendForSessionSecurity()
        guard sessionSecurityCleanupIsCurrent(epoch) else { return }
        await lifecycle?.purgeForSessionSecurity()
        guard sessionSecurityCleanupIsCurrent(epoch) else { return }
        await dataStore?.close()
        guard sessionSecurityCleanupIsCurrent(epoch) else { return }
        runtimeStates.removeAll()
        executingExtensionIDs.removeAll()
        recentColors.removeAll(keepingCapacity: false)
        colorPalettes.removeAll(keepingCapacity: false)
        finderCutPasteIsArmed = false
    }

    func prepareSessionSecurityResume() async {
        guard isSessionSecuritySuspended else { return }
        activatesAfterSessionSecurity = resumesAfterSessionSecurity
            && wantsToRun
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
        sessionSecurityActivationEpoch &+= 1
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
        await lifecycle.resumeAfterSessionSecurity(settings: settingsStore.settings.extensions)
        guard sessionActivationIsCurrent(generation) else { return false }
        await publishRuntimeState(generation: publicationGeneration, lifecycle: lifecycle)
        return sessionActivationIsCurrent(generation)
    }

    /// A lock cleanup that is still waiting when the session is active again
    /// must not tear down what the activation has restored.
    private func sessionSecurityCleanupIsCurrent(_ epoch: UInt64) -> Bool {
        isSessionSecuritySuspended && epoch == sessionSecurityActivationEpoch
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
