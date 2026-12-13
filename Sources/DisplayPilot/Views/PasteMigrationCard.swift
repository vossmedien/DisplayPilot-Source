import SwiftUI

struct PasteMigrationCard: View {
    let openClipboardSettings: () -> Void
    @StateObject private var migrationStore: PastePinboardMigrationStore
    @StateObject private var historyStore: PasteHistoryMigrationStore
    @State private var status: PasteMigrationStatus?
    @State private var confirmsPinboardImport = false

    init(libraryStore: ClipboardLibraryStore, openClipboardSettings: @escaping () -> Void) {
        self.openClipboardSettings = openClipboardSettings
        _migrationStore = StateObject(
            wrappedValue: PastePinboardMigrationStore(libraryStore: libraryStore)
        )
        _historyStore = StateObject(
            wrappedValue: PasteHistoryMigrationStore(libraryStore: libraryStore)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Text(L10n.string(
                "migration.paste.detail",
                "Übernimm Pinnwände inklusive ihrer Einträge und optional einen klar begrenzten Zeitraum des übrigen Verlaufs. Beide Importe werden getrennt geprüft und bestätigt."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if let status {
                Label(statusTitle(status), systemImage: status.isInstalled ? "checkmark.circle.fill" : "xmark.circle")
                    .font(.caption)
                    .foregroundStyle(status.isInstalled ? .green : .secondary)
            }

            setupGuide
            connectionFields
            actionButtons
            preview
            feedback
            PasteHistoryMigrationSection(
                store: historyStore,
                hasStoredConnection: migrationStore.hasStoredConnection,
                serverURL: migrationStore.serverURL,
                bearerToken: migrationStore.bearerToken,
                onConnectionStored: { await migrationStore.start() }
            )
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task {
            refresh()
            await migrationStore.start()
        }
        .confirmationDialog(
            L10n.string("migration.paste.pinboards.confirm.title", "Pinnwände und Einträge importieren?"),
            isPresented: $confirmsPinboardImport,
            titleVisibility: .visible
        ) {
            Button(L10n.string("migration.paste.import", "Ordner und Einträge importieren")) {
                Task { await migrationStore.importPinboards() }
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(L10n.string(
                "migration.paste.pinboards.confirm.detail",
                "DisplayPilot liest die Einträge lokal über Paste-MCP, verschlüsselt sie und übernimmt ihre Ordnerzuordnung. Aktive Passwort-, Größen- und App-Schutzregeln bleiben erhalten."
            ))
        }
    }

    private var header: some View {
        HStack {
            Label(L10n.string("migration.paste.title", "Paste-Import"), systemImage: "arrow.down.doc")
                .font(.subheadline.weight(.semibold))
            Spacer()
            if migrationStore.hasStoredConnection {
                Label(L10n.string("migration.paste.connected", "Lokal verbunden"), systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else if let status {
                Text(status.isRunning
                     ? L10n.string("migration.paste.running", "Läuft")
                     : L10n.string("migration.paste.notRunning", "Beendet"))
                    .font(.caption)
                    .foregroundStyle(status.isRunning ? .green : .secondary)
            }
        }
    }

    private var setupGuide: some View {
        VStack(alignment: .leading, spacing: 5) {
            migrationStep(1, L10n.string(
                "migration.paste.step.mcp",
                "In Paste: Einstellungen → MCP & KI-Tools → MCP aktivieren"
            ))
            migrationStep(2, L10n.string(
                "migration.paste.step.custom",
                "„KI-Tool verbinden“ → „Eigenes Tool“ wählen und URL sowie Schlüssel kopieren"
            ))
            migrationStep(3, L10n.string(
                "migration.paste.step.preview",
                "Hier Ordner samt Einträgen oder einen gewählten Verlaufszeitraum prüfen und anschließend importieren"
            ))
        }
    }

    @ViewBuilder
    private var connectionFields: some View {
        if !migrationStore.hasStoredConnection {
            TextField(
                L10n.string("migration.paste.serverURL", "Lokale Server-URL"),
                text: $migrationStore.serverURL
            )
            .textFieldStyle(.roundedBorder)
            SecureField(
                L10n.string("migration.paste.token", "Zugriffsschlüssel"),
                text: $migrationStore.bearerToken
            )
            .textFieldStyle(.roundedBorder)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button {
                PasteMigrationInspector().openPaste()
            } label: {
                Label(L10n.string("migration.paste.openPaste", "Paste öffnen"), systemImage: "arrow.up.forward.app")
            }
            .disabled(status?.isInstalled != true)

            Button {
                Task { await migrationStore.discover() }
            } label: {
                Label(L10n.string("migration.paste.preview", "Pinnwände prüfen"), systemImage: "checklist")
            }
            .disabled(migrationStore.isWorking || status?.isInstalled != true)

            Button(action: openClipboardSettings) {
                Label(L10n.string("migration.paste.openClipboard", "Zwischenablage"), systemImage: "gearshape")
            }

            Spacer(minLength: 0)
            if migrationStore.hasStoredConnection {
                Button(L10n.string("migration.paste.disconnect", "Trennen"), role: .destructive) {
                    Task { await migrationStore.removeConnection() }
                }
                .buttonStyle(.borderless)
            }
            Button { refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help(L10n.string("migration.paste.refresh", "Status aktualisieren"))
        }
    }

    @ViewBuilder
    private var preview: some View {
        if !migrationStore.pinboards.isEmpty {
            Divider()
            HStack {
                Text(L10n.format(
                    "migration.paste.preview.count",
                    "%d Pinnwände mit %d Einträgen werden übernommen",
                    migrationStore.pinboards.count,
                    migrationStore.declaredItemCount
                ))
                .font(.caption.weight(.semibold))
                Spacer()
                Button {
                    confirmsPinboardImport = true
                } label: {
                    Label(
                        L10n.string("migration.paste.import", "Ordner und Einträge importieren"),
                        systemImage: "square.and.arrow.down"
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(migrationStore.isWorking)
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 140, maximum: 240), spacing: 6)],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(migrationStore.pinboards) { pinboard in
                    Label(pinboard.name, systemImage: "folder.fill")
                        .font(.caption)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private var feedback: some View {
        if migrationStore.isWorking {
            ProgressView().controlSize(.small)
        }
        if let message = migrationStore.message {
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        }
        if let error = migrationStore.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    private func migrationStep(_ number: Int, _ title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(number.formatted()).monospacedDigit().foregroundStyle(.secondary)
            Text(title)
        }
        .font(.caption)
    }

    private func statusTitle(_ status: PasteMigrationStatus) -> String {
        guard status.isInstalled else { return L10n.string("migration.paste.notInstalled", "Paste ist nicht installiert.") }
        guard let version = status.installedVersion else { return L10n.string("migration.paste.installed", "Paste ist installiert.") }
        return L10n.format("migration.paste.version", "Paste %@ gefunden", version)
    }

    private func refresh() { status = PasteMigrationInspector().status() }
}
