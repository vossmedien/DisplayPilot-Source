import Foundation
import RecorderCore

public enum AnalysisResultValidator {
    public static func validateTranscript(
        _ segments: [TranscriptSegment],
        within durationMs: Int64
    ) throws {
        guard durationMs >= 0 else {
            throw RecorderAIError.invalidAnalysisResult("Negative project duration")
        }
        var previousEnd: Int64 = 0
        var seenIDs = Set<UUID>()
        for segment in segments {
            guard seenIDs.insert(segment.id).inserted,
                  segment.startMs >= previousEnd,
                  segment.endMs > segment.startMs,
                  segment.endMs <= durationMs,
                  !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw RecorderAIError.invalidAnalysisResult("Transcript is not sorted, unique, and bounded") }
            previousEnd = segment.endMs
        }
    }

    public static func validateChapters(
        _ chapters: [ChapterMarker],
        within durationMs: Int64
    ) throws {
        guard durationMs >= 0 else {
            throw RecorderAIError.invalidAnalysisResult("Negative project duration")
        }
        var previousEnd: Int64 = 0
        var seenIDs = Set<UUID>()
        for chapter in chapters {
            guard seenIDs.insert(chapter.id).inserted,
                  chapter.startMs >= previousEnd,
                  chapter.endMs > chapter.startMs,
                  chapter.endMs <= durationMs,
                  !chapter.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw RecorderAIError.invalidAnalysisResult("Chapters are not sorted, unique, and bounded") }
            previousEnd = chapter.endMs
        }
    }
}
