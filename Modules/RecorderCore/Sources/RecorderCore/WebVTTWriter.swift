import Foundation

public enum WebVTTWriter {
    public static func captions(from segments: [TranscriptSegment]) throws -> String {
        try render(segments.enumerated().map { index, segment in
            try Cue(
                identifier: String(index + 1),
                range: MillisecondRange(startMs: segment.startMs, endMs: segment.endMs),
                text: segment.text
            )
        })
    }

    public static func chapters(from chapters: [ChapterMarker]) throws -> String {
        try render(chapters.enumerated().map { index, chapter in
            try Cue(
                identifier: "chapter-\(index + 1)",
                range: MillisecondRange(startMs: chapter.startMs, endMs: chapter.endMs),
                text: chapter.title
            )
        })
    }

    private static func render(_ cues: [Cue]) throws -> String {
        let sorted = cues.sorted {
            ($0.range.startMs, $0.identifier) < ($1.range.startMs, $1.identifier)
        }
        var previousEnd: Int64 = 0
        var output = "WEBVTT\n\n"
        for cue in sorted {
            guard cue.range.startMs >= previousEnd else {
                throw RecorderCoreError.invalidEdit("overlapping WebVTT cues")
            }
            previousEnd = cue.range.endMs
            output += "\(cue.identifier)\n"
            output += "\(timestamp(cue.range.startMs)) --> \(timestamp(cue.range.endMs))\n"
            output += "\(sanitize(cue.text))\n\n"
        }
        return output
    }

    private static func timestamp(_ milliseconds: Int64) -> String {
        let hours = milliseconds / 3_600_000
        let minutes = (milliseconds % 3_600_000) / 60_000
        let seconds = (milliseconds % 60_000) / 1_000
        let remainder = milliseconds % 1_000
        return String(format: "%02lld:%02lld:%02lld.%03lld", hours, minutes, seconds, remainder)
    }

    private static func sanitize(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{0000}", with: "")
            .replacingOccurrences(of: "-->", with: "→")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct Cue {
        let identifier: String
        let range: MillisecondRange
        let text: String
    }
}
