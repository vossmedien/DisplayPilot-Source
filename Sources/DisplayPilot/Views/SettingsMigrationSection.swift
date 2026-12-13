import SwiftUI

struct SettingsMigrationSection: View {
    @ObservedObject var windowSwitcherStore: WindowSwitcherStore
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var clipboardLibraryStore: ClipboardLibraryStore
    let openClipboardSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(
                title: L10n.string("migration.title", "Migration & Import"),
                systemImage: "tray.and.arrow.down"
            )

            Text(
                L10n.string(
                    "migration.subtitle",
                    "Übernimmt unterstützte Einstellungen und Organisationsdaten aus kompatiblen Apps. Importdaten bleiben lokal auf diesem Mac."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            WindowSwitcherAltTabMigrationCard(
                settings: windowSwitcherSettings,
                windowSwitcherStore: windowSwitcherStore
            )

            MoomMigrationCard(windowLayoutStore: windowLayoutStore)
            PasteMigrationCard(
                libraryStore: clipboardLibraryStore,
                openClipboardSettings: openClipboardSettings
            )
        }
    }

    private var windowSwitcherSettings: Binding<WindowSwitcherSettings> {
        Binding(
            get: { settingsStore.settings.windowSwitcher },
            set: { settingsStore.setWindowSwitcherSettings($0) }
        )
    }
}

private struct MoomMigrationCard: View {
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @State private var status: MoomRuntimeStatus?
    @State private var statusMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("migration.moom.title", "Moom-Layouts importieren"))
                .font(.subheadline.weight(.semibold))

            Text(
                L10n.string(
                    "migration.moom.description",
                    "Importiert gespeicherte Moom-Positionen als eigene Snap-Positionen und Moom-Snapshots als DisplayPilot-Fensterlayouts."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            runtimeStatusView

            HStack(spacing: 8) {
                Button {
                    importMoomPreferences()
                } label: {
                    Label(
                        L10n.string("migration.moom.importNow", "Moom-Layouts importieren"),
                        systemImage: "square.and.arrow.down"
                    )
                }

                Button {
                    refreshStatus()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help(L10n.string("migration.moom.refresh", "Importstatus aktualisieren"))
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear(perform: refreshStatus)
    }

    @ViewBuilder
    private var runtimeStatusView: some View {
        if let status {
            HStack(spacing: 10) {
                Image(systemName: status.hasImportablePreferences ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(status.hasImportablePreferences ? .green : .orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle(status))

                    Text(statusDetail(status))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
            .font(.caption)
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            Text(L10n.string("migration.moom.checking", "Moom-Importquelle wird geprüft."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func importMoomPreferences() {
        guard let result = MoomPreferenceImporter().importFromInstalledPreferences() else {
            statusMessage = L10n.string("migration.moom.empty", "Keine importierbaren Moom-Layouts gefunden.")
            refreshStatus()
            return
        }

        windowLayoutStore.importMoomPreferences(result)
        statusMessage = windowLayoutStore.lastMessage
        refreshStatus()
    }

    private func refreshStatus() {
        status = MoomPreferenceImporter().runtimeStatus()
    }

    private func statusTitle(_ status: MoomRuntimeStatus) -> String {
        guard status.isInstalled else {
            return L10n.string("migration.moom.notInstalled", "Moom ist nicht installiert.")
        }

        if let version = status.installedVersion, !version.isEmpty {
            return L10n.format("migration.moom.installedVersion", "Moom %@ gefunden", version)
        }

        return L10n.string("migration.moom.installed", "Moom ist installiert.")
    }

    private func statusDetail(_ status: MoomRuntimeStatus) -> String {
        status.hasImportablePreferences
            ? L10n.string("migration.moom.preferencesFound", "Importierbare Layouts gefunden")
            : L10n.string("migration.moom.preferencesMissing", "Keine importierbaren Layouts gefunden")
    }
}
