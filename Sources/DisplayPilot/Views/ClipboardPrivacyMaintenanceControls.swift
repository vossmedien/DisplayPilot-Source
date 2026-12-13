import SwiftUI

struct ClipboardPrivacyMaintenanceControls: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var libraryStore: ClipboardLibraryStore
    @State private var pendingDeletionMinutes: Int?
    @State private var deletionResult: String?

    private var settings: ClipboardSettings { settingsStore.settings.clipboard }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            pauseControls
            Divider()
            HStack(spacing: 8) {
                Label(
                    L10n.string("clipboard.history.deleteRecent", "Letzten Verlauf löschen"),
                    systemImage: "clock.arrow.circlepath"
                )
                Spacer(minLength: 8)
                if libraryStore.isPerformingAction { ProgressView().controlSize(.small) }
                deletionMenu
            }
            if let deletionResult {
                Text(deletionResult)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            ClipboardSensitiveHistoryControls(
                libraryStore: libraryStore,
                deletesFromSyncedHistory: settings.isSyncEnabled && settings.syncsHistory
            )
        }
        .font(.caption)
        .confirmationDialog(
            deletionTitle,
            isPresented: Binding(
                get: { pendingDeletionMinutes != nil },
                set: { if !$0 { pendingDeletionMinutes = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.string("clipboard.history.deleteConfirm", "Unwiderruflich löschen"), role: .destructive) {
                guard let minutes = pendingDeletionMinutes else { return }
                pendingDeletionMinutes = nil
                deleteHistory(minutes: minutes)
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {
                pendingDeletionMinutes = nil
            }
        } message: {
            Text(deletionDetail)
        }
    }

    private var pauseControls: some View {
        HStack(spacing: 8) {
            if let pausedUntil = settings.pausedUntil, pausedUntil > Date() {
                Label(pauseStatus, systemImage: "pause.fill")
                Spacer(minLength: 8)
                Button(L10n.string("clipboard.pause.resume", "Fortsetzen")) {
                    settingsStore.updateClipboardSettings { $0.pausedUntil = nil }
                }
            } else {
                Label(L10n.string("clipboard.pause.ready", "Erfassung läuft"), systemImage: "record.circle")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Menu(L10n.string("clipboard.pause.action", "Pausieren")) {
                    pauseButton(minutes: 5, key: "clipboard.pause.5min", fallback: "5 Minuten")
                    pauseButton(minutes: 30, key: "clipboard.pause.30min", fallback: "30 Minuten")
                    pauseButton(minutes: 60, key: "clipboard.pause.1hour", fallback: "1 Stunde")
                    Divider()
                    Button(L10n.string("clipboard.pause.unlimited", "Unbegrenzt")) {
                        settingsStore.updateClipboardSettings { $0.pausedUntil = .distantFuture }
                    }
                }
            }
        }
    }

    private var deletionMenu: some View {
        Menu(L10n.string("clipboard.history.deleteChoose", "Zeitraum")) {
            deleteButton(minutes: 5, key: "clipboard.history.last5", fallback: "Letzte 5 Minuten")
            deleteButton(minutes: 15, key: "clipboard.history.last15", fallback: "Letzte 15 Minuten")
            deleteButton(minutes: 60, key: "clipboard.history.last60", fallback: "Letzte 60 Minuten")
        }
        .disabled(libraryStore.isPerformingAction)
    }

    private var deletionTitle: String {
        guard let minutes = pendingDeletionMinutes else { return "" }
        return L10n.format(
            "clipboard.history.deleteQuestion",
            "Verlauf der letzten %d Minuten löschen?",
            minutes
        )
    }

    private var deletionDetail: String {
        if settings.isSyncEnabled, settings.syncsHistory {
            return L10n.string(
                "clipboard.history.deleteDetail.synced",
                "Die betroffenen Einträge werden auch auf synchronisierten Macs gelöscht. Snippets bleiben erhalten."
            )
        }
        return L10n.string(
            "clipboard.history.deleteDetail",
            "Die betroffenen verschlüsselten Verlaufseinträge einschließlich angehefteter Einträge und Vorschaudaten werden von diesem Mac entfernt. Snippets bleiben erhalten."
        )
    }

    private func pauseButton(minutes: Int, key: String, fallback: String) -> some View {
        Button(L10n.string(key, fallback)) {
            settingsStore.updateClipboardSettings {
                $0.pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
            }
        }
    }

    private func deleteButton(minutes: Int, key: String, fallback: String) -> some View {
        Button(L10n.string(key, fallback), role: .destructive) {
            deletionResult = nil
            pendingDeletionMinutes = minutes
        }
    }

    private func deleteHistory(minutes: Int) {
        Task {
            do {
                let date = Date().addingTimeInterval(TimeInterval(-minutes * 60))
                let result = try await libraryStore.deleteHistory(copiedAfter: date)
                deletionResult = L10n.format(
                    "clipboard.history.deletedCount",
                    "%d Verlaufseinträge gelöscht",
                    result.removedItemCount
                )
            } catch {
                deletionResult = L10n.string("clipboard.history.deleteFailed", "Verlauf konnte nicht gelöscht werden.")
                DisplayPilotLog.clipboard.error("Recent clipboard history deletion failed without content disclosure")
            }
        }
    }

    private var pauseStatus: String {
        if settings.isPausedIndefinitely(relativeTo: Date()) {
            return L10n.string("clipboard.pause.activeUnlimited", "Erfassung unbegrenzt pausiert")
        }
        return L10n.string("clipboard.pause.active", "Erfassung pausiert")
    }
}
