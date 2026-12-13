import Foundation
import RecorderExport

@MainActor
extension RecorderExportStore {
    static func makeRecoveryJournal() -> FileExportRecoveryJournal {
        let fileManager = FileManager.default
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory.appendingPathComponent(
                "DisplayPilot-ApplicationSupport",
                isDirectory: true
            )
        let directory = support
            .appendingPathComponent("DisplayPilot", isDirectory: true)
            .appendingPathComponent("Recorder", isDirectory: true)
            .appendingPathComponent("ExportRecovery", isDirectory: true)
        return FileExportRecoveryJournal(
            directoryURL: directory,
            temporaryRootURL: fileManager.temporaryDirectory
        )
    }

    func restoreInterruptedExport() async {
        defer { recoveryTask = nil }
        hasPendingRecoveryFailure = false
        resultActionError = nil
        do {
            guard let outcome = try await recoveryJournal.recoverInterrupted() else {
                phase = .idle
                return
            }
            switch outcome {
            case .interrupted:
                progressFraction = 0
                phase = .failed(L10n.string(
                    "recorder.export.recovery.interrupted",
                    "Ein vorheriger Export wurde durch das Beenden der App unterbrochen. Seine temporären Dateien wurden sicher entfernt; Projekt und vorhandene Zieldatei blieben unverändert. Du kannst den Export jetzt neu starten."
                ))
            case .completed(let record, let artifact):
                complete(RecorderExportResultSummary(
                    outputURL: record.destinationURL,
                    byteCount: artifact.byteCount,
                    sha256: artifact.sha256,
                    videoID: artifact.videoID,
                    revision: artifact.revision
                ))
            case .invalidJournalQuarantined:
                progressFraction = 0
                phase = .failed(L10n.string(
                    "recorder.export.recovery.quarantined",
                    "Ein beschädigter Export-Wiederherstellungsdatensatz wurde isoliert. Projekt und Zieldateien wurden nicht verändert; du kannst den Export neu starten."
                ))
            }
        } catch {
            hasPendingRecoveryFailure = true
            phase = .failed(L10n.string(
                "recorder.export.recovery.pending",
                "Ein unterbrochener Export konnte noch nicht sicher bereinigt werden. Prüfe die Wiederherstellung erneut; Projekt und vorhandene Zieldatei bleiben unangetastet."
            ))
        }
    }

    func retryRecovery() {
        guard !phase.isRunning else { return }
        recoveryTask?.cancel()
        hasPendingRecoveryFailure = false
        phase = .recovering
        recoveryTask = Task { @MainActor [weak self] in
            await self?.restoreInterruptedExport()
        }
    }

    func handleExportFailure(
        _ error: Error,
        transaction: ExportRecoveryRecord,
        wasRegistered: Bool
    ) async {
        if wasRegistered {
            do {
                if case .completed(let record, let artifact) = try await recoveryJournal.recoverInterrupted() {
                    guard record.transactionID == transaction.transactionID else {
                        throw ExportRecoveryJournalError.transactionMismatch
                    }
                    complete(RecorderExportResultSummary(
                        outputURL: record.destinationURL,
                        byteCount: artifact.byteCount,
                        sha256: artifact.sha256,
                        videoID: artifact.videoID,
                        revision: artifact.revision
                    ))
                    resultActionError = L10n.string(
                        "recorder.export.recovery.completedAfterError",
                        "Der atomar geschriebene Export wurde trotz der Unterbrechung anhand Größe und SHA-256 als vollständig wiederhergestellt."
                    )
                    return
                }
            } catch {
                hasPendingRecoveryFailure = true
                phase = .failed(L10n.string(
                    "recorder.export.recovery.pending",
                    "Ein unterbrochener Export konnte noch nicht sicher bereinigt werden. Prüfe die Wiederherstellung erneut; Projekt und vorhandene Zieldatei bleiben unangetastet."
                ))
                return
            }
        }
        hasPendingRecoveryFailure = false
        if error is CancellationError {
            phase = .cancelled
        } else if error is ExportRecoveryJournalError {
            phase = .failed(L10n.string(
                "recorder.export.recovery.unavailable",
                "Der sichere Export-Wiederherstellungszustand konnte nicht geschrieben werden. Es wurden keine Projekt- oder Zieldaten verändert; starte den Export erneut."
            ))
        } else {
            phase = .failed(PrivacyRedactor.redactSensitiveText(error.localizedDescription))
        }
    }

    func finishSuccessfulTransaction(_ transaction: ExportRecoveryRecord) async -> String? {
        do {
            try await recoveryJournal.discard(transactionID: transaction.transactionID)
            hasPendingRecoveryFailure = false
            return nil
        } catch {
            hasPendingRecoveryFailure = true
            return L10n.string(
                "recorder.export.recovery.finishPending",
                "Die Exportdatei ist vollständig verifiziert, der temporäre Abschlussstatus konnte aber noch nicht bereinigt werden. Prüfe die Wiederherstellung erneut, bevor du einen weiteren Export startest."
            )
        }
    }
}
