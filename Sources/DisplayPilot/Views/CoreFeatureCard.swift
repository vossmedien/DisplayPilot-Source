import SwiftUI

struct CoreFeatureCard: View {
    @Environment(\.featureCenterTextSize) private var textSize
    let descriptor: DisplayPilotFeatureDescriptor
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var commercialStateStore: CommercialStateStore
    let runtimeState: DisplayPilotFeatureRuntimeDisplayState
    let runtimeIssue: String?
    var observedResources: Set<DisplayPilotFeatureRuntimeResource>? = nil
    let permissionStates: [PermissionKind: PermissionGrantState]
    @Binding var isExpanded: Bool
    let openSettings: (SettingsSection) -> Void
    let openFeatureSettings: (DisplayPilotFeatureDescriptor) -> Void

    private var productGate: FeatureToolboxProductGate { productGate(for: descriptor) }

    private func productGate(for descriptor: DisplayPilotFeatureDescriptor) -> FeatureToolboxProductGate {
        FeatureToolboxProductGate(
            allowsApplicationRuntime: commercialStateStore.allowsApplicationRuntime,
            allowsProductActions: commercialStateStore.allowsProductActions,
            accessState: commercialStateStore.featureAccessState(for: descriptor)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FeatureSummaryRow(
                descriptor: descriptor,
                runtime: runtimeState,
                isEnabled: enabledBinding,
                isExpanded: $isExpanded,
                canToggle: productGate.allowsMutations,
                onConfigure: { openFeatureSettings(descriptor) }
            )
            FeatureAvailabilityNotice(
                descriptor: descriptor,
                runtime: runtimeState,
                settings: settingsStore.settings,
                permissions: permissionStates,
                issue: runtimeIssue,
                allowsMutations: productGate.allowsMutations
            )
            if isExpanded {
                Divider()
                FeatureEnergyBadge(profile: descriptor.energyProfile)
                FeatureRuntimeResourcesView(descriptor: descriptor, runtimeState: runtimeState, observedResources: observedResources)
                FeaturePermissionSummary(descriptor: descriptor)
                FeatureRelationshipSummary(descriptor: descriptor, settings: settingsStore.settings)
                if commercialStateStore.enforcesFeatureTierGates {
                    FeatureTierBadge(
                        requiredTier: descriptor.minimumTier,
                        currentTier: commercialStateStore.featureAccessTier,
                        accessState: commercialStateStore.featureAccessState(for: descriptor)
                    )
                }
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
                guard productGate.allowsMutations else { return }
                if enabled {
                    let dependencies = DisplayPilotFeatureCatalog.dependencyActivationOrder(
                        for: descriptor, settings: settingsStore.settings
                    )
                    guard dependencies.allSatisfy({ productGate(for: $0).allowsMutations }) else { return }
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
