import SwiftUI

extension RecorderTranscriptView {
    var remoteTranscriptionConfiguration: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(
                    L10n.string("recorder.ai.endpoint", "Basis-URL"),
                    text: Binding(
                        get: { ai.settings.transcriptionEndpoint },
                        set: { ai.setTranscriptionEndpoint($0) }
                    )
                )
                TextField(
                    L10n.string("recorder.ai.model", "Modell"),
                    text: Binding(
                        get: { ai.settings.transcriptionModel },
                        set: { ai.setTranscriptionModel($0) }
                    )
                )
                .frame(width: 230)
            }
            HStack {
                SecureField(
                    ai.hasTranscriptionSecret
                        ? L10n.string("recorder.ai.key.stored", "Schlüssel gespeichert – neuen zum Ersetzen eingeben")
                        : L10n.string("recorder.ai.key", "API-Schlüssel"),
                    text: $ai.transcriptionSecretDraft
                )
                Button(L10n.string("recorder.ai.key.save", "In Keychain sichern")) {
                    ai.saveSecret(for: .transcription)
                }
                .disabled(ai.transcriptionSecretDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if ai.hasTranscriptionSecret {
                    Button(L10n.string("recorder.ai.connection.test", "Verbindung prüfen")) {
                        ai.testConnection(for: .transcription)
                    }
                    Button(role: .destructive) {
                        ai.removeSecret(for: .transcription)
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
            if ai.settings.transcriptionProvider == .openAICompatible && !ai.compatibleTranscriptionIsProven {
                StatusMessageView(
                    message: L10n.string(
                        "recorder.ai.compatible.stt",
                        "Kompatibel bedeutet nicht automatisch Speech-to-Text. Der authentifizierte Modelltest muss die Capability transcription nachweislich melden."
                    ),
                    style: .warning,
                    showsCopyButton: false
                )
            }
            cloudDisclosure(
                provider: ai.settings.transcriptionProvider.title,
                endpoint: ai.settings.transcriptionEndpoint,
                model: ai.settings.transcriptionModel,
                data: L10n.string("recorder.ai.disclosure.audio", "Übertragen werden ausschließlich die bewusst gewählte Audiospur in überlappenden, begrenzten Abschnitten sowie Sprache und Zeitbereich."),
                confirmation: $ai.confirmsTranscriptionDisclosure
            )
        }
    }
}
