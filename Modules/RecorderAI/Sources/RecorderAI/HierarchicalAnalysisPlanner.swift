import Foundation
import RecorderCore

public struct ContentAnalysisSection: Codable, Equatable, Sendable {
    public var range: MillisecondRange
    public var transcript: [TranscriptSegment]

    public init(range: MillisecondRange, transcript: [TranscriptSegment]) {
        self.range = range
        self.transcript = transcript
    }
}

public enum HierarchicalAnalysisPlanner {
    public static func sections(
        transcript: [TranscriptSegment],
        projectDurationMs: Int64,
        targetDurationMs: Int64 = 1_200_000,
        overlapMs: Int64 = 30_000
    ) throws -> [ContentAnalysisSection] {
        try AnalysisResultValidator.validateTranscript(transcript, within: projectDurationMs)
        let plan = try AudioChunkPlan(
            projectDurationMs: projectDurationMs,
            targetChunkDurationMs: targetDurationMs,
            overlapMs: overlapMs
        )
        return plan.ranges.map { range in
            ContentAnalysisSection(
                range: range,
                transcript: transcript.filter { $0.endMs > range.startMs && $0.startMs < range.endMs }
            )
        }
    }

    public static func mergeCandidates(
        _ batches: [[ChapterMarker]],
        within durationMs: Int64
    ) throws -> [ChapterMarker] {
        let sorted = batches.flatMap { $0 }.sorted {
            ($0.startMs, $0.endMs, $0.id.uuidString) < ($1.startMs, $1.endMs, $1.id.uuidString)
        }
        var accepted: [ChapterMarker] = []
        for candidate in sorted {
            guard candidate.startMs >= 0, candidate.endMs <= durationMs, candidate.endMs > candidate.startMs else {
                throw RecorderAIError.invalidAnalysisResult("Candidate chapter is out of bounds")
            }
            if let previous = accepted.last, candidate.startMs < previous.endMs {
                // Overlap sections can repeat the same chapter. Keep the earliest stable candidate.
                if candidate.title.caseInsensitiveCompare(previous.title) == .orderedSame { continue }
                throw RecorderAIError.invalidAnalysisResult("Conflicting overlapping chapter candidates")
            }
            accepted.append(candidate)
        }
        try AnalysisResultValidator.validateChapters(accepted, within: durationMs)
        return accepted
    }
}
