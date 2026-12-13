import SwiftUI

extension SettingsView {
    var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            if selectedFeatureID != nil {
                featureBackButton
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        SettingsDetailHeader(section: activeSection)
                            .id(SettingsFeatureFocus.sectionTop)
                        if activeSectionRequiresProductAccess {
                            SettingsProductAccessNotice { navigate(to: .license) }
                        }
                        selectedSectionContent
                            .environment(\.settingsFeatureFocus, selectedFeatureID)
                            .disabled(
                                (!commercialStateStore.allowsApplicationRuntime && activeSection != .license) ||
                                    activeSectionRequiresProductAccess
                            )
                    }
                    .featureCenterFont(.body)
                    .environment(
                        \.featureCenterTextSize,
                        activeSection == .extensions ? settingsStore.settings.featureCenterTextSize : .standard
                    )
                    .padding(24)
                    .frame(maxWidth: 960, alignment: .topLeading)
                }
                .scrollPosition(id: featureScrollPosition, anchor: .top)
                .accessibilityIdentifier("settings-detail-\(activeSection.rawValue)")
                .onChange(of: featureCenterPresentation.searchRevealRequest) {
                    guard activeSection == .extensions else { return }
                    // Clearing a scroll-position binding keeps the current offset.
                    // Explicit search intent must reveal its controls; returning
                    // from settings must still restore the selected module.
                    proxy.scrollTo(SettingsFeatureFocus.sectionTop, anchor: .top)
                }
                .task(id: selectedFeatureID) {
                    if let selectedFeatureID {
                        await Task.yield()
                        proxy.scrollTo(SettingsFeatureFocus.anchor(for: selectedFeatureID), anchor: .top)
                    }
                }
            }
        }
        .id(activeSection)
        .navigationTitle(activeSection.title)
    }

    private var featureBackButton: some View {
        Button { navigate(to: .extensions) } label: {
            Label(L10n.string("feature.back", "Zurück zu Funktionen"), systemImage: "chevron.left")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .accessibilityIdentifier("feature-center-back")
    }

    private var featureScrollPosition: Binding<String?> {
        Binding(
            get: { activeSection == .extensions ? featureCenterPresentation.scrollTargetID : nil },
            set: { value in
                if activeSection == .extensions { featureCenterPresentation.scrollTargetID = value }
            }
        )
    }
}

struct SettingsProductAccessNotice: View {
    let onOpenLicense: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "lock.trianglebadge.exclamationmark")
                .foregroundStyle(.orange)
            Text(L10n.string(
                "commercial.productActions.disabled",
                "Diese Einstellungen bleiben sichtbar, aber Änderungen und Produktaktionen benötigen einen aktiven Trial oder eine Lizenz."
            ))
            .featureCenterFont(.callout)
            Spacer(minLength: 12)
            Button(L10n.string("commercial.productActions.openLicense", "Lizenz öffnen")) {
                onOpenLicense()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(12)
        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
}
