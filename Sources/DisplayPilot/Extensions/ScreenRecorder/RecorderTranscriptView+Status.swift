import RecorderAI
import RecorderCore
import SwiftUI

extension RecorderTranscriptView {
    @ViewBuilder
    var jobStatus: some View {
        if let localError {
            StatusMessageView(message: localError, style: .error)
        }
        switch ai.jobState {
        case .idle:
            EmptyView()
        case .updatingCredentials:
            ProgressView(L10n.string(
                "recorder.ai.credentials.updating",
                "Schlüsselbund wird sicher aktualisiert …"
            ))
        case .checkingConnection:
            ProgressView(L10n.string("recorder.ai.connection.checking", "Authentifizierung, Modell und Capability werden geprüft …"))
        case .downloadingLocalModel(let progress):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: progress, total: 1)
                Text(L10n.format(
                    "recorder.ai.whisper.download.progress",
                    "Lokales Präzisionsmodell wird geladen und geprüft: %lld %%",
                    Int64((progress * 100).rounded())
                ))
                .font(.caption.monospacedDigit())
                Text(L10n.string(
                    "recorder.ai.whisper.download.resume",
                    "Der Download bleibt vollständig auf diesem Mac und kann nach einem Abbruch fortgesetzt werden."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                cancelButton
            }
        case .preparing:
            ProgressView(L10n.string("recorder.ai.preparing", "Lokaler Job wird vorbereitet …"))
        case .transcribing(let completed, let total):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(completed), total: Double(max(total, 1)))
                Text(L10n.format("recorder.ai.transcribing.progress", "Audioabschnitt %lld von %lld", Int64(completed + 1), Int64(total)))
                    .font(.caption.monospacedDigit())
                cancelButton
            }
        case .refining:
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(L10n.string(
                    "recorder.ai.refinement.progress",
                    "Speech-Ergebnis wird lokal und zeitcodefest bereinigt …"
                ))
                Text(L10n.string(
                    "recorder.ai.refinement.progress.detail",
                    "Die Rohfassung ist bereits gesichert. Nur der Text wird geprüft; Zeitcodes und IDs bleiben unverändert."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                cancelButton
            }
        case .analyzing(let completed, let total):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(completed), total: Double(max(total, 1)))
                Text(L10n.format("recorder.ai.analyzing.progress", "Analyseabschnitt %lld von %lld", Int64(completed + 1), Int64(total)))
                    .font(.caption.monospacedDigit())
                cancelButton
            }
        case .completed(let message):
            StatusMessageView(message: message, style: .info)
        case .cancelled(let message):
            HStack {
                StatusMessageView(message: message, style: .warning)
                if ai.hasTranscriptionCheckpoint || ai.hasChapterCheckpoint {
                    discardCheckpointButton
                }
            }
        case .failed(let message):
            HStack {
                StatusMessageView(message: message, style: .error)
                if ai.hasTranscriptionCheckpoint || ai.hasChapterCheckpoint {
                    discardCheckpointButton
                }
            }
        }
    }

    var cancelButton: some View {
        HStack {
            Spacer()
            Button(role: .destructive) { ai.cancel() } label: {
                Text(L10n.string("common.cancel", "Abbrechen"))
            }
        }
    }

    var discardCheckpointButton: some View {
        Button(role: .destructive) { ai.discardCheckpoints() } label: {
            Text(L10n.string("recorder.ai.checkpoint.discard", "Checkpoint verwerfen"))
        }
    }

    func cloudDisclosure(
        provider: String,
        endpoint: String,
        model: String,
        data: String,
        confirmation: Binding<Bool>
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(L10n.string("recorder.ai.cloud.disclosure", "Cloud-Verarbeitung vor Ausführung"), systemImage: "externaldrive.badge.icloud")
                .font(.headline)
            LabeledContent(L10n.string("recorder.ai.provider", "Provider"), value: provider)
            LabeledContent(L10n.string("recorder.ai.endpoint", "Zielendpoint"), value: endpoint)
            LabeledContent(L10n.string("recorder.ai.model", "Modell"), value: model)
            Text(data).font(.caption).foregroundStyle(.secondary)
            Toggle(
                L10n.string("recorder.ai.cloud.confirm", "Ich möchte diese Daten bewusst an den angezeigten Endpoint senden."),
                isOn: confirmation
            )
        }
        .padding(11)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }

}
