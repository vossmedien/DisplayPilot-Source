import Testing
@testable import RecorderCore

@Suite("WebVTT export")
struct WebVTTWriterTests {
    @Test("Caption timestamps are millisecond exact")
    func captions() throws {
        let output = try WebVTTWriter.captions(from: [
            TranscriptSegment(startMs: 1_234, endMs: 62_345, text: "Einführung"),
            TranscriptSegment(startMs: 62_345, endMs: 3_600_001, text: "Kapitel --> Ende")
        ])

        #expect(output.hasPrefix("WEBVTT\n\n"))
        #expect(output.contains("00:00:01.234 --> 00:01:02.345"))
        #expect(output.contains("00:01:02.345 --> 01:00:00.001"))
        #expect(output.contains("Kapitel → Ende"))
    }

    @Test("Overlapping cues are rejected")
    func overlap() {
        #expect(throws: RecorderCoreError.self) {
            try WebVTTWriter.captions(from: [
                TranscriptSegment(startMs: 0, endMs: 2_000, text: "A"),
                TranscriptSegment(startMs: 1_000, endMs: 3_000, text: "B")
            ])
        }
    }
}
