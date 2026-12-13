import RecorderCore
import Testing
@testable import RecorderAI

@Suite("Local transcript quality")
struct LocalTranscriptQualityTests {
    @Test("Whisper accepts a bounded silent chunk as an empty result")
    func whisperSilentChunk() throws {
        let range = try MillisecondRange(startMs: 60_000, endMs: 68_000)

        let segments = try WhisperKitTranscriptionProvider.validatedSegments(
            [],
            within: range
        )

        #expect(segments.isEmpty)
    }

    @Test("Glossary canonicalizes spoken aliases without touching substrings")
    func glossaryAliasesAndBoundaries() {
        let corrected = LocalTranscriptVocabularyCorrector.correct(
            "Display Pilot exportiert Web VTT im End to End Test. displaypilotx bleibt.",
            vocabulary: ["DisplayPilot", "WebVTT", "End-to-End-Test"]
        )
        #expect(corrected == "DisplayPilot exportiert WebVTT im End-to-End-Test. displaypilotx bleibt.")
    }

    @Test("Glossary is case insensitive, deduplicated, and deterministic")
    func glossaryDeterminism() {
        let corrected = LocalTranscriptVocabularyCorrector.correct(
            "displaypilot und WEB VTT",
            vocabulary: [" DisplayPilot ", "DisplayPilot", "WebVTT", ""]
        )
        #expect(corrected == "DisplayPilot und WebVTT")
        #expect(LocalTranscriptVocabularyCorrector.correct(
            corrected,
            vocabulary: ["DisplayPilot", "WebVTT"]
        ) == corrected)
    }
}
