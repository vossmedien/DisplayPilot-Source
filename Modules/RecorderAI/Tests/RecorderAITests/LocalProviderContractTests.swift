import Foundation
import RecorderAI
import Testing

@Suite("Local provider contracts")
struct LocalProviderContractTests {
    @Test("Local providers declare only their real capability")
    func capabilities() {
        let speech = AppleSpeechTranscriptionProvider()
        let whisper = WhisperKitTranscriptionProvider(
            modelDirectory: FileManager.default.temporaryDirectory
        )
        let content = AppleFoundationModelsContentProvider()
        let refinement = AppleFoundationModelsTranscriptRefinementProvider()
        #expect(speech.identity.kind == .appleSpeech)
        #expect(speech.identity.capabilities == [.transcription])
        #expect(speech.identity.isLocal)
        #expect(whisper.identity.kind == .whisperKit)
        #expect(whisper.identity.capabilities == [.transcription])
        #expect(whisper.identity.isLocal)
        #expect(content.identity.kind == .appleFoundationModels)
        #expect(content.identity.capabilities == [.contentAnalysis])
        #expect(content.identity.isLocal)
        #expect(refinement.identity.kind == .appleFoundationModels)
        #expect(refinement.identity.capabilities == [.transcriptRefinement])
        #expect(refinement.identity.isLocal)
        #expect(ProviderSelectionPolicy.defaultLocalProvider(for: .transcription) == .whisperKit)
    }

    @Test("Availability is explicit and serializable")
    func availabilityModel() throws {
        let value = LocalProviderAvailability(
            state: .modelDownloadRequired,
            provider: .appleSpeech,
            languageCode: "de-DE"
        )
        let decoded = try JSONDecoder().decode(
            LocalProviderAvailability.self,
            from: JSONEncoder().encode(value)
        )
        #expect(decoded == value)
        #expect(!decoded.isAvailable)
    }

    @Test("Whisper availability requires the complete pinned local model")
    func whisperAvailability() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let availability = WhisperKitTranscriptionProvider.availability(
            modelDirectory: directory,
            languageCode: "de-DE"
        )
        #if arch(arm64)
        #expect(availability.state == .modelDownloadRequired)
        #else
        #expect(availability.state == .deviceIneligible)
        #endif
        #expect(availability.provider == .whisperKit)
        #expect(!availability.isAvailable)
        #expect(WhisperKitTranscriptionProvider.modelIdentifier.contains("large-v3"))
        #expect(WhisperKitTranscriptionProvider.modelRevision.count == 40)
    }
}
