import SwiftUI

struct ClipboardSensitiveHistoryControls: View {
    @ObservedObject var libraryStore: ClipboardLibraryStore
    var deletesFromSyncedHistory: Bool
    @State private var pendingDeletion: ClipboardSensitiveHistoryScanResult?
    @State private var resultMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(
                    L10n.string("clipboard.history.sensitive.title", "Gespeicherten Verlauf prüfen"),
                    systemImage: "checkmark.shield"
                )
                Spacer(minLength: 8)
                Button(L10n.string("clipboard.history.sensitive.scan", "Auf Geheimnisse prüfen")) {
                    scan()
                }
                .disabled(libraryStore.isPerformingAction)
            }
            if let resultMessage {
                Text(resultMessage)
                    .foregroundStyle(.secondary)
            }
        }
        .confirmationDialog(
            deletionTitle,
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.string("clipboard.history.sensitive.delete", "Treffer löschen"), role: .destructive) {
                guard let result = pendingDeletion else { return }
                pendingDeletion = nil
                delete(result)
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text(deletionDetail)
        }
    }

    private var deletionTitle: String {
        guard let pendingDeletion else { return "" }
        return L10n.format(
            "clipboard.history.sensitive.question",
            "%d mögliche Geheimnisse löschen?",
            pendingDeletion.matchedItemCount
        )
    }

    private var deletionDetail: String {
        if deletesFromSyncedHistory {
            return L10n.string(
                "clipboard.history.sensitive.detail.synced",
                "Die erkannten Einträge werden einschließlich Vorschaudaten lokal und auf synchronisierten Macs gelöscht. Inhalte werden nicht angezeigt oder protokolliert."
            )
        }
        return L10n.string(
            "clipboard.history.sensitive.detail",
            "Die erkannten Einträge werden einschließlich verschlüsselter Vorschaudaten von diesem Mac gelöscht. Inhalte werden nicht angezeigt oder protokolliert."
        )
    }

    private func scan() {
        resultMessage = nil
        Task {
            do {
                let result = try await libraryStore.scanHistoryForSensitiveContent()
                guard result.matchedItemCount > 0 else {
                    resultMessage = L10n.format(
                        "clipboard.history.sensitive.clean",
                        "%d Einträge geprüft, keine möglichen Geheimnisse gefunden.",
                        result.scannedItemCount
                    )
                    return
                }
                pendingDeletion = result
            } catch {
                resultMessage = L10n.string(
                    "clipboard.history.sensitive.failed",
                    "Der gespeicherte Verlauf konnte nicht geprüft werden."
                )
                DisplayPilotLog.clipboard.error("Sensitive clipboard history scan failed without content disclosure")
            }
        }
    }

    private func delete(_ result: ClipboardSensitiveHistoryScanResult) {
        Task {
            do {
                let cleanup = try await libraryStore.deleteSensitiveHistory(result)
                resultMessage = L10n.format(
                    "clipboard.history.sensitive.deleted",
                    "%d erkannte Einträge gelöscht.",
                    cleanup.removedItemCount
                )
            } catch {
                resultMessage = L10n.string(
                    "clipboard.history.sensitive.deleteFailed",
                    "Die erkannten Einträge konnten nicht gelöscht werden."
                )
                DisplayPilotLog.clipboard.error("Sensitive clipboard history deletion failed without content disclosure")
            }
        }
    }
}
