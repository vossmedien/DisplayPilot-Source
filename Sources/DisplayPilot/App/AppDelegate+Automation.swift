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

    func runAutomationAction(ruleID: String) -> DisplayPilotActionResult {
        guard let rule = automationStore.rule(withID: ruleID), let context = automationContext() else {
            return .failure(L10n.string("actions.automation.notFound", "Automation nicht gefunden."))
        }
        guard !automationStore.isRunning, automationStore.activeAutomationRunTask == nil else {
            return .failure(L10n.string("automation.busy", "Eine Automation läuft bereits."))
        }
        automationStore.schedule(rules: [rule], context: context)
        return .success(L10n.format("automation.scheduled", "%@ gestartet.", rule.name))
    }

    func runAutomationActionAwaitingCompletion(
        ruleID: String
    ) async -> DisplayPilotActionResult {
        guard let rule = automationStore.rule(withID: ruleID), let context = automationContext() else {
            return .failure(L10n.string("actions.automation.notFound", "Automation nicht gefunden."))
        }
        let succeeded = await automationStore.runAwaitingCompletion(rules: [rule], context: context) { names in
            L10n.format("actions.automation.ran", "%@ ausgeführt.", names.joined(separator: ", "))
        }
        return succeeded
            ? .success(automationStore.lastMessage ?? rule.name)
            : .failure(automationStore.lastError ?? L10n.string("actions.automation.failed", "Automation ist fehlgeschlagen."))
    }
}
