import Foundation

@MainActor
extension ExtensionPlatformStore {
    func enabledExtensionIDs(in settings: ExtensionPlatformSettings) -> Set<DisplayPilotExtensionID> {
        Set(settings.statesByExtensionID.compactMap { id, state in
            state.isEnabled ? DisplayPilotExtensionID(rawValue: id) : nil
        })
    }

    func scheduleSettingsReconcile(_ settings: ExtensionPlatformSettings) {
        let nextEnabledIDs = enabledExtensionIDs(in: settings)
        let disabledIDs = observedEnabledExtensionIDs.subtracting(nextEnabledIDs)
        observedEnabledExtensionIDs = nextEnabledIDs
        invalidateExecutions(extensionIDs: disabledIDs)
        guard isStarted, wantsToRun, !isStopping, !isSessionSecuritySuspended,
              let lifecycle else { return }
        let previous = settingsReconcileTask
        previous?.cancel()
        settingsReconcileGeneration &+= 1
        let generation = settingsReconcileGeneration
        runtimeGeneration &+= 1
        let task = Task { @MainActor [weak self] in
            await previous?.value
            // Preserve every observed Off, including an Off/On pair from one
            // runloop turn. Cancellation only discards obsolete activation.
            await lifecycle.stop(extensionIDs: disabledIDs)
            guard let self else { return }
            defer {
                if self.settingsReconcileGeneration == generation { self.settingsReconcileTask = nil }
            }
            guard !Task.isCancelled else { return }
            await self.reconcile(settings: settings)
        }
        settingsReconcileTask = task
    }

    func finishSettingsReconciliation() async {
        let pending = settingsReconcileTask
        settingsReconcileGeneration &+= 1
        settingsReconcileTask = nil
        pending?.cancel()
        await pending?.value
    }
}
