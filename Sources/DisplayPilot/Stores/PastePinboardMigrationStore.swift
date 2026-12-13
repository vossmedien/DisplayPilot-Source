import Foundation

@MainActor
final class PastePinboardMigrationStore: ObservableObject {
    @Published var serverURL = ""
    @Published var bearerToken = ""
    @Published private(set) var pinboards: [PastePinboardDescriptor] = []
    @Published private(set) var hasStoredConnection = false
    @Published private(set) var isWorking = false
    @Published private(set) var message: String?
    @Published private(set) var errorMessage: String?

    var declaredItemCount: Int { pinboards.reduce(0) { $0 + $1.itemCount } }

    private let libraryStore: ClipboardLibraryStore
    private let client: any PastePinboardDiscovering
    private let connectionStore: any PasteMCPConnectionStoring

    init(
        libraryStore: ClipboardLibraryStore,
        client: any PastePinboardDiscovering = PasteMCPPinboardClient(),
        connectionStore: any PasteMCPConnectionStoring = PasteMCPKeychainConnectionStore()
    ) {
        self.libraryStore = libraryStore
        self.client = client
        self.connectionStore = connectionStore
    }

    func start() async {
        do {
            guard let connection = try await connectionStore.load() else { return }
            hasStoredConnection = true
            serverURL = connection.serverURL.absoluteString
            bearerToken = ""
        } catch {
            present(error)
        }
    }

    func discover() async {
        guard !isWorking else { return }
        isWorking = true
        message = nil
        errorMessage = nil
        defer { isWorking = false }
        do {
            let connection = try await connectionForRequest()
            let values = try await client.pinboards(using: connection)
            try await connectionStore.save(connection)
            hasStoredConnection = true
            serverURL = connection.serverURL.absoluteString
            bearerToken = ""
            pinboards = values
            message = values.isEmpty
                ? L10n.string("migration.paste.preview.empty", "Paste enthält keine Pinnwände.")
                : L10n.plural(
                    "migration.paste.preview.found",
                    count: values.count,
                    zero: "Keine Pinnwände gefunden. Noch wurde nichts importiert.",
                    one: "Eine Pinnwand gefunden. Noch wurde nichts importiert.",
                    other: "%d Pinnwände gefunden. Noch wurde nichts importiert."
                )
        } catch {
            pinboards = []
            present(error)
        }
    }

    func importPinboards() async {
        guard !pinboards.isEmpty, !isWorking else { return }
        isWorking = true
        message = nil
        errorMessage = nil
        defer { isWorking = false }
        do {
            let connection = try await connectionForRequest()
            let folderResult = try await libraryStore.importPastePinboards(pinboards)
            let discovery = try await client.pinboardContents(in: pinboards, using: connection)
            let itemResult = try await libraryStore.importPastePinboardContents(
                discovery,
                pinboards: pinboards
            )
            let failedCount = itemResult.failedCount
                + discovery.failedItemCount
                + discovery.malformedCount
            message = L10n.format(
                "migration.paste.import.complete",
                "%d Ordner bereit (%d neu, %d aktualisiert, %d vorhanden). %d Einträge importiert, %d bereits vorhanden, %d durch Schutzregeln ausgelassen, %d fehlgeschlagen.",
                pinboards.count,
                folderResult.importedCount,
                folderResult.updatedCount,
                folderResult.skippedCount,
                itemResult.importedCount,
                itemResult.duplicateCount,
                itemResult.rejectedCount,
                failedCount
            )
            if discovery.truncatedPinboardCount > 0 {
                message?.append(" ")
                message?.append(L10n.format(
                    "migration.paste.import.partial",
                    "Paste konnte %d Ordner nicht vollständig liefern (%d von %d Zuordnungen gelesen).",
                    discovery.truncatedPinboardCount,
                    discovery.discoveredMembershipCount,
                    discovery.expectedMembershipCount
                ))
            }
        } catch {
            present(error)
        }
    }

    func removeConnection() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await connectionStore.remove()
            hasStoredConnection = false
            serverURL = ""
            bearerToken = ""
            pinboards = []
            message = L10n.string("migration.paste.connection.removed", "Gespeicherte Paste-Verbindung entfernt.")
            errorMessage = nil
        } catch {
            present(error)
        }
    }

    private func connectionForRequest() async throws -> PasteMCPConnection {
        if !bearerToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return try PasteMCPConnection.validated(serverURL: serverURL, bearerToken: bearerToken)
        }
        guard let stored = try await connectionStore.load(),
              serverURL.isEmpty || serverURL == stored.serverURL.absoluteString
        else { throw PastePinboardMigrationError.connectionMissing }
        return stored
    }

    private func present(_ error: Error) {
        errorMessage = (error as? LocalizedError)?.errorDescription
            ?? L10n.string("migration.paste.error.generic", "Der Paste-Pinnwandimport ist fehlgeschlagen.")
        DisplayPilotLog.clipboard.error("Paste pinboard migration failed without content disclosure")
    }
}
