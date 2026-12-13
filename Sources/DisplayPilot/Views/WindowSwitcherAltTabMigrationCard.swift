import SwiftUI

struct WindowSwitcherAltTabMigrationCard: View {
    @Binding var settings: WindowSwitcherSettings
    @ObservedObject var windowSwitcherStore: WindowSwitcherStore
    @State private var altTabStatus: AltTabRuntimeStatus?
    @State private var altTabStatusMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("windowSwitcher.altTabMigration", "Import aus bestehendem Fensterwechsler"))
                .font(.subheadline.weight(.semibold))

            altTabRuntimeStatusView

            if let summary = settings.importedAltTabPreferences {
                Text(
                    L10n.format(
                        "windowSwitcher.altTabMigration.imported",
                        "Importiert: %@",
                        summary.importedKeys.joined(separator: ", ")
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text(L10n.string("windowSwitcher.altTabMigration.empty", "Noch keine Einstellungen importiert."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                importAltTabPreferences()
            } label: {
                Label(
                    L10n.string("windowSwitcher.altTabMigration.importNow", "AltTab-Einstellungen importieren"),
                    systemImage: "square.and.arrow.down"
                )
            }

            if let altTabStatusMessage {
                Text(altTabStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear(perform: refreshAltTabStatus)
    }

    @ViewBuilder
    private var altTabRuntimeStatusView: some View {
        if let status = altTabStatus {
            HStack(spacing: 10) {
                Image(systemName: status.isRunning ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(status.isRunning ? .orange : .green)

                VStack(alignment: .leading, spacing: 2) {
                    Text(altTabStatusTitle(status))
                    Text(altTabStatusDetail(status))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if status.isRunning {
                    Button {
                        terminateAltTabNow()
                    } label: {
                        Label(
                            L10n.string("windowSwitcher.altTab.quit", "Bestehenden Fensterwechsler beenden"),
                            systemImage: "xmark.circle"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    refreshAltTabStatus()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help(L10n.string("windowSwitcher.altTab.refresh", "Importstatus aktualisieren"))
            }
            .font(.caption)
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            Text(L10n.string("windowSwitcher.altTab.checking", "Importquelle wird geprüft."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func importAltTabPreferences() {
        if let imported = AltTabPreferenceImporter().importFromInstalledPreferences(baseSettings: settings) {
            windowSwitcherStore.setSettings(imported.settings)
            altTabStatusMessage = L10n.string(
                "windowSwitcher.altTab.importedAgain",
                "Einstellungen wurden importiert."
            )
        } else {
            altTabStatusMessage = L10n.string(
                "windowSwitcher.altTab.importFailed",
                "Keine importierbaren Einstellungen gefunden."
            )
        }
        refreshAltTabStatus()
    }

    private func refreshAltTabStatus() {
        altTabStatus = AltTabPreferenceImporter().runtimeStatus()
    }

    private func terminateAltTabNow() {
        let didRequestTermination = AltTabPreferenceImporter().terminateRunningAltTab()
        altTabStatusMessage = didRequestTermination
            ? L10n.string("windowSwitcher.altTab.terminateRequested", "Bestehender Fensterwechsler wird beendet.")
            : L10n.string("windowSwitcher.altTab.terminateNone", "Kein bestehender Fensterwechsler läuft aktuell.")
        refreshAltTabStatus()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            refreshAltTabStatus()
        }
    }

    private func altTabStatusTitle(_ status: AltTabRuntimeStatus) -> String {
        guard status.isInstalled else {
            return L10n.string("windowSwitcher.altTab.notInstalled", "Importquelle ist nicht installiert.")
        }

        if let version = status.installedVersion, !version.isEmpty {
            return L10n.format("windowSwitcher.altTab.installedVersion", "Version %@ als Importquelle gefunden", version)
        }

        return L10n.string("windowSwitcher.altTab.installed", "Importquelle ist installiert.")
    }

    private func altTabStatusDetail(_ status: AltTabRuntimeStatus) -> String {
        let runningText = status.isRunning
            ? L10n.plural(
                "windowSwitcher.altTab.running",
                count: status.runningInstanceCount,
                zero: "Keine laufende Instanz",
                one: "Läuft: eine Instanz",
                other: "Läuft: %d Instanzen"
            )
            : L10n.string("windowSwitcher.altTab.notRunning", "Läuft nicht")
        let preferencesText = status.hasImportablePreferences
            ? L10n.string("windowSwitcher.altTab.preferencesFound", "Importierbare Einstellungen gefunden")
            : L10n.string("windowSwitcher.altTab.preferencesMissing", "Keine importierbaren Einstellungen gefunden")
        return "\(runningText) - \(preferencesText)"
    }
}
