import SwiftUI

struct FeatureCenterToolbar: View {
    @Binding var presentation: FeatureCenterPresentation
    @Binding var textSize: FeatureCenterTextSize
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button { presentation.focusSearch() } label: {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("f", modifiers: .command)
                .accessibilityLabel(L10n.string("feature.search.focus", "Funktionen durchsuchen"))
                .help(L10n.string("feature.search.focusHelp", "Funktionen durchsuchen (⌘F)"))
                TextField(L10n.string("feature.search.placeholder", "Funktionen durchsuchen"), text: $presentation.query)
                    .textFieldStyle(.plain)
                    .focused($isSearchFocused)
                    .accessibilityIdentifier("feature-center-search")
                if !presentation.query.isEmpty {
                    Button {
                        presentation.query = ""
                        presentation.focusSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string("feature.search.clear", "Suche leeren"))
                    .accessibilityIdentifier("feature-center-search-clear")
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isSearchFocused ? Color.accentColor : .secondary.opacity(0.3), lineWidth: 1)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    categoryPicker
                    statusPicker
                    Spacer(minLength: 0)
                    FeatureCenterTextControls(textSize: $textSize)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { categoryPicker; statusPicker }
                        VStack(alignment: .leading, spacing: 8) { categoryPicker; statusPicker }
                    }
                    FeatureCenterTextControls(textSize: $textSize)
                }
            }
        }
        .featureCenterFont(.body)
        .onChange(of: presentation.searchFocusRequest) { isSearchFocused = true }
        .onChange(of: presentation.query) { presentation.revealSearch() }
        .onChange(of: presentation.category) { presentation.revealSearch() }
        .onChange(of: presentation.status) { presentation.revealSearch() }
    }

    private var categoryPicker: some View {
        HStack(spacing: 8) {
            Text(L10n.string("feature.filter.title", "Kategorie"))
            FeatureCenterNativePicker(
                selection: $presentation.category,
                options: [nil] + DisplayPilotFeatureCategory.allCases.map(Optional.some),
                accessibilityLabel: L10n.string("feature.filter.title", "Kategorie"),
                accessibilityIdentifier: "feature-center-filter"
            ) { $0?.title ?? L10n.string("feature.filter.all", "Alle") }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var statusPicker: some View {
        HStack(spacing: 8) {
            Text(L10n.string("feature.filter.status", "Zustand"))
            FeatureCenterNativePicker(
                selection: $presentation.status,
                options: FeatureCenterStatusFilter.allCases,
                accessibilityLabel: L10n.string("feature.filter.status", "Zustand"),
                accessibilityIdentifier: "feature-center-status-filter",
                title: { $0.title }
            )
            .fixedSize(horizontal: true, vertical: false)
        }
    }
}
