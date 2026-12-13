import SwiftUI

extension CommercialSettingsSection {
    var updateCard: some View {
        settingsCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: L10n.string("commercial.updates.title", "Updates"), systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                        Text(updateProvider.isAvailable
                             ? L10n.string("commercial.updates.directV2", "Vor jeder Sparkle-Prüfung wird eine kurze, releasegebundene Autorisierung geladen. Lizenzschlüssel und Sitzungstoken stehen nie in URLs.")
                             : L10n.string("commercial.updates.none", "Dieser Flavor verwendet keinen unabhängigen Updater."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if store.currentReleaseRequiresNewLicense {
                        Button(L10n.string(
                            "commercial.updates.downloadLastEligible",
                            "Letzte berechtigte Version laden"
                        )) {
                            Task { await store.downloadLastEligibleReleaseV2() }
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(!store.allowsSessionNetworkRequests || store.isWorking)
                        .accessibilityIdentifier("commercial-download-last-eligible")
                    } else {
                        Button(L10n.string("commercial.updates.check", "Nach Updates suchen")) {
                            updateProvider.checkForUpdates()
                        }
                        .buttonStyle(.glass)
                        .disabled(
                            !updateProvider.isAvailable ||
                            !store.allowsSessionNetworkRequests ||
                            !store.allowsUpdateChecks ||
                            store.isWorking
                        )
                        .accessibilityIdentifier("commercial-check-updates")
                    }
                }
                if updateProvider.isAvailable && !store.allowsUpdateChecks {
                    Label(
                        L10n.string(
                            "commercial.updates.perpetualRequired",
                            "Geschützte Updateprüfungen benötigen eine aktive Dauerlizenz. Der Trial und vorhandene lokale Daten bleiben davon unberührt."
                        ),
                        systemImage: "lock"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if let release = store.latestReleaseCatalog {
                    Divider()
                    Text(L10n.format(
                        "commercial.updates.latestV2",
                        "Öffentlicher Katalog: DisplayPilot %@ (Build %d)",
                        release.version,
                        release.build
                    ))
                        .font(.caption.weight(.semibold))
                    Text(updateEligibilityDetail(for: release))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
