import Foundation

@MainActor
extension DisplayPilotSettingsStore {
    static func hasExistingFeatureSetupPreferences(_ defaults: UserDefaults) -> Bool {
        defaults.object(forKey: DefaultsKey.settings) != nil ||
        defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix("displayPilot.") }
    }

    func prepareFreshFeatureSetup() {
        mutateSettings { settings in
            for descriptor in FeatureSetupDraft.descriptors {
                DisplayPilotFeatureCatalog.setConfiguredEnabled(
                    FeatureSetupDraft.recommendedIDs.contains(descriptor.id),
                    descriptor: descriptor, settings: &settings
                )
            }
            settings.featureSetup = FeatureSetupProgress()
        }
    }

    func saveFeatureSetupDraft(_ draft: FeatureSetupDraft) {
        guard persistentChangesAllowed else { return }
        mutateSettings { $0.featureSetup = draft.progress }
        persist()
    }

    func skipFeatureSetup() {
        guard persistentChangesAllowed else { return }
        mutateSettings { $0.featureSetup = FeatureSetupProgress(
            automaticallyPresents: false, isCompleted: true, completedAt: Date()
        ) }
        persist()
    }

    /// Validate the entire plan before publishing one settings snapshot.
    func completeFeatureSetup(
        _ draft: FeatureSetupDraft,
        permitsFeature: (DisplayPilotFeatureDescriptor) -> Bool
    ) -> Bool {
        guard persistentChangesAllowed, draft.consentIsComplete else { return false }
        var updated = settings
        if draft.selectedIDs.contains(.clipboardHistory) {
            updated.clipboard.hasAcceptedPrivacyDisclosure = draft.clipboardConsent
        }
        for descriptor in FeatureSetupDraft.descriptors where
            !FeatureSetupDraft.separateSetupIDs.contains(descriptor.id) && descriptor.id != .privacyGuard {
            let enabled = draft.selectedIDs.contains(descriptor.id)
            guard !enabled || (permitsFeature(descriptor) && descriptor.dependencies.isSubset(of: draft.selectedIDs))
            else { return false }
            if case .builtInExtension(let id) = descriptor.activationTarget, enabled {
                var state = updated.extensions.state(for: id)
                state.acceptedCapabilityDisclosureVersion = draft.acceptedExtensionVersions[id.rawValue]
                updated.extensions.statesByExtensionID[id.rawValue] = state
            }
            guard DisplayPilotFeatureCatalog.setConfiguredEnabled(
                enabled, descriptor: descriptor, settings: &updated, configuresBehavior: true
            )
            else { return false }
        }
        if draft.selectedIDs.contains(.privacyGuard) { updated.privacyGuard.isEnabled = true }
        updated.featureSetup = FeatureSetupProgress(
            automaticallyPresents: false, isCompleted: true, completedAt: Date()
        )
        updated = updated.normalized(localDevice: localDevice)
        mutateSettings { $0 = updated }
        persist()
        return true
    }
}
