import Foundation

@MainActor
extension ExtensionPlatformStore {
    func stop() async {
        wantsToRun = false
        runtimeGeneration &+= 1
        invalidateExecutions()
        startupTask?.cancel()
        settingsReconcileTask?.cancel()
        if let shutdownTask {
            await shutdownTask.value
            return
        }
        isStopping = true
        if !isSessionSecuritySuspended { resumesAfterSessionSecurity = false }
        let task = Task { await self.performStop() }
        shutdownTask = task
        await task.value
        shutdownTask = nil
        isStopping = false
        if wantsToRun, !isSessionSecuritySuspended {
            await start(reservedShortcuts: reservedShortcuts)
        }
    }

    private func performStop() async {
        let pendingStartup = startupTask
        startupGeneration &+= 1
        startupTask = nil
        pendingStartup?.cancel()
        await pendingStartup?.value
        settingsCancellable?.cancel()
        settingsCancellable = nil
        await finishSettingsReconciliation()
        unregisterHotKeys()
        await lifecycle?.stopAll()
        await dataStore?.close()
        for descriptor in descriptors {
            overlayCoordinator.unregister(.extension(descriptor.id))
        }
        runtimeStates.removeAll()
        finderCutPasteIsArmed = false
        executingExtensionIDs.removeAll()
        recentColors.removeAll()
        colorPalettes.removeAll()
        lifecycle = nil
        dataStore = nil
        isStarted = false
        await registry.removeAll()
    }

    func cleanUpFailedStart(candidateDataStore: (any ExtensionDataStoring)?) async {
        runtimeGeneration &+= 1
        invalidateExecutions()
        settingsCancellable?.cancel()
        settingsCancellable = nil
        await finishSettingsReconciliation()
        unregisterHotKeys()
        await lifecycle?.stopAll()
        lifecycle = nil
        await candidateDataStore?.close()
        for descriptor in descriptors {
            overlayCoordinator.unregister(.extension(descriptor.id))
        }
        runtimeStates.removeAll()
        finderCutPasteIsArmed = false
        executingExtensionIDs.removeAll()
        recentColors.removeAll()
        colorPalettes.removeAll()
        dataStore = nil
        isStarted = false
        await registry.removeAll()
    }
}
