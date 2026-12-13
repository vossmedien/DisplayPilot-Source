import Foundation
import RecorderCore

/// Product-level guardrails for AI generated chapters.
///
/// The structural validator deliberately accepts any sorted chapter document.
/// This policy is stricter: automatic proposals must be useful navigation
/// instead of one chapter per transcript cue, and uncertain speech fragments
/// must never become chapter topics.
public enum ChapterProposalQualityPolicy {
    public static let maximumChapterCountPerRequest = 8
    public static let minimumChapterDurationMs: Int64 = 6_000
    public static let maximumTitleLength = 80
    public static let maximumTitleWordCount = 8
    public static let maximumSummaryLength = 280
    public static let maximumKeywordCount = 5

    public static func usableTranscriptSegments(
        _ transcript: [TranscriptSegment],
        within requestedRange: MillisecondRange
    ) -> [TranscriptSegment] {
        transcript.filter { segment in
            segment.endMs > requestedRange.startMs
                && segment.startMs < requestedRange.endMs
                && !isUncertaintyMarker(segment.text)
        }
    }

    /// A compact target for training-video navigation. Short clips receive
    /// roughly one chapter per 18 seconds; long hierarchical sections remain
    /// capped so their result is still scannable.
    public static func recommendedChapterCount(
        transcript: [TranscriptSegment],
        within requestedRange: MillisecondRange
    ) -> Int {
        let relevant = usableTranscriptSegments(transcript, within: requestedRange)
        guard let first = relevant.first, let last = relevant.last else { return 0 }
        let meaningfulSpan = max(
            1,
            min(last.endMs, requestedRange.endMs)
                - max(first.startMs, requestedRange.startMs)
        )
        let rounded = Int((Double(meaningfulSpan) / 18_000).rounded())
        return min(maximumChapterCountPerRequest, max(1, rounded))
    }

    public static func acceptableChapterCountRange(
        transcript: [TranscriptSegment],
        within requestedRange: MillisecondRange
    ) -> ClosedRange<Int> {
        let target = recommendedChapterCount(transcript: transcript, within: requestedRange)
        guard target > 0 else { return 0...0 }
        let lowerBound = target <= 2 ? 1 : target - 1
        let upperBound = min(maximumChapterCountPerRequest, target + 1)
        return lowerBound...upperBound
    }

    public static func validate(
        _ chapters: [ChapterMarker],
        for request: ContentAnalysisRequest
    ) throws {
        try AnalysisResultValidator.validateChapters(chapters, within: request.projectDurationMs)
        let relevant = usableTranscriptSegments(request.transcript, within: request.requestedRange)
        guard !relevant.isEmpty else {
            throw RecorderAIError.invalidAnalysisResult("Es ist kein verwertbares Transkript für Kapitel vorhanden")
        }

        try validateProposalShape(chapters, relevant: relevant, request: request)

        for (index, chapter) in chapters.enumerated() {
            guard chapters.count == 1 || chapter.endMs - chapter.startMs >= minimumChapterDurationMs else {
                throw RecorderAIError.invalidAnalysisResult(
                    "Automatisches Kapitel \(index + 1) ist kürzer als \(minimumChapterDurationMs) ms"
                )
            }
        }

        let everySegmentIsCovered = relevant.allSatisfy { segment in
            let startMs = max(segment.startMs, request.requestedRange.startMs)
            let endMs = min(segment.endMs, request.requestedRange.endMs)
            return chapters.contains { chapter in
                chapter.endMs > startMs && chapter.startMs < endMs
            }
        }
        guard everySegmentIsCovered else {
            throw RecorderAIError.invalidAnalysisResult(
                "Die automatischen Kapitel decken nicht alle verwertbaren Transkriptsegmente ab"
            )
        }
    }

    /// Keeps the model's ordered semantic metadata while deterministically
    /// snapping its suggested sections to a complete, usable partition of the
    /// real transcript. A dynamic-programming pass chooses boundaries closest
    /// to the model proposal without ever inventing a timestamp. This turns a
    /// nearly valid local-model result (for example a 5.7-second intro) into a
    /// stable navigation structure instead of discarding the whole response.
    public static func normalizedChapters(
        _ chapters: [ChapterMarker],
        for request: ContentAnalysisRequest
    ) throws -> [ChapterMarker] {
        let relevant = usableTranscriptSegments(request.transcript, within: request.requestedRange)
        guard !relevant.isEmpty else {
            throw RecorderAIError.invalidAnalysisResult("Es ist kein verwertbares Transkript für Kapitel vorhanden")
        }
        try validateProposalShape(chapters, relevant: relevant, request: request)
        guard chapters.count <= relevant.count else {
            throw RecorderAIError.invalidAnalysisResult(
                "Für die automatische Kapitelzahl sind zu wenige Transkriptsegmente vorhanden"
            )
        }
        guard chapters.count > 1 else {
            let only = chapters[0]
            let normalized = [ChapterMarker(
                id: only.id,
                startMs: clippedStart(of: relevant[0], request: request),
                endMs: clippedEnd(of: relevant[relevant.count - 1], request: request),
                title: only.title,
                summary: only.summary,
                keywords: only.keywords
            )]
            try validate(normalized, for: request)
            return normalized
        }

        let chapterCount = chapters.count
        let segmentCount = relevant.count
        let meaningfulStart = clippedStart(of: relevant[0], request: request)
        let meaningfulEnd = clippedEnd(of: relevant[segmentCount - 1], request: request)
        let idealDuration = max(1, (meaningfulEnd - meaningfulStart) / Int64(chapterCount))
        let infinity = Int64.max / 4
        var scores = Array(
            repeating: Array(repeating: infinity, count: segmentCount + 1),
            count: chapterCount + 1
        )
        var predecessors = Array(
            repeating: Array(repeating: -1, count: segmentCount + 1),
            count: chapterCount + 1
        )
        scores[0][0] = 0

        for completedChapters in 1...chapterCount {
            let remainingChapters = chapterCount - completedChapters
            let minimumEnd = completedChapters
            let maximumEnd = segmentCount - remainingChapters
            guard minimumEnd <= maximumEnd else { continue }
            for endIndex in minimumEnd...maximumEnd {
                let minimumStart = completedChapters - 1
                guard minimumStart < endIndex else { continue }
                for startIndex in minimumStart..<endIndex {
                    let previousScore = scores[completedChapters - 1][startIndex]
                    guard previousScore < infinity else { continue }
                    let groupStart = clippedStart(of: relevant[startIndex], request: request)
                    let groupEnd = clippedEnd(of: relevant[endIndex - 1], request: request)
                    let duration = groupEnd - groupStart
                    guard duration >= minimumChapterDurationMs else { continue }

                    let proposal = chapters[completedChapters - 1]
                    let boundaryPenalty = distance(groupStart, proposal.startMs)
                        + distance(groupEnd, proposal.endMs)
                    let balancePenalty = distance(duration, idealDuration) / 4
                    let candidateScore = previousScore + boundaryPenalty + balancePenalty
                    if candidateScore < scores[completedChapters][endIndex] {
                        scores[completedChapters][endIndex] = candidateScore
                        predecessors[completedChapters][endIndex] = startIndex
                    }
                }
            }
        }

        guard scores[chapterCount][segmentCount] < infinity else {
            throw RecorderAIError.invalidAnalysisResult(
                "Die vorgeschlagenen Kapitel lassen sich nicht in ausreichend lange Abschnitte aufteilen"
            )
        }

        var partitions = Array(repeating: 0..<0, count: chapterCount)
        var endIndex = segmentCount
        for completedChapters in stride(from: chapterCount, through: 1, by: -1) {
            let startIndex = predecessors[completedChapters][endIndex]
            guard startIndex >= 0 else {
                throw RecorderAIError.invalidAnalysisResult("Die Kapitelgrenzen konnten nicht stabilisiert werden")
            }
            partitions[completedChapters - 1] = startIndex..<endIndex
            endIndex = startIndex
        }

        let normalized = zip(chapters, partitions).map { chapter, partition in
            ChapterMarker(
                id: chapter.id,
                startMs: clippedStart(of: relevant[partition.lowerBound], request: request),
                endMs: clippedEnd(of: relevant[partition.upperBound - 1], request: request),
                title: chapter.title,
                summary: chapter.summary,
                keywords: chapter.keywords
            )
        }
        try validate(normalized, for: request)
        return normalized
    }

    public static func isUncertaintyMarker(_ text: String) -> Bool {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "[unverständlich]" || normalized == "[inaudible]"
    }

    private static func containsUncertaintyMarker(_ text: String) -> Bool {
        let normalized = text.lowercased()
        return normalized.contains("[unverständlich]") || normalized.contains("[inaudible]")
    }

    private static func validateProposalShape(
        _ chapters: [ChapterMarker],
        relevant: [TranscriptSegment],
        request: ContentAnalysisRequest
    ) throws {
        let countRange = acceptableChapterCountRange(
            transcript: request.transcript,
            within: request.requestedRange
        )
        guard countRange.contains(chapters.count) else {
            throw RecorderAIError.invalidAnalysisResult(
                "Die automatische Kapitelzahl liegt außerhalb des sinnvollen Bereichs \(countRange.lowerBound)-\(countRange.upperBound)"
            )
        }

        let allowedStarts = Set(relevant.map { clippedStart(of: $0, request: request) })
        let allowedEnds = Set(relevant.map { clippedEnd(of: $0, request: request) })
        var previousEnd = request.requestedRange.startMs
        var seenIDs = Set<UUID>()
        for (index, chapter) in chapters.enumerated() {
            let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let summary = chapter.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            let titleWordCount = title.split(whereSeparator: { $0.isWhitespace }).count
            guard seenIDs.insert(chapter.id).inserted,
                  chapter.startMs >= previousEnd,
                  chapter.endMs > chapter.startMs,
                  chapter.startMs >= request.requestedRange.startMs,
                  chapter.endMs <= request.requestedRange.endMs
            else {
                throw RecorderAIError.invalidAnalysisResult(
                    "Automatisches Kapitel \(index + 1) ist nicht sortiert oder liegt außerhalb des gewählten Bereichs"
                )
            }
            previousEnd = chapter.endMs
            guard allowedStarts.contains(chapter.startMs), allowedEnds.contains(chapter.endMs) else {
                throw RecorderAIError.invalidAnalysisResult(
                    "Automatisches Kapitel \(index + 1) verwendet keine gelieferte Transkriptgrenze"
                )
            }
            guard title.count <= maximumTitleLength,
                  (1...maximumTitleWordCount).contains(titleWordCount)
            else {
                throw RecorderAIError.invalidAnalysisResult(
                    "Automatisches Kapitel \(index + 1) hat eine ungeeignete Titellänge"
                )
            }
            guard summary.count <= maximumSummaryLength else {
                throw RecorderAIError.invalidAnalysisResult(
                    "Automatisches Kapitel \(index + 1) hat eine ungeeignete Zusammenfassungslänge"
                )
            }
            guard !containsUncertaintyMarker(title), !containsUncertaintyMarker(summary) else {
                throw RecorderAIError.invalidAnalysisResult(
                    "Automatisches Kapitel \(index + 1) basiert auf unsicher erkannter Sprache"
                )
            }
            guard (chapter.keywords?.count ?? 0) <= maximumKeywordCount,
                  chapter.keywords?.contains(where: containsUncertaintyMarker) != true
            else {
                throw RecorderAIError.invalidAnalysisResult(
                    "Automatisches Kapitel \(index + 1) enthält ungeeignete Stichwörter"
                )
            }
        }
    }

    private static func clippedStart(
        of segment: TranscriptSegment,
        request: ContentAnalysisRequest
    ) -> Int64 {
        max(segment.startMs, request.requestedRange.startMs)
    }

    private static func clippedEnd(
        of segment: TranscriptSegment,
        request: ContentAnalysisRequest
    ) -> Int64 {
        min(segment.endMs, request.requestedRange.endMs)
    }

    private static func distance(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        lhs >= rhs ? lhs - rhs : rhs - lhs
    }
}
