import Foundation

extension AppDelegate {
    func scheduleDisplayDependentRefresh(
        reason: String,
        delayNanoseconds: UInt64 = 250_000_000,
        invalidatesCaches: Bool = false,
        autoRestoreTrigger: WindowLayoutAutoRestoreTrigger? = .topologyChange
    ) {
        guard allowsSessionSensitiveActions else {
            DisplayPilotLog.performance.info("Display refresh skipped while session is secured, reason: \(reason, privacy: .public)")
            return
        }

        displayRefreshCoordinator.schedule(
            reason: reason,
            delayNanoseconds: delayNanoseconds
        ) { [weak self] in
            self?.refreshDisplayDependentStores(
                reason: reason,
                invalidatesCaches: invalidatesCaches,
                autoRestoreTrigger: autoRestoreTrigger
            )
        }
    }

    func refreshDisplayDependentStores(
        reason: String,
        invalidatesCaches: Bool = false,
        autoRestoreTrigger: WindowLayoutAutoRestoreTrigger? = .topologyChange
    ) {
        guard allowsSessionSensitiveActions else { return }
        // Automatic window restore must not depend on the display task being
        // idle. It observes the topology itself until it is stable, so an
        // in-flight display refresh only delays it instead of skipping it.
        if let autoRestoreTrigger {
            scheduleAutomaticWindowLayoutRestore(trigger: autoRestoreTrigger)
        }

        let refreshInterval = DisplayPilotPerformanceTracer.begin("Display-Refresh", budgetMilliseconds: 100)
        defer { DisplayPilotPerformanceTracer.end(refreshInterval) }
        guard let store,
              let dimmingStore,
              let scalingStore
        else {
            return
        }

        let startedAt = DisplayPerformanceTimer.now()
        if invalidatesCaches {
            scalingStore.invalidateCache()
            hardwareStore.invalidateCache()
        }

        guard !store.isWorking else {
            DisplayPilotLog.performance.info("Display dependent refresh skipped while display task is busy, reason: \(reason, privacy: .public); task completion will schedule the stable refresh")
            return
        }

        dimmingStore.refreshDisplays()
        scalingStore.refresh(displays: dimmingStore.displays, force: invalidatesCaches)
        hardwareStore.refresh(
            displays: dimmingStore.displays,
            scalingStore: scalingStore,
            inputSwitchStore: inputSwitchStore,
            force: invalidatesCaches
        )
        container.adaptiveDisplayStore.handleDisplayTopologyChanged()
        windowTabGroupCoordinator?.refreshForDisplayChange()
        handleDisplaySetAutomationIfChanged(store.snapshot)

        let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(since: startedAt)
        DisplayPilotLog.performance.info("Display dependent stores refreshed, reason: \(reason, privacy: .public), displays: \(dimmingStore.displays.count, privacy: .public), elapsed: \(elapsed, privacy: .public) ms")
    }

    /// One stability-gated restore attempt for the current topology. Repeated
    /// calls cancel the previous attempt, so a burst of screen-parameter events
    /// still results in exactly one restore.
    func scheduleAutomaticWindowLayoutRestore(trigger: WindowLayoutAutoRestoreTrigger) {
        windowLayoutStore.beginAutoRestore(
            trigger: trigger,
            configurationSignature: Self.currentScreenConfigurationSignature(),
            displaySnapshot: { [weak self] in self?.store?.snapshot },
            presentFeedback: { [weak self] outcome in
                self?.windowLayoutRestoreHUD.show(outcome: outcome)
            }
        )
    }
}
