import Foundation
import LicenseCore
import RecorderAI

extension RecorderAIStore {
    func saveSecret(for capability: AIProviderCapability) {
        guard !jobState.isRunning else { return }
        jobState = .updatingCredentials
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let reference = try self.secretReference(for: capability)
                let draft = capability == .transcription
                    ? self.transcriptionSecretDraft
                    : self.contentSecretDraft
                try await self.secretStore.save(draft, for: reference)
                if capability == .transcription {
                    self.transcriptionSecretDraft = ""
                    self.invalidateTranscriptionProof()
                } else {
                    self.contentSecretDraft = ""
                    self.invalidateContentProof()
                }
                self.persistSettings()
                await self.refreshSecretAvailability()
                self.jobState = .completed("Der Schlüssel wurde ausschließlich in der macOS-Keychain gespeichert.")
            } catch {
                self.jobState = .failed(Self.message(for: error))
            }
            self.activeTask = nil
        }
    }

    func removeSecret(for capability: AIProviderCapability) {
        guard !jobState.isRunning else { return }
        jobState = .updatingCredentials
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.secretStore.remove(try self.secretReference(for: capability))
                if capability == .transcription { self.invalidateTranscriptionProof() }
                else { self.invalidateContentProof() }
                self.persistSettings()
                await self.refreshSecretAvailability()
                self.jobState = .completed("Der Schlüssel wurde aus der macOS-Keychain entfernt.")
            } catch {
                self.jobState = .failed(Self.message(for: error))
            }
            self.activeTask = nil
        }
    }

    func testConnection(for capability: AIProviderCapability) {
        guard !jobState.isRunning else { return }
        jobState = .checkingConnection(capability)
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let configuration = try self.remoteConfiguration(for: capability)
                let secret = try await self.secretStore.rawSecret(
                    for: try self.secretReference(for: capability)
                )
                let result = try await self.connectionTester.test(
                    configuration: configuration,
                    capability: capability,
                    secret: secret
                )
                let proof = RecorderAIConnectionProof(
                    configurationFingerprint: Self.fingerprint(
                        configuration: configuration,
                        capability: capability
                    ),
                    capability: capability.rawValue,
                    verifiedAt: Date(),
                    evidence: result.evidence
                )
                if capability == .transcription {
                    self.settings.transcriptionConnectionProof = proof
                } else {
                    self.settings.contentConnectionProof = proof
                }
                self.persistSettings()
                self.jobState = .completed("Authentifizierung, Modell und Capability wurden geprüft.")
            } catch {
                if capability == .transcription { self.invalidateTranscriptionProof() }
                else { self.invalidateContentProof() }
                self.persistSettings()
                self.jobState = .failed(Self.message(for: error))
            }
            self.activeTask = nil
        }
    }
}
