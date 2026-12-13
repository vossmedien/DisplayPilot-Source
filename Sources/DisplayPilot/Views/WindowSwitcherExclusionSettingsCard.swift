import AppKit
import SwiftUI

struct WindowSwitcherExclusionSettingsCard: View {
    @Binding var settings: WindowSwitcherSettings
    @State private var displayNames: [String: String] = [:]
    @State private var confirmsRemoveAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.string(
                    "windowSwitcher.exclusion.settings.title",
                    "Ausgeschlossene Apps und Fenster"
                ))
                .font(.subheadline.weight(.semibold))
                Text(L10n.string(
                    "windowSwitcher.exclusion.settings.detail",
                    "Blendet technische Fenster automatisch und ausgewählte Apps dauerhaft aus."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Toggle(
                L10n.string(
                    "windowSwitcher.exclusion.systemUtilities",
                    "System- und Hilfsfenster ausblenden"
                ),
                isOn: $settings.exclusions.hidesSystemUtilities
            )
            .help(L10n.string(
                "windowSwitcher.exclusion.systemUtilities.help",
                "Blendet nur bekannte technische Hilfsfenster aus; normale Systemfenster bleiben sichtbar."
            ))

            Divider()

            Text(L10n.string(
                "windowSwitcher.exclusion.manageApps",
                "Ausgeblendete Apps verwalten"
            ))
            .font(.caption.weight(.semibold))

            if excludedIdentifiers.isEmpty {
                Label(
                    L10n.string(
                        "windowSwitcher.exclusion.empty",
                        "Keine Apps dauerhaft ausgeblendet."
                    ),
                    systemImage: "checkmark.circle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                ForEach(excludedIdentifiers, id: \.self) { identifier in
                    excludedApplicationRow(identifier: identifier)
                }

                Button(role: .destructive) {
                    confirmsRemoveAll = true
                } label: {
                    Label(
                        L10n.string(
                            "windowSwitcher.exclusion.removeAll",
                            "Alle Ausschlüsse entfernen"
                        ),
                        systemImage: "trash"
                    )
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            }

            Text(L10n.string(
                "windowSwitcher.exclusion.session.detail",
                "Temporär ausgeblendete Fenster erscheinen nach einem Neustart von DisplayPilot wieder."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            DisclosureGroup(L10n.string(
                "windowSwitcher.exclusion.diagnostics",
                "Technische Klassifikation"
            )) {
                Text(L10n.string(
                    "windowSwitcher.exclusion.diagnostics.detail",
                    "Die Standardregeln gelten ausschließlich für die Mitteilungszentrale und den eindeutig identifizierten Cursor-Hilfsdienst. Unbekannte Fenster bleiben sichtbar."
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            }
            .font(.caption)
        }
        .toggleStyle(.switch)
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: excludedIdentifiers) {
            resolveApplicationMetadata()
        }
        .confirmationDialog(
            L10n.string(
                "windowSwitcher.exclusion.removeAll.confirm",
                "Alle dauerhaft ausgeblendeten Apps wieder zulassen?"
            ),
            isPresented: $confirmsRemoveAll
        ) {
            Button(
                L10n.string("windowSwitcher.exclusion.removeAll", "Alle Ausschlüsse entfernen"),
                role: .destructive
            ) {
                settings.exclusions.excludedBundleIdentifiers = []
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        }
    }

    private var excludedIdentifiers: [String] {
        settings.exclusions.normalized().excludedBundleIdentifiers
    }

    private func excludedApplicationRow(identifier: String) -> some View {
        let name = displayNames[identifier] ?? identifier
        return HStack(spacing: 9) {
            AppIconView(bundleIdentifier: identifier, size: 28)
            Text(name)
                .font(.caption)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                settings.exclusions.excludedBundleIdentifiers.removeAll { value in
                    WindowSwitcherExclusionSettings.normalizedBundleIdentifier(value) == identifier
                }
            } label: {
                Label(
                    L10n.string("windowSwitcher.exclusion.allowApp", "Wieder zulassen"),
                    systemImage: "eye"
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel(L10n.format(
                "windowSwitcher.exclusion.allowNamedApp.accessibility",
                "%@ wieder im Fensterwechsler anzeigen",
                name
            ))
        }
    }

    @MainActor
    private func resolveApplicationMetadata() {
        AppIconCache.shared.prewarm(bundleIdentifiers: excludedIdentifiers)
        displayNames = Dictionary(uniqueKeysWithValues: excludedIdentifiers.compactMap { identifier in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier),
                  let bundle = Bundle(url: url)
            else { return nil }
            let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            return name.map { (identifier, $0) }
        })
    }
}
