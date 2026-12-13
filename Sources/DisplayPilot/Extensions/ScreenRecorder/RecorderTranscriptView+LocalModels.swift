import SwiftUI

extension RecorderTranscriptView {
    var localProviderCard: some View {
        RecorderAICard(title: L10n.string("recorder.ai.local", "Lokale Modelle"), icon: "laptopcomputer.and.arrow.down") {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    Label("WhisperKit Large v3", systemImage: "waveform.badge.magnifyingglass")
                    Text(availabilityTitle(ai.whisperAvailability))
                        .foregroundStyle(ai.whisperAvailability.isAvailable ? .green : .secondary)
                    localWhisperAction
                }
                GridRow {
                    Label("Apple Speech (schnell)", systemImage: "waveform.and.mic")
                    Text(availabilityTitle(ai.speechAvailability))
                        .foregroundStyle(ai.speechAvailability.isAvailable ? .green : .secondary)
                    localSpeechAction
                }
                GridRow {
                    Label("Apple Foundation Models", systemImage: "brain.head.profile")
                    Text(availabilityTitle(ai.foundationModelsAvailability))
                        .foregroundStyle(ai.foundationModelsAvailability.isAvailable ? .green : .secondary)
                    EmptyView()
                }
            }
            Text(L10n.string(
                "recorder.ai.local.detail",
                "WhisperKit Large v3 ist der lokale Präzisionspfad und liefert Wortzeitstempel ohne Cloud-Upload. Apple Speech bleibt als schneller, kleiner Fallback verfügbar. Foundation Models darf das Rohresultat anschließend nur konservativ bereinigen und erzeugt strukturierte Kapitelvorschläge."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    var localWhisperAction: some View {
        if ai.whisperAvailability.state == .modelDownloadRequired {
            Button(L10n.string(
                "recorder.ai.whisper.install",
                "Präzisionsmodell laden (~626 MB)"
            )) {
                ai.installWhisperModel()
            }
            .disabled(ai.jobState.isRunning)
        }
    }

    @ViewBuilder
    var localSpeechAction: some View {
        switch ai.speechAvailability.state {
        case .permissionRequired:
            Button(L10n.string("recorder.ai.permission", "Speech erlauben")) {
                ai.requestSpeechPermission()
            }
        case .modelDownloadRequired:
            Button(L10n.string("recorder.ai.model.install", "Modell laden")) {
                ai.installSpeechLanguageModel()
            }
        default:
            EmptyView()
        }
    }
}
