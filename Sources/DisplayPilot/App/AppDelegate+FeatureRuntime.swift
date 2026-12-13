import Combine
import Foundation

@MainActor
extension AppDelegate {
    func isFeatureEnabled(_ id: DisplayPilotFeatureID) -> Bool {
        guard container.commercialStateStore.allowsApplicationRuntime,
              container.commercialStateStore.allowsProductActions
        else { return false }
        return DisplayPilotFeatureCatalog.hasRuntimeAccess(
            id,
            settings: container.settingsStore.settings
        ) { [container] descriptor in
            container.commercialStateStore.featureAccessState(for: descriptor).isAllowed
        }
    }

    func isCoreFeatureEnabled(_ id: DisplayPilotFeatureID) -> Bool {
        guard DisplayPilotFeatureCatalog.coreDescriptor(id: id) != nil else { return false }
        return isFeatureEnabled(id)
    }

    func canMutateFeatureConfiguration(_ id: DisplayPilotFeatureID) -> Bool {
        guard container.commercialStateStore.allowsApplicationRuntime,
              container.commercialStateStore.allowsProductActions
        else { return false }
        return DisplayPilotFeatureCatalog.hasConfigurationMutationAccess(
            id,
            settings: container.settingsStore.settings
        ) { [container] descriptor in
            container.commercialStateStore.featureAccessState(for: descriptor).isAllowed
        }
    }

    func observeFeatureRuntimeChanges() {
        container.settingsStore.$settings
            .map(CoreFeatureRuntimeSelection.init(settings:))
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.reconcileFeatureRuntime()
                }
            }
            .store(in: &cancellables)
    }

    /// Reconciles the heavyweight resources owned by switchable core features.
    /// Their existing settings remain authoritative; this coordinator only
    /// starts or stops listeners, hotkeys, timers and network/capture work.
    func reconcileFeatureRuntime() {
        ImageReferenceCoordinator.shared.revalidateAccess()
        ImageActionsCoordinator.shared.revalidateAccess()
        ProjectAssetPanelCoordinator.shared.revalidateAccess()
        ProjectWorkflowCoordinator.shared.revalidateAccess()
        guard sessionSecurityCoordinator?.requireSensitiveAction() == true else { return }
        let canRunFeatures = container.commercialStateStore.allowsApplicationRuntime
            && container.commercialStateStore.allowsProductActions
        let selection = CoreFeatureRuntimeSelection(settings: container.settingsStore.settings)
        container.windowSwitcherStore.refreshFeatureAccess()
        AppVolumeStore.shared?.featureAvailabilityDidChange()
        func shouldRun(_ id: DisplayPilotFeatureID, configured: Bool) -> Bool {
            canRunFeatures && configured && isCoreFeatureEnabled(id)
        }
        reconcileInputSwitchRuntime(selection: selection, shouldRun: shouldRun)
        if container.workspaceAutopilotStore.isRunning,
           let activePlan = container.workspaceAutopilotStore.restorePlan
                ?? container.workspaceAutopilotStore.previewPlan,
           activePlan.steps.contains(where: {
               $0.canExecute && !WorkspaceFeatureAccessPolicy.allows(
                   $0,
                   featureAccessProvider: { [weak self] id in
                       self?.isFeatureEnabled(id) == true
                   },
                   featureMutationAccessProvider: { [weak self] id in
                       self?.canMutateFeatureConfiguration(id) == true
                   }
               )
           }) {
            container.workspaceAutopilotStore.cancel()
        }
        if !isFeatureEnabled(.windowLayouts) {
            container.windowLayoutStore.suspendForFeatureAccess()
        }

        transitionFeature(.displayControl, shouldRun: shouldRun(.displayControl, configured: selection.displayControl)) { [weak self] running in
            guard let self else { return }
            configureHotKeys()
            configureFocusedMediaKeys()
            if running {
                container.displayStore.resumeAfterFeatureAccess()
                container.hardwareStore.invalidateCache()
                container.scalingStore.resumeAfterFeatureAccess()
                container.dimmingStore.resumeAfterFeatureAccess()
            } else {
                container.displayStore.suspendForFeatureAccess()
                container.hardwareStore.suspendForFeatureAccess()
                container.scalingStore.suspendForFeatureAccess()
                container.dimmingStore.suspendForFeatureAccess()
            }
        }
        transitionFeature(.windowManagement, shouldRun: shouldRun(.windowManagement, configured: selection.windowManagement)) { [weak self] running in
            guard let self else { return }
            configureHotKeys()
            configureWindowDragSnap()
            configureWindowTabGroups()
            if !running {
                windowLayoutStore.suspendForFeatureAccess()
                snapHUDPanelController?.hide()
            }
        }
        transitionFeature(.automation, shouldRun: shouldRun(.automation, configured: selection.automation)) { [weak self] running in
            guard let self else { return }
            configureAutomationHotKeys()
            if running {
                automationEventRouter?.start()
            } else {
                automationEventRouter?.stop()
                automationStore.suspendForRuntimeAccess()
            }
        }
        transitionFeature(.systemHealth, shouldRun: shouldRun(.systemHealth, configured: selection.systemHealth)) { [weak self] running in
            guard let self else { return }
            container.systemHealthStore.setFeatureEnabled(running)
            automationEventRouter?.reconcileSystemHealthDemand()
        }
        transitionFeature(.commandPalette, shouldRun: shouldRun(.commandPalette, configured: selection.commandPalette)) { [weak self] running in
            guard let self else { return }
            configureHotKeys()
            if !running {
                commandPalettePanelController?.hide()
                quickPanelController?.hide()
                cancelCommandEntityPreparation()
            }
        }
        transitionFeature(.quickPanel, shouldRun: shouldRun(.quickPanel, configured: selection.quickPanel)) { [weak self] running in
            guard let self else { return }
            configureHotKeys()
            if !running { quickPanelController?.hide() }
        }
        transitionFeature(.workspaceAutopilot, shouldRun: shouldRun(.workspaceAutopilot, configured: selection.workspaceAutopilot)) { [weak self] running in
            if !running { self?.container.workspaceAutopilotStore.cancel() }
        }
        transitionFeature(.windowSwitcher, shouldRun: shouldRun(.windowSwitcher, configured: selection.windowSwitcher)) { [weak self] running in
            if running { self?.windowSwitcherCoordinator?.start() } else { self?.windowSwitcherCoordinator?.stop() }
            if !running { self?.container.windowSwitcherStore.cancel() }
        }
        transitionFeature(.menuBarControl, shouldRun: shouldRun(.menuBarControl, configured: selection.menuBar)) { [weak self] running in
            if running { self?.menuBarControlCoordinator?.start() } else { self?.menuBarControlCoordinator?.stop() }
        }
        transitionFeature(.clipboardHistory, shouldRun: shouldRun(.clipboardHistory, configured: selection.clipboard)) { [weak self] running in
            guard let self else { return }
            if running {
                container.clipboardCaptureStore.start()
                container.clipboardLibraryStore.resumeAfterRuntimeAccess()
            } else {
                container.clipboardCaptureStore.stop()
                container.clipboardLibraryStore.suspendForRuntimeAccess()
                container.clipboardShelfStore.hide()
            }
        }
        transitionFeature(.clipboardShelf, shouldRun: shouldRun(.clipboardShelf, configured: selection.clipboardShelf)) { [weak self] running in
            if running { self?.clipboardShelfCoordinator?.start() } else { self?.clipboardShelfCoordinator?.stop() }
        }
        transitionFeature(.clipboardSequentialPaste, shouldRun: shouldRun(.clipboardSequentialPaste, configured: selection.clipboardSequentialPaste)) { [weak self] running in
            guard let self else { return }
            if running {
                container.clipboardSequentialPasteCoordinator.start()
            } else {
                container.clipboardSequentialPasteCoordinator.stop()
            }
        }
        transitionFeature(.clipboardSync, shouldRun: shouldRun(.clipboardSync, configured: selection.clipboardSync)) { [weak self] running in
            guard let self else { return }
            if running { container.clipboardSyncStore.start() } else { container.clipboardSyncStore.stop() }
        }
        transitionFeature(.clipboardTextExpansion, shouldRun: shouldRun(.clipboardTextExpansion, configured: selection.clipboardTextExpansion)) { [weak self] running in
            guard let self else { return }
            if running {
                container.clipboardTextExpansionCoordinator.start()
            } else {
                container.clipboardTextExpansionCoordinator.stop()
            }
        }
        transitionFeature(.clipboardSmartPaste, shouldRun: shouldRun(.clipboardSmartPaste, configured: selection.clipboardSmartPaste)) { [weak self] running in
            guard let self else { return }
            if running { container.smartPasteCoordinator.start() } else { container.smartPasteCoordinator.stop() }
        }
        transitionFeature(.clipboardHygiene, shouldRun: shouldRun(.clipboardHygiene, configured: selection.clipboardHygiene)) { [weak self] running in
            guard let self else { return }
            if running {
                container.clipboardAutoClearCoordinator.start()
            } else {
                container.clipboardAutoClearCoordinator.stop()
            }
        }
        transitionFeature(.clipboardCleanURL, shouldRun: shouldRun(.clipboardCleanURL, configured: selection.clipboardCleanURL)) { [weak self] running in
            self?.container.clipboardAutoClearCoordinator.cleanURLFeatureAvailabilityDidChange()
            self?.container.smartPasteCoordinator.cleanURLFeatureAvailabilityDidChange()
            if !running {
                self?.container.clipboardURLCleanCoordinator.cancel()
                self?.clipboardURLCleanPanelController?.hide()
            }
        }
        transitionFeature(.adaptiveDisplay, shouldRun: shouldRun(.adaptiveDisplay, configured: selection.adaptiveDisplay)) { [weak self] running in
            guard let self else { return }
            if running { container.adaptiveDisplayStore.start() } else { container.adaptiveDisplayStore.stop() }
        }
        if !selection.alwaysAwake {
            alwaysAwakeStore.stopForFeatureDeactivation()
        }
        transitionFeature(.alwaysAwake, shouldRun: shouldRun(.alwaysAwake, configured: selection.alwaysAwake)) { [weak self] running in
            guard let self else { return }
            if running {
                alwaysAwakeStore.restoreConfiguredState()
            } else if selection.alwaysAwake {
                alwaysAwakeStore.suspendForTermination()
            }
        }
    }

    private func transitionFeature(
        _ id: DisplayPilotFeatureID,
        shouldRun: Bool,
        transition: (Bool) -> Void
    ) {
        let isRunning = activeFeatureRuntimeIDs.contains(id)
        guard shouldRun != isRunning else { return }
        transition(shouldRun)
        if shouldRun {
            activeFeatureRuntimeIDs.insert(id)
        } else {
            activeFeatureRuntimeIDs.remove(id)
        }
    }
}
