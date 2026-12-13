import SwiftUI

/// Settings → Audio: the complete app mixer with its options.
struct AppVolumeSettingsSection: View {
    @ObservedObject var store: AppVolumeStore
    @State private var thirdPartyMixer: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: L10n.string("appVolume.title", "Lautstärke pro App"), systemImage: "slider.vertical.3")
            Text(L10n.string(
                "appVolume.explanation",
                "Regle einzelne Apps lauter, leiser oder stumm. Die Einstellung gilt automatisch wieder, sobald die App erneut Ton ausgibt. Unveränderte Apps (100 %) spielen ohne Verzögerung direkt über macOS."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Toggle(L10n.string("appVolume.enabled", "Lautstärke pro App verwenden"), isOn: Binding(
                get: { store.isEnabledByUser },
                set: { store.setEnabled($0) }
            ))
            .accessibilityIdentifier("app-volume-enabled")

            Toggle(L10n.string("appVolume.allowBoost", "Verstärkung erlauben (bis 150 %)"), isOn: Binding(
                get: { store.settings.allowsBoost },
                set: { store.setAllowsBoost($0) }
            ))
            .help(L10n.string(
                "appVolume.allowBoost.help",
                "Erlaubt Pegel über 100 %. Ein weicher Begrenzer verhindert Übersteuern."
            ))
            .disabled(!store.isAvailable)
            .accessibilityIdentifier("app-volume-boost")

            Toggle(L10n.string("appVolume.menuBarItem", "Eigenes Symbol in der Menüleiste"), isOn: Binding(
                get: { store.settings.showsMenuBarItem },
                set: { store.setShowsMenuBarItem($0) }
            ))
            .help(L10n.string(
                "appVolume.menuBarItem.help",
                "Ein Klick auf das Symbol öffnet den Mixer direkt – ohne Einstellungen oder Hauptmenü."
            ))
            .disabled(!store.isAvailable)
            .accessibilityIdentifier("app-volume-menubar")

            if let thirdPartyMixer {
                Label(
                    L10n.format(
                        "appVolume.conflict",
                        "%@ ist installiert und regelt ebenfalls App-Lautstärken. Nutze für eine App nur einen der beiden Mixer, sonst multiplizieren sich die Pegel.",
                        thirdPartyMixer
                    ),
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            AppVolumeMixerView(store: store, isCompact: false)

            Text(L10n.string(
                "appVolume.privacy",
                "Für angepasste Apps greift DisplayPilot deren Ton über die macOS-Berechtigung „Systemaudio-Aufnahme“ ab und gibt ihn sofort wieder aus. Nichts wird aufgezeichnet, gespeichert oder übertragen."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear { thirdPartyMixer = AppVolumeStore.installedThirdPartyMixer() }
    }
}
