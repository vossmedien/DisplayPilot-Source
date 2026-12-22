import SwiftUI

extension AutomationSettingsSection {
    func testSelectedRule() {
        displayStore.refresh()
        dimmingStore.refreshDisplays()
        scalingStore.refresh(displays: dimmingStore.displays)
        let context = AutomationContext(
            displayStore: displayStore,
            inputSwitchStore: inputSwitchStore,
            dimmingStore: dimmingStore,
            scalingStore: scalingStore,
            workspaceProfileStore: workspaceProfileStore,
            windowLayoutStore: windowLayoutStore,
            windowSwitcherStore: windowSwitcherStore,
            alwaysAwakeStore: alwaysAwakeStore,
            processRunner: ProcessRunner(),
            clipboardShelfStore: clipboardShelfStore,
            clipboardURLCleanCoordinator: clipboardURLCleanCoordinator,
            settingsStore: settingsStore,
            systemHealthStore: systemHealthStore,
            featureAccessProvider: { id in
                DisplayPilotFeatureCatalog.hasRuntimeAccess(id, settings: settingsStore.settings)
            },
            featureMutationAccessProvider: { id in
                DisplayPilotFeatureCatalog.hasConfigurationMutationAccess(id, settings: settingsStore.settings)
            }
        )
        Task { @MainActor in
            _ = await automationStore.runSelectedRuleAwaitingCompletion(context: context)
        }
    }

    func exportRules() {
        guard let url = panelService.exportURL() else {
            return
        }

        automationStore.exportRules(to: url)
    }

    func importRules() {
        guard let url = panelService.importURL() else {
            return
        }

        automationStore.importRules(from: url)
    }
}
