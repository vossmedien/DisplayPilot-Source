import SwiftUI

struct ExtensionSettingsSection: View {
    @Environment(\.featureCenterTextSize) var featureCenterTextSize
    @ObservedObject var store: ExtensionPlatformStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var adaptiveDisplayStore: AdaptiveDisplayStore
    @ObservedObject var privacyGuardStore: PrivacyGuardStore
    @ObservedObject var systemHealthStore: SystemHealthStore
    @ObservedObject var alwaysAwakeStore: AlwaysAwakeStore
    @ObservedObject var clipboardCaptureStore: ClipboardCaptureStore
    @ObservedObject var recorderStore: RecorderWorkspaceStore
    @ObservedObject var commercialStateStore: CommercialStateStore
    let openSettings: (SettingsSection) -> Void
    let openFeatureSettings: (DisplayPilotFeatureDescriptor) -> Void
    @Binding var presentation: FeatureCenterPresentation
    @State var pendingEnableID: DisplayPilotExtensionID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FeatureCenterAccessBanner(
                currentTier: commercialStateStore.featureAccessTier,
                enforcesTierGates: commercialStateStore.enforcesFeatureTierGates
            )
            FeatureCenterStatusSummary(
                enabled: featureStatusCounts.enabled,
                disabled: featureStatusCounts.disabled,
                blocked: featureStatusCounts.blocked
            )
            FeatureCenterToolbar(
                presentation: $presentation,
                textSize: Binding(
                    get: { settingsStore.settings.featureCenterTextSize },
                    set: { settingsStore.setFeatureCenterTextSize($0) }
                )
            )

            LazyVStack(spacing: 10) {
                ForEach(filteredDescriptors) { descriptor in
                    if case .builtInExtension(let id) = descriptor.activationTarget,
                       let extensionDescriptor = store.descriptors.first(where: { $0.id == id }) {
                        extensionCard(extensionDescriptor)
                            .id(descriptor.id.rawValue)
                    } else {
                        CoreFeatureCard(
                            descriptor: descriptor,
                            settingsStore: settingsStore,
                            commercialStateStore: commercialStateStore,
                            runtimeState: coreRuntimeState(for: descriptor),
                            runtimeIssue: runtimeObservations[descriptor.id]?.issue,
                            observedResources: runtimeObservations[descriptor.id]?.resources,
                            permissionStates: permissionStates,
                            isExpanded: expansionBinding(for: descriptor.id),
                            openSettings: openSettings,
                            openFeatureSettings: openFeatureSettings
                        )
                        .id(descriptor.id.rawValue)
                    }
                }
            }
            .scrollTargetLayout()

            if filteredDescriptors.isEmpty {
                ContentUnavailableView {
                    Label(L10n.string("feature.search.empty.title", "Keine Funktionen gefunden"), systemImage: "magnifyingglass")
                        .featureCenterFont(.title3, weight: .semibold)
                } description: {
                    Text(L10n.string("feature.search.empty.detail", "Passe Suche, Kategorie oder Zustand an."))
                        .featureCenterFont(.body)
                } actions: {
                    Button {
                        presentation.resetFilters()
                    } label: {
                        Text(L10n.string("feature.search.reset", "Suche und Filter zurücksetzen"))
                            .featureCenterFont(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("feature-center-reset-filters")
                }
                .frame(maxWidth: .infinity, minHeight: 140)
            }

            if let error = store.lastError {
                StatusMessageView(message: error.message, style: .error)
                    .contextMenu {
                        Button(L10n.string("common.copy", "Kopieren")) {
                            Task {
                                do {
                                    try await ClipboardCopyCenter.shared.copyGeneratedText(
                                        error.message,
                                        title: L10n.string("extension.error.copyTitle", "Erweiterungsfehler")
                                    )
                                } catch {
                                    DisplayPilotLog.clipboard.error("Extension error copy failed without content disclosure")
                                }
                            }
                        }
                    }
            }
        }
        .alert(
            L10n.string("extension.enable.title", "Erweiterung aktivieren?"),
            isPresented: Binding(
                get: { pendingEnableID != nil },
                set: { if !$0 { pendingEnableID = nil } }
            )
        ) {
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {
                pendingEnableID = nil
            }
            Button(L10n.string("extension.enable.confirm", "Aktivieren")) {
                confirmPendingEnable()
            }
            .disabled(!canConfirmPendingEnable)
        } message: {
            Text(capabilityDisclosure)
        }
        .onAppear {
            permissionStore.refresh(inputSwitchStore: inputSwitchStore)
            Task { await store.reconcile() }
        }
    }
}
