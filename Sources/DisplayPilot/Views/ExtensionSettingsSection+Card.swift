import SwiftUI

extension ExtensionSettingsSection {
    @ViewBuilder
    func extensionCard(_ descriptor: DisplayPilotExtensionDescriptor) -> some View {
        let state = settingsStore.settings.extensions.state(for: descriptor.id)
        let feature = DisplayPilotFeatureCatalog.featureDescriptor(for: descriptor)
        let productGate = toolboxProductGate(for: feature)
        let runtimeState = extensionRuntimeState(for: feature)
        let expanded = expansionBinding(for: feature.id)
        VStack(alignment: .leading, spacing: 10) {
            FeatureSummaryRow(
                descriptor: feature,
                runtime: runtimeState,
                isEnabled: enabledBinding(descriptor: descriptor),
                isExpanded: expanded,
                canToggle: productGate.allowsMutations,
                onConfigure: { expanded.wrappedValue = true }
            )
            FeatureAvailabilityNotice(
                descriptor: feature,
                runtime: runtimeState,
                settings: settingsStore.settings,
                permissions: permissionStates,
                issue: runtimeObservations[feature.id]?.issue ?? extensionIssue(for: descriptor.id),
                allowsMutations: productGate.allowsMutations
            )
            if expanded.wrappedValue {
                FeatureEnergyBadge(profile: feature.energyProfile)
                Group {
                    Divider()
                    FeatureRuntimeResourcesView(
                        descriptor: feature,
                        runtimeState: runtimeState,
                        observedResources: runtimeObservations[feature.id]?.resources
                    )
                    FeaturePermissionSummary(descriptor: feature)
                    FeatureRelationshipSummary(descriptor: feature, settings: settingsStore.settings)
                    ExtensionPermissionNotice(
                        descriptor: descriptor,
                        permissionStore: permissionStore,
                        inputSwitchStore: inputSwitchStore,
                        onPermissionsChanged: {
                            Task { await store.reconcile() }
                        }
                    )
                    commandRows(descriptor: descriptor, state: state, productGate: productGate)
                    if descriptor.id == .colorSampler {
                        ColorSamplerSettingsView(store: store, state: state)
                        ColorToolsSettingsView(store: store)
                    } else if descriptor.id == .screenTextCapture {
                        ScreenTextCaptureSettingsView(store: store, state: state)
                    } else if descriptor.id == .finderCutPaste {
                        FinderCutPasteSettingsView(
                            store: store,
                            runtimeState: store.runtimeStates[descriptor.id] ?? .inactive
                        )
                    } else if descriptor.id == .screenshotClipper {
                        ScreenshotClipperSettingsView(
                            store: store,
                            state: state,
                            openSettings: openSettings
                        )
                    } else if descriptor.id == .screenRecorder {
                        ScreenRecorderSettingsView(store: store)
                    }
                }
                .disabled(!productGate.allowsMutations)
                let actionLayout = featureCenterTextSize.usesStackedControls
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout())
                actionLayout {
                    Button {
                        openSettings(.diagnostics)
                    } label: {
                        Label(L10n.string("feature.openDiagnostics", "Diagnose"), systemImage: "stethoscope")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(featureCenterTextSize.usesStackedControls ? .regular : .small)
                    if !featureCenterTextSize.usesStackedControls { Spacer() }
                    if descriptor.capabilities.contains(.encryptedPersistence) {
                        Button(role: .destructive) {
                            guard toolboxProductGate(for: feature).allowsMutations else { return }
                            Task {
                                guard toolboxProductGate(for: feature).allowsMutations else { return }
                                await store.resetData(extensionID: descriptor.id)
                            }
                        } label: {
                            Label(L10n.string("extension.data.reset", "Lokale Daten löschen"), systemImage: "trash")
                        }
                        .buttonStyle(.borderless)
                        .controlSize(featureCenterTextSize.usesStackedControls ? .regular : .small)
                        .disabled(!productGate.allowsMutations)
                    }
                }
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.quaternary, lineWidth: 1)
        }
    }
}
