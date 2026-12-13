import Combine

extension ClipboardShelfStore {
    var isCustomScriptFeatureEnabled: Bool {
        runtimeAccessProvider(.clipboardCustomScripts)
    }
    var enabledCustomScripts: [ClipboardCustomScript] {
        guard isCustomScriptFeatureEnabled,
              settings.isCustomScriptExecutionEnabled
        else { return [] }
        return settings.customScripts.filter(\.isEnabled)
    }
    var isCleanURLFeatureEnabled: Bool {
        runtimeAccessProvider(.clipboardCleanURL)
    }
    var availableTransformationChoices: [ClipboardTransformationChoice] {
        ClipboardTransformationChoice.allCases.filter { $0 != .cleanURL || isCleanURLFeatureEnabled }
    }

    func observeFeatureAvailability() {
        featureAvailabilityCancellable = settingsStore.$settings
            .map { settings in
                ClipboardShelfFeatureConfiguration(
                    isCleanURLEnabled: DisplayPilotFeatureCatalog.isEnabled(
                        .clipboardCleanURL,
                        settings: settings
                    ),
                    isCustomScriptExecutionEnabled: settings.clipboard.isCustomScriptExecutionEnabled,
                    customScripts: settings.clipboard.customScripts
                )
            }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] configuration in
                guard let self else { return }
                self.reconcileCleanURLRuntimeAccess(configuration.isCleanURLEnabled)
                self.customScriptService.cancelAll()
                self.objectWillChange.send()
            }
    }

    func featureAvailabilityDidChange() {
        reconcileCleanURLRuntimeAccess()
        if !isCustomScriptFeatureEnabled {
            customScriptService.cancelAll()
        }
        objectWillChange.send()
    }

    private func reconcileCleanURLRuntimeAccess(_ observedAccess: Bool? = nil) {
        let hasAccess = observedAccess ?? isCleanURLFeatureEnabled
        if lastKnownCleanURLRuntimeAccess,
           !hasAccess,
           let activeCleanURLActionSerial,
           activeCleanURLActionSerial == activeActionSerial {
            invalidateTrackedActions()
        }
        lastKnownCleanURLRuntimeAccess = hasAccess
    }
}

private struct ClipboardShelfFeatureConfiguration: Equatable {
    let isCleanURLEnabled: Bool
    let isCustomScriptExecutionEnabled: Bool
    let customScripts: [ClipboardCustomScript]
}
