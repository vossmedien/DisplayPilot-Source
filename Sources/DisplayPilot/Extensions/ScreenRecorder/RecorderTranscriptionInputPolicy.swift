import RecorderAI
import RecorderCore

enum RecorderTranscriptionInputPolicy {
    private static let hardCutTimingToleranceMs: Int64 = 200
    private static let maximumHardCutFragmentDurationMs: Int64 = 2_000
    private static let maximumHardCutFragmentWordCount = 4
    private static let maximumTrustedHardCutConfidence = 0.85

    static func hasAudioSource(
        _ source: TranscriptionInputSource,
        in document: RecorderProjectDocument
    ) -> Bool {
        let trackTypes = Set(document.manifest.timeline.tracks.compactMap { track in
            track.clips.isEmpty ? nil : track.type
        })
        switch source {
        case .microphone:
            return trackTypes.contains(.microphone)
        case .systemAudio:
            return trackTypes.contains(.systemAudio)
        case .exportMix:
            return trackTypes.contains(.microphone) || trackTypes.contains(.systemAudio)
        default:
            return false
        }
    }

    /// Returns non-overlapping project ranges in which the selected source is
    /// physically continuous. Every source-clip boundary remains a boundary,
    /// even when two clips are adjacent on the edited timeline.
    static func uninterruptedAudioRanges(
        _ source: TranscriptionInputSource,
        in document: RecorderProjectDocument
    ) -> [MillisecondRange] {
        let selectedTypes: Set<TimelineTrackType>
        switch source {
        case .microphone:
            selectedTypes = [.microphone]
        case .systemAudio:
            selectedTypes = [.systemAudio]
        case .exportMix:
            selectedTypes = [.microphone, .systemAudio]
        default:
            return []
        }

        let duration = document.manifest.timeline.durationMs
        let clips = document.manifest.timeline.tracks
            .filter { selectedTypes.contains($0.type) }
            .flatMap(\.clips)
            .filter { clip in
                clip.projectStartMs >= 0 &&
                    clip.projectStartMs < duration &&
                    clip.projectEndMs > clip.projectStartMs
            }
        guard !clips.isEmpty else { return [] }

        let boundaries = Set(clips.flatMap { clip in
            [clip.projectStartMs, min(clip.projectEndMs, duration)]
        }).sorted()
        guard boundaries.count > 1 else { return [] }

        return zip(boundaries, boundaries.dropFirst()).compactMap { pair in
            let (start, end) = pair
            guard start < end,
                  clips.contains(where: {
                      $0.projectStartMs <= start && $0.projectEndMs >= end
                  })
            else { return nil }
            return try? MillisecondRange(startMs: start, endMs: end)
        }
    }

    /// Marks only short, low-confidence speech fragments touching a physical
    /// pause/resume boundary. The exact decoder text remains in `rawText`, so
    /// users can audit and restore it. Long or confidently recognized sentences
    /// immediately after resuming are deliberately left untouched.
    static func markingLowConfidenceHardCutFragments(
        _ segments: [TranscriptSegment],
        in range: MillisecondRange,
        languageCode: String,
        hasHardCutStart: Bool,
        hasHardCutEnd: Bool
    ) -> [TranscriptSegment] {
        guard !segments.isEmpty, hasHardCutStart || hasHardCutEnd else { return segments }
        var candidateIndices = Set<Int>()
        if hasHardCutStart,
           let firstIndex = segments.indices.first,
           segments[firstIndex].startMs <= range.startMs + hardCutTimingToleranceMs {
            candidateIndices.insert(firstIndex)
        }
        if hasHardCutEnd,
           let lastIndex = segments.indices.last,
           segments[lastIndex].endMs >= range.endMs - hardCutTimingToleranceMs {
            candidateIndices.insert(lastIndex)
        }

        var result = segments
        for index in candidateIndices where isUncertainHardCutFragment(result[index]) {
            var marked = result[index]
            marked.rawText = marked.rawText ?? marked.text
            marked.text = "[unverständlich]"
            marked.refinementProvenance = AnalysisProvenance(
                provider: "local-hard-cut-guard",
                model: "RecorderAudioSeamGuard",
                promptVersion: "low-confidence-hard-cut-v1",
                schemaVersion: 1,
                language: languageCode,
                processedRange: (try? MillisecondRange(
                    startMs: marked.startMs,
                    endMs: marked.endMs
                )) ?? range
            )
            result[index] = marked
        }
        return result
    }

    private static func isUncertainHardCutFragment(_ segment: TranscriptSegment) -> Bool {
        guard segment.text != "[unverständlich]",
              let confidence = segment.confidence,
              confidence < maximumTrustedHardCutConfidence,
              segment.endMs - segment.startMs <= maximumHardCutFragmentDurationMs
        else { return false }
        let words = segment.text.split(whereSeparator: {
            !$0.isLetter && !$0.isNumber
        })
        return !words.isEmpty && words.count <= maximumHardCutFragmentWordCount
    }
}
