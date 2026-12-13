import Foundation
import RecorderCore

public enum TranscriptBoundaryMerger {
    public static func removingRepeatedPrefix(
        from incoming: String,
        after confirmed: String,
        maximumComparedWords: Int = 32
    ) -> String {
        let previousWords = words(confirmed)
        let incomingWords = words(incoming)
        guard !previousWords.isEmpty, !incomingWords.isEmpty else {
            return incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let maximum = min(maximumComparedWords, previousWords.count, incomingWords.count)
        var overlap = 0
        if maximum > 0 {
            for count in stride(from: maximum, through: 1, by: -1) {
                let lhs = previousWords.suffix(count).map(normalized)
                let rhs = incomingWords.prefix(count).map(normalized)
                if lhs == rhs {
                    overlap = count
                    break
                }
            }
        }
        return incomingWords.dropFirst(overlap).joined(separator: " ")
    }

    private static func words(_ value: String) -> [Substring] {
        value.split(whereSeparator: { $0.isWhitespace })
    }

    private static func normalized(_ value: Substring) -> String {
        value
            .lowercased()
            .trimmingCharacters(in: .punctuationCharacters.union(.symbols))
    }
}

/// Advances an immutable confirmed transcript checkpoint with the portion of
/// the next overlapping provider result that lies beyond the old checkpoint.
/// Confirmed words are never discarded merely because a provider segment spans
/// the overlap boundary.
public enum TranscriptCheckpointMerger {
    public static func extending(
        confirmed: [TranscriptSegment],
        confirmedThroughMs: Int64,
        with incoming: [TranscriptSegment],
        through newConfirmedThroughMs: Int64
    ) throws -> [TranscriptSegment] {
        guard confirmedThroughMs >= 0,
              newConfirmedThroughMs >= confirmedThroughMs
        else { throw RecorderAIError.invalidAnalysisResult("Transcript checkpoint range regressed") }
        try AnalysisResultValidator.validateTranscript(confirmed, within: confirmedThroughMs)
        try AnalysisResultValidator.validateTranscript(incoming, within: newConfirmedThroughMs)

        var merged = confirmed
        let previousText = confirmed.last?.text
        var needsBoundaryDeduplication = previousText != nil
        for original in incoming where original.endMs > confirmedThroughMs {
            var candidate = original
            candidate.startMs = max(candidate.startMs, confirmedThroughMs)
            guard candidate.endMs > candidate.startMs else { continue }
            if needsBoundaryDeduplication, let previousText {
                candidate.text = TranscriptBoundaryMerger.removingRepeatedPrefix(
                    from: candidate.text,
                    after: previousText
                )
                if candidate.text.isEmpty { continue }
                needsBoundaryDeduplication = false
            }
            merged.append(candidate)
        }
        try AnalysisResultValidator.validateTranscript(merged, within: newConfirmedThroughMs)
        return merged
    }
}
