import SwiftUI

extension ExtensionSettingsSection {
    var permissionStates: [PermissionKind: PermissionGrantState] {
        Dictionary(uniqueKeysWithValues: permissionStore.items.map { ($0.kind, $0.state) })
    }

    var filteredDescriptors: [DisplayPilotFeatureDescriptor] {
        DisplayPilotFeatureCatalog.all(extensionDescriptors: store.descriptors)
            .enumerated().compactMap { index, descriptor -> (DisplayPilotFeatureDescriptor, Int, Int)? in
                if let category = presentation.category, descriptor.category != category { return nil }
                let runtime = coreRuntimeState(for: descriptor)
                guard presentation.status.includes(
                    isEnabled: DisplayPilotFeatureCatalog.isConfiguredEnabled(descriptor, settings: settingsStore.settings),
                    runtime: runtime
                ), let score = FeatureCenterSearch.score(descriptor, query: presentation.query, runtime: runtime)
                else { return nil }
                return (descriptor, score, index)
            }
            .sorted { lhs, rhs in lhs.1 == rhs.1 ? lhs.2 < rhs.2 : lhs.1 > rhs.1 }
            .map { $0.0 }
    }

    func expansionBinding(for id: DisplayPilotFeatureID) -> Binding<Bool> {
        Binding(
            get: { presentation.expandedIDs.contains(id) },
            set: { expanded in
                if expanded { presentation.expandedIDs.insert(id) }
                else { presentation.expandedIDs.remove(id) }
            }
        )
    }

    func coreRuntimeState(
        for descriptor: DisplayPilotFeatureDescriptor
    ) -> DisplayPilotFeatureRuntimeDisplayState {
        toolboxProductGate(for: descriptor).runtimeState(
            whenAllowed: DisplayPilotFeatureCatalog.runtimeState(
                for: descriptor,
                settings: settingsStore.settings,
                extensionStates: store.runtimeStates,
                executingExtensionIDs: store.executingExtensionIDs,
                permissionStates: permissionStates,
                isPrivacyGuardActive: privacyGuardStore.isPresentationModeActive,
                isAdaptiveDisplayApplying: adaptiveDisplayStore.isApplying,
                systemHealthActiveDemand: systemHealthStore.activeDemand,
                observations: runtimeObservations
            )
        )
    }

    func extensionRuntimeState(
        for descriptor: DisplayPilotFeatureDescriptor
    ) -> DisplayPilotFeatureRuntimeDisplayState {
        coreRuntimeState(for: descriptor)
    }

    var runtimeObservations: [DisplayPilotFeatureID: FeatureRuntimeObservation] {
        FeatureRuntimeObservation.snapshot(
            alwaysAwake: alwaysAwakeStore,
            clipboard: clipboardCaptureStore,
            extensions: store,
            privacyGuard: privacyGuardStore,
            adaptiveDisplay: adaptiveDisplayStore,
            systemHealth: systemHealthStore
        )
    }

    func extensionIssue(for id: DisplayPilotExtensionID) -> String? {
        switch store.runtimeStates[id] {
        case .permissionMissing(let permissions):
            return L10n.format(
                "feature.permission.setupRequired", "Gib diese Funktion in den Berechtigungen frei: %@.",
                permissions.map(\.title).sorted().joined(separator: ", ")
            )
        case .failed(let code):
            if code == "command-x-running" {
                return L10n.string(
                    "extension.finderCutPaste.conflict",
                    "Command X läuft bereits. Beende Command X über dessen Menü und prüfe danach erneut."
                )
            }
            return L10n.string(
                "feature.runtime.startFailed",
                "Der Start ist fehlgeschlagen. Öffne die Einstellungen und prüfe die Freigaben, bevor du das Modul erneut einschaltest."
            )
        default: return nil
        }
    }

    var featureStatusCounts: (enabled: Int, disabled: Int, blocked: Int) {
        DisplayPilotFeatureCatalog.all(extensionDescriptors: store.descriptors)
            .reduce(into: (enabled: 0, disabled: 0, blocked: 0)) { counts, descriptor in
                if DisplayPilotFeatureCatalog.isConfiguredEnabled(descriptor, settings: settingsStore.settings) {
                    counts.enabled += 1
                } else {
                    counts.disabled += 1
                }
                if coreRuntimeState(for: descriptor) == .blocked { counts.blocked += 1 }
            }
    }
}
