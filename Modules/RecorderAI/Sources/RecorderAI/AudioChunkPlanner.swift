import Foundation
import RecorderCore

public struct AudioChunkPlan: Codable, Equatable, Sendable {
    public var projectDurationMs: Int64
    public var targetChunkDurationMs: Int64
    public var overlapMs: Int64
    public var ranges: [MillisecondRange]

    public init(
        projectDurationMs: Int64,
        targetChunkDurationMs: Int64 = 300_000,
        overlapMs: Int64 = 5_000
    ) throws {
        guard projectDurationMs > 0,
              targetChunkDurationMs > 0,
              overlapMs >= 0,
              overlapMs < targetChunkDurationMs
        else { throw RecorderAIError.invalidChunkPlan }

        self.projectDurationMs = projectDurationMs
        self.targetChunkDurationMs = targetChunkDurationMs
        self.overlapMs = overlapMs

        var planned: [MillisecondRange] = []
        var start: Int64 = 0
        while start < projectDurationMs {
            let end = min(projectDurationMs, start + targetChunkDurationMs)
            planned.append(try MillisecondRange(startMs: start, endMs: end))
            guard end < projectDurationMs else { break }
            start = end - overlapMs
        }
        ranges = planned
    }

    /// Plans transcription within uninterrupted source spans. Adjacent spans
    /// deliberately remain separate: a recorder pause can cut through a word,
    /// and feeding both sides to one decoder window makes unrelated fragments
    /// look like a single (often nonsensical) phrase.
    public init(
        projectDurationMs: Int64,
        uninterruptedRanges: [MillisecondRange],
        targetChunkDurationMs: Int64 = 300_000,
        overlapMs: Int64 = 5_000
    ) throws {
        guard projectDurationMs > 0,
              targetChunkDurationMs > 0,
              overlapMs >= 0,
              overlapMs < targetChunkDurationMs,
              !uninterruptedRanges.isEmpty
        else { throw RecorderAIError.invalidChunkPlan }

        var previousEnd: Int64 = 0
        for (index, range) in uninterruptedRanges.enumerated() {
            guard range.startMs >= 0,
                  range.endMs <= projectDurationMs,
                  index == 0 || range.startMs >= previousEnd
            else { throw RecorderAIError.invalidChunkPlan }
            previousEnd = range.endMs
        }

        self.projectDurationMs = projectDurationMs
        self.targetChunkDurationMs = targetChunkDurationMs
        self.overlapMs = overlapMs

        var planned: [MillisecondRange] = []
        for uninterrupted in uninterruptedRanges {
            var start = uninterrupted.startMs
            while start < uninterrupted.endMs {
                let end = min(uninterrupted.endMs, start + targetChunkDurationMs)
                planned.append(try MillisecondRange(startMs: start, endMs: end))
                guard end < uninterrupted.endMs else { break }
                start = end - overlapMs
            }
        }
        guard !planned.isEmpty else { throw RecorderAIError.invalidChunkPlan }
        ranges = planned
    }
}
