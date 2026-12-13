import SwiftUI

extension MenuBarControlSettingsSection {
    var managedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: L10n.string("menuBar.hiddenSection.title", "Versteckter Bereich"),
                systemImage: "eye.slash"
            )

            Toggle(
                L10n.string("menuBar.hiddenSection.enable", "Echten macOS-Bereich zum Verbergen verwenden"),
                isOn: Binding(
                    get: { store.configuration.usesManagedHiddenSection },
                    set: { store.setUsesManagedHiddenSection($0) }
                )
            )
            .toggleStyle(.switch)
            .accessibilityIdentifier("menu-bar-managed-section-enabled")

            if store.configuration.usesManagedHiddenSection {
                HStack(spacing: 8) {
                    Button {
                        store.setManagedSectionExpandedByUser(!store.isManagedSectionExpanded)
                    } label: {
                        Label(
                            store.isManagedSectionExpanded
                                ? L10n.string("menuBar.hiddenSection.collapse", "Symbole verbergen")
                                : L10n.string("menuBar.hiddenSection.expand", "Symbole anzeigen"),
                            systemImage: store.isManagedSectionExpanded ? "chevron.left" : "chevron.right"
                        )
                    }
                    .buttonStyle(.glass)
                    .disabled(!store.hasDiscoveredManagedItems)
                    .accessibilityIdentifier("menu-bar-managed-section-toggle")

                    Toggle(
                        L10n.string("menuBar.hiddenSection.autoCollapse", "Automatisch wieder verbergen"),
                        isOn: Binding(
                            get: { store.configuration.automaticallyCollapses },
                            set: { store.setAutomaticallyCollapses($0) }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("menu-bar-managed-section-auto-collapse")
                }

                Text(L10n.string(
                    "menuBar.hiddenSection.commandDrag",
                    "Statussymbole können wie gewohnt mit gedrückter Command-Taste links von der DisplayPilot-Trennlinie gezogen werden. Eine Zuweisung versucht diesen Schritt automatisch. Per Wahltaste-Klick auf DisplayPilot werden die Symbole ein- oder ausgeblendet."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    var shelfSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: L10n.string("menuBar.shelf.title", "Display-Ablagen"),
                systemImage: "rectangle.topthird.inset.filled"
            )
            Toggle(
                L10n.string("menuBar.shelf.enable", "Monitorabhängige Statussymbole anzeigen"),
                isOn: Binding(
                    get: { store.configuration.showsDisplayShelves },
                    set: { store.setShowsDisplayShelves($0) }
                )
            )
            .toggleStyle(.switch)

            if store.displays.contains(where: \.hasNotch) {
                Toggle(
                    L10n.string("menuBar.shelf.notch", "Freien Bereich links von der MacBook-Notch verwenden"),
                    isOn: Binding(
                        get: { store.configuration.showsShelfLeftOfNotch },
                        set: { store.setShowsShelfLeftOfNotch($0) }
                    )
                )
                .toggleStyle(.checkbox)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { displayLabels }
                VStack(alignment: .leading, spacing: 6) { displayLabels }
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var displayLabels: some View {
        ForEach(store.displays) { display in
            Label(display.name, systemImage: display.hasNotch ? "macbook" : "display")
                .font(.caption)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.regularMaterial, in: Capsule())
                .help(display.name)
        }
    }
}
