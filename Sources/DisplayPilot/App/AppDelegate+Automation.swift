import Foundation

extension AppDelegate {
    func handleAutomation(_ event: AutomationEvent) {
        guard requireCommercialProductAccess(presentLicense: false) else { return }
        guard isCoreFeatureEnabled(.automation) else { return }
        guard let context = automationContext() else {
            return
        }

        automationStore.handle(event, context: context)
    }

    func handleDisplaySetAutomationIfChanged(_ snapshot: DisplaySnapshot) {
        automationEventRouter?.handleDisplaySetIfChanged(snapshot)
    }

    func automationContext() -> AutomationContext? {
        guard let store,
              let dimmingStore,
              let scalingStore
        else {
            return nil
        }

        return AutomationContext(
            displayStore: store,
            inputSwitchStore: inputSwitchStore,
            dimmingStore: dimmingStore,
            scalingStore: scalingStore,
            workspaceProfileStore: workspaceProfileStore,
            windowLayoutStore: windowLayoutStore,
            windowSwitcherStore: container.windowSwitcherStore,
            alwaysAwakeStore: alwaysAwakeStore,
            processRunner: ProcessRunner(),
            clipboardShelfStore: container.clipboardShelfStore,
            clipboardURLCleanCoordinator: container.clipboardURLCleanCoordinator,
            settingsStore: container.settingsStore,
            extensionCommandRunner: container.extensionPlatformStore,
            workspaceAutopilotStore: container.workspaceAutopilotStore,
            systemHealthStore: container.systemHealthStore,
            featureAccessProvider: { [weak self] id in
                self?.allowsSessionSensitiveActions == true && self?.isFeatureEnabled(id) == true
            },
            featureMutationAccessProvider: { [weak self] id in
                self?.allowsSessionSensitiveActions == true
                    && self?.canMutateFeatureConfiguration(id) == true
            }
        )
    }
}
