import Foundation
import RecorderAI
@preconcurrency import Speech

extension RecorderAIStore {
    func requestSpeechPermission() {
        SFSpeechRecognizer.requestAuthorization { [weak self] _ in
            Task { @MainActor in await self?.refreshLocalAvailability() }
        }
    }

    func installSpeechLanguageModel() {
        guard !jobState.isRunning else { return }
        jobState = .preparing
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                _ = try await AppleSpeechTranscriptionProvider.installLanguageModel(
                    languageCode: self.settings.languageCode
                )
                await self.refreshLocalAvailability()
                self.jobState = .completed("Das lokale Speech-Modell ist installiert.")
            } catch {
                self.jobState = .failed(Self.message(for: error))
            }
            self.activeTask = nil
        }
    }

    func installWhisperModel() {
        guard !jobState.isRunning, let whisperModelDirectory else {
            if whisperModelDirectory == nil {
                jobState = .failed("Der lokale Modellordner ist auf diesem Mac nicht verfügbar.")
            }
            return
        }
        jobState = .downloadingLocalModel(progress: 0)
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let stream = AsyncStream.makeStream(
                of: Double.self,
                bufferingPolicy: .bufferingNewest(1)
            )
            let progressTask = Task { @MainActor [weak self] in
                for await fraction in stream.stream {
                    guard let self, !Task.isCancelled else { return }
                    self.jobState = .downloadingLocalModel(
                        progress: min(max(fraction, 0), 1)
                    )
                }
            }
            do {
                try await WhisperKitTranscriptionProvider.installModel(
                    modelDirectory: whisperModelDirectory
                ) { fraction in
                    stream.continuation.yield(fraction)
                }
                try Task.checkCancellation()
                stream.continuation.finish()
                await progressTask.value
                await self.refreshLocalAvailability()
                guard self.whisperAvailability.isAvailable else {
                    throw RecorderAIError.modelUnavailable
                }
                self.jobState = .completed("Das lokale WhisperKit-Präzisionsmodell ist vollständig installiert und geprüft.")
            } catch is CancellationError {
                stream.continuation.finish()
                progressTask.cancel()
                self.jobState = .cancelled("Der Modell-Download wurde angehalten. Bereits geladene Teile bleiben für eine sichere Fortsetzung erhalten.")
            } catch {
                stream.continuation.finish()
                progressTask.cancel()
                self.jobState = .failed("Das lokale Präzisionsmodell konnte nicht vollständig installiert und geprüft werden. \(Self.message(for: error))")
            }
            self.activeTask = nil
        }
    }
}
