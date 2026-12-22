import SwiftUI

struct CoreFeatureCard: View {
    @Environment(\.featureCenterTextSize) private var textSize
    let descriptor: DisplayPilotFeatureDescriptor
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    let runtimeState: DisplayPilotFeatureRuntimeDisplayState
    let runtimeIssue: String?
    var observedResources: Set<DisplayPilotFeatureRuntimeResource>? = nil
    let permissionStates: [PermissionKind: PermissionGrantState]
    @Binding var isExpanded: Bool
    let openSettings: (SettingsSection) -> Void
    let openFeatureSettings: (DisplayPilotFeatureDescriptor) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FeatureSummaryRow(
                descriptor: descriptor,
                runtime: runtimeState,
                isEnabled: enabledBinding,
                isExpanded: $isExpanded,
                onConfigure: { openFeatureSettings(descriptor) }
            )
            FeatureAvailabilityNotice(
                descriptor: descriptor,
                runtime: runtimeState,
                settings: settingsStore.settings,
                permissions: permissionStates,
                issue: runtimeIssue
            )
            if isExpanded {
                Divider()
                FeatureEnergyBadge(profile: descriptor.energyProfile)
                FeatureRuntimeResourcesView(descriptor: descriptor, runtimeState: runtimeState, observedResources: observedResources)
                FeaturePermissionSummary(descriptor: descriptor)
                FeatureRelationshipSummary(descriptor: descriptor, settings: settingsStore.settings)
                Button {
                    openSettings(.diagnostics)
                } label: {
                    Label(L10n.string("feature.openDiagnostics", "Diagnose"), systemImage: "stethoscope")
                }
                .buttonStyle(.borderless)
                .featureCenterFont(size: 11)
                .controlSize(textSize.usesStackedControls ? .regular : .small)
            }
        }
        .padding(12)
        .displayPilotAccessibleSurface(cornerRadius: 8)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { DisplayPilotFeatureCatalog.isConfiguredEnabled(descriptor, settings: settingsStore.settings) },
            set: { enabled in
                if enabled {
                    let dependencies = DisplayPilotFeatureCatalog.dependencyActivationOrder(
                        for: descriptor, settings: settingsStore.settings
                    )
                    for dependency in dependencies {
                        guard DisplayPilotFeatureCatalog.setEnabled(true, descriptor: dependency, settingsStore: settingsStore) else {
                            openFeatureSettings(dependency)
                            return
                        }
                    }
                }
                if !DisplayPilotFeatureCatalog.setEnabled(enabled, descriptor: descriptor, settingsStore: settingsStore) {
                    openFeatureSettings(descriptor)
                }
            }
        )
    }
}
