import Foundation
import RecorderAI
import RecorderCore
import Testing

@Suite("Structured analysis validation")
struct AnalysisValidationTests {
    @Test("Chapters must be sorted, non-overlapping, titled, and duration bounded")
    func chapterValidation() throws {
        let first = ChapterMarker(
            id: UUID(uuidString: "51000000-0000-0000-0000-000000000001")!,
            startMs: 0,
            endMs: 5_000,
            title: "Einführung",
            summary: "Start"
        )
        let second = ChapterMarker(
            id: UUID(uuidString: "51000000-0000-0000-0000-000000000002")!,
            startMs: 5_000,
            endMs: 10_000,
            title: "Nächster Schritt",
            summary: "Fortsetzung"
        )
        try AnalysisResultValidator.validateChapters([first, second], within: 10_000)

        var overlapping = second
        overlapping.startMs = 4_999
        #expect(throws: RecorderAIError.self) {
            try AnalysisResultValidator.validateChapters([first, overlapping], within: 10_000)
        }
    }

    @Test("Automatic chapters ignore uncertain speech and normalize short boundaries")
    func automaticChapterNormalization() throws {
        let transcript = [
            TranscriptSegment(startMs: 0, endMs: 5_700, text: "Einführung in DisplayPilot"),
            TranscriptSegment(startMs: 5_700, endMs: 10_500, text: "Fenster und Systemton prüfen"),
            TranscriptSegment(startMs: 11_000, endMs: 17_000, text: "Nordlicht und Morgenstern"),
            TranscriptSegment(startMs: 17_000, endMs: 18_000, text: "[unverständlich]"),
            TranscriptSegment(startMs: 18_000, endMs: 24_000, text: "Aufnahme pausieren und fortsetzen"),
            TranscriptSegment(startMs: 25_000, endMs: 31_000, text: "Transkript bearbeiten"),
            TranscriptSegment(startMs: 32_000, endMs: 38_000, text: "Kapitel strukturieren"),
            TranscriptSegment(startMs: 39_000, endMs: 45_000, text: "Löschen und rückgängig machen"),
            TranscriptSegment(startMs: 46_000, endMs: 52_000, text: "Untertitel und WebVTT exportieren"),
            TranscriptSegment(startMs: 53_000, endMs: 60_000, text: "Projekt sicher wiederherstellen"),
            TranscriptSegment(startMs: 61_000, endMs: 68_000, text: "Abschluss des Tests")
        ]
        let request = ContentAnalysisRequest(
            transcript: transcript,
            projectDurationMs: 70_000,
            languageCode: "de-DE",
            requestedRange: try MillisecondRange(startMs: 0, endMs: 70_000),
            promptSchemaVersion: "hierarchical-chapters-v2"
        )
        let proposed = [
            ChapterMarker(startMs: 0, endMs: 5_700, title: "Einführung", summary: "DisplayPilot wird eingeführt."),
            ChapterMarker(startMs: 5_700, endMs: 24_000, title: "Aufnahme und Ankerwörter", summary: "Aufnahme und eindeutige Begriffe werden geprüft."),
            ChapterMarker(startMs: 25_000, endMs: 45_000, title: "Bearbeitung und Kapitel", summary: "Transkript und Kapitel bleiben editierbar."),
            ChapterMarker(startMs: 46_000, endMs: 68_000, title: "Export und Wiederherstellung", summary: "WebVTT und Wiederherstellung schließen den Test ab.")
        ]

        #expect(ChapterProposalQualityPolicy.recommendedChapterCount(
            transcript: transcript,
            within: request.requestedRange
        ) == 4)
        #expect(ChapterProposalQualityPolicy.usableTranscriptSegments(
            transcript,
            within: request.requestedRange
        ).count == 10)

        let normalized = try ChapterProposalQualityPolicy.normalizedChapters(
            proposed,
            for: request
        )
        #expect(normalized.count == 4)
        #expect(normalized.first?.startMs == 0)
        #expect(normalized.first?.endMs == 10_500)
        #expect(normalized.last?.endMs == 68_000)
        #expect(normalized.map(\.title) == proposed.map(\.title))
        #expect(normalized.allSatisfy {
            $0.endMs - $0.startMs >= ChapterProposalQualityPolicy.minimumChapterDurationMs
        })
        try ChapterProposalQualityPolicy.validate(normalized, for: request)
    }

    @Test("Automatic chapter policy rejects one cue per chapter")
    func automaticChapterDensityGuard() throws {
        let transcript = (0..<10).map { index in
            TranscriptSegment(
                startMs: Int64(index) * 7_000,
                endMs: Int64(index + 1) * 7_000,
                text: "Aussage \(index + 1)"
            )
        }
        let request = ContentAnalysisRequest(
            transcript: transcript,
            projectDurationMs: 70_000,
            languageCode: "de-DE",
            requestedRange: try MillisecondRange(startMs: 0, endMs: 70_000),
            promptSchemaVersion: "hierarchical-chapters-v2"
        )
        let onePerCue = transcript.prefix(8).enumerated().map { index, segment in
            ChapterMarker(
                startMs: segment.startMs,
                endMs: segment.endMs,
                title: "Aussage \(index + 1)",
                summary: "Einzelne Aussage."
            )
        }

        #expect(throws: RecorderAIError.self) {
            _ = try ChapterProposalQualityPolicy.normalizedChapters(onePerCue, for: request)
        }
    }
}
