import Foundation
import RecorderAI
import RecorderCore
import Testing

@Suite("Hierarchical chapter analysis")
struct HierarchicalAnalysisTests {
    @Test("Long transcripts are divided into overlapping bounded sections")
    func sections() throws {
        let transcript = [
            TranscriptSegment(startMs: 0, endMs: 10_000, text: "Start"),
            TranscriptSegment(startMs: 1_190_000, endMs: 1_210_000, text: "Grenze"),
            TranscriptSegment(startMs: 2_390_000, endMs: 2_400_000, text: "Ende")
        ]
        let sections = try HierarchicalAnalysisPlanner.sections(
            transcript: transcript,
            projectDurationMs: 2_400_000,
            targetDurationMs: 1_200_000,
            overlapMs: 30_000
        )
        #expect(sections.map(\.range.startMs) == [0, 1_170_000, 2_340_000])
        #expect(sections[0].transcript.map(\.text) == ["Start", "Grenze"])
        #expect(sections[1].transcript.map(\.text) == ["Grenze"])
    }

    @Test("Duplicate overlap chapters merge, conflicting overlap fails closed")
    func mergeCandidates() throws {
        let first = ChapterMarker(startMs: 0, endMs: 5_000, title: "Start", summary: "A")
        let duplicate = ChapterMarker(startMs: 1_000, endMs: 5_000, title: "start", summary: "B")
        let next = ChapterMarker(startMs: 5_000, endMs: 10_000, title: "Weiter", summary: "C")
        #expect(try HierarchicalAnalysisPlanner.mergeCandidates([[first], [duplicate, next]], within: 10_000).count == 2)

        let conflict = ChapterMarker(startMs: 4_000, endMs: 8_000, title: "Konflikt", summary: "D")
        #expect(throws: RecorderAIError.self) {
            _ = try HierarchicalAnalysisPlanner.mergeCandidates([[first], [conflict]], within: 10_000)
        }
    }
}
