import Foundation

@MainActor
final class PasteHistoryMigrationStore: ObservableObject {
    @Published private(set) var preview: PasteHistoryDiscoveryResult?
    @Published private(set) var isWorking = false
    @Published private(set) var message: String?
    @Published private(set) var errorMessage: String?

    private let libraryStore: ClipboardLibraryStore
    private let client: any PasteHistoryDiscovering
    private let connectionStore: any PasteMCPConnectionStoring
    private var previewedRequest: PasteHistoryImportRequest?
    private var previewExpirationTask: Task<Void, Never>?

    init(
        libraryStore: ClipboardLibraryStore,
        client: any PasteHistoryDiscovering = PasteMCPPinboardClient(),
        connectionStore: any PasteMCPConnectionStoring = PasteMCPKeychainConnectionStore()
    ) {
        self.libraryStore = libraryStore
        self.client = client
        self.connectionStore = connectionStore
    }

    func discover(
        startDate: Date,
        endDate: Date,
        maximumItemCount: Int,
        serverURL: String,
        bearerToken: String
    ) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        clearFeedback()
        defer { isWorking = false }
        do {
            guard libraryStore.settingsStore.settings.clipboard.canAccessHistory else {
                throw PastePinboardMigrationError.clipboardDisabled
            }
            let request = try PasteHistoryImportRequest(
                startDate: startDate,
                endDate: endDate,
                maximumItemCount: maximumItemCount
            )
            let connection = try await connectionForRequest(serverURL: serverURL, bearerToken: bearerToken)
            let discovered = try await client.history(using: connection, request: request)
            let result = try libraryStore.preparePasteHistoryPreview(discovered)
            try await connectionStore.save(connection)
            preview = result
            previewedRequest = request
            schedulePreviewExpiration(for: request)
            message = result.entries.isEmpty
                ? L10n.string("migration.paste.history.preview.empty", "Im gewählten Zeitraum wurden keine importierbaren Einträge gefunden.")
                : L10n.format(
                    "migration.paste.history.preview.found",
                    "%d Einträge gefunden. Noch wurde nichts importiert.",
                    result.entries.count
                )
            return true
        } catch {
            clearPreviewData()
            present(error)
            return false
        }
    }

    func importPreview() async {
        guard !isWorking else { return }
        isWorking = true
        clearFeedback()
        defer { isWorking = false }
        do {
            guard let preview, let request = previewedRequest else {
                throw PastePinboardMigrationError.historyNotPreviewed
            }
            let result = try await libraryStore.importPasteHistory(preview, request: request)
            clearPreviewData()
            message = L10n.format(
                "migration.paste.history.import.result",
                "%d importiert, %d Duplikate, %d durch Schutzregeln ausgelassen, %d fehlgeschlagen.",
                result.importedCount,
                result.duplicateCount,
                result.rejectedCount,
                result.failedCount
            )
        } catch {
            present(error)
        }
    }

    func invalidatePreview() {
        clearPreviewData()
        clearFeedback()
    }

    private func connectionForRequest(serverURL: String, bearerToken: String) async throws -> PasteMCPConnection {
        if !bearerToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return try PasteMCPConnection.validated(serverURL: serverURL, bearerToken: bearerToken)
        }
        guard let stored = try await connectionStore.load(),
              serverURL.isEmpty || serverURL == stored.serverURL.absoluteString
        else { throw PastePinboardMigrationError.connectionMissing }
        return stored
    }

    private func schedulePreviewExpiration(for request: PasteHistoryImportRequest) {
        previewExpirationTask?.cancel()
        previewExpirationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5 * 60))
            guard !Task.isCancelled, self?.previewedRequest == request else { return }
            self?.invalidatePreview()
        }
    }

    private func clearPreviewData() {
        previewExpirationTask?.cancel()
        previewExpirationTask = nil
        preview = nil
        previewedRequest = nil
    }

    private func clearFeedback() {
        message = nil
        errorMessage = nil
    }

    private func present(_ error: Error) {
        errorMessage = (error as? LocalizedError)?.errorDescription
            ?? L10n.string("migration.paste.history.error.generic", "Der Paste-Verlaufsimport ist fehlgeschlagen.")
        DisplayPilotLog.clipboard.error("Paste history migration failed without content disclosure")
    }
}
