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
                        selectedSectionContent
                            .environment(\.settingsFeatureFocus, selectedFeatureID)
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
