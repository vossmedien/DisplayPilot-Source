import Foundation

struct TimelineSourcePointAnchor: Equatable, Sendable {
    var clipID: UUID
    var sourceReferenceID: String
    var sourceTimeMs: Int64
}

struct TimelineSourceRangeAnchor: Equatable, Sendable {
    var start: TimelineSourcePointAnchor
    var end: TimelineSourcePointAnchor
    var coveredClipIDs: [UUID]
}

struct TimelineSourceAnchoredContent: Equatable, Sendable {
    var transcript: [UUID: TimelineSourceRangeAnchor] = [:]
    var chapters: [UUID: TimelineSourceRangeAnchor] = [:]
    var cursorEvents: [UUID: TimelineSourcePointAnchor] = [:]
    var zoomKeyframes: [UUID: TimelineSourcePointAnchor] = [:]
}

extension TimelineEditor {
    static func deleting(_ deletion: MillisecondRange, from clip: TimelineClip) throws -> [TimelineClip] {
        if clip.projectEndMs <= deletion.startMs { return [clip] }
        if clip.projectStartMs >= deletion.endMs {
            var shifted = clip
            shifted.projectStartMs -= deletion.durationMs
            return [shifted]
        }
        let retainedLeft = max(deletion.startMs - clip.projectStartMs, 0)
        let retainedRight = max(clip.projectEndMs - deletion.endMs, 0)
        var output: [TimelineClip] = []
        if retainedLeft > 0 {
            var left = clip
            left.sourceRange = try MillisecondRange(
                startMs: clip.sourceRange.startMs,
                endMs: clip.sourceRange.startMs + retainedLeft
            )
            left.audio.fadeOutMs = 0
            output.append(left)
        }
        if retainedRight > 0 {
            var right = clip
            let removedSourceOffset = deletion.endMs - clip.projectStartMs
            right.id = StableUUID.derived(
                from: clip.id,
                discriminator: "ripple:\(deletion.startMs):\(deletion.endMs)"
            )
            if retainedLeft > 0 {
                right.linkedGroupID = clip.linkedGroupID.map {
                    StableUUID.derived(
                        from: $0,
                        discriminator: "ripple:\(deletion.startMs):\(deletion.endMs)"
                    )
                }
            }
            right.sourceRange = try MillisecondRange(
                startMs: clip.sourceRange.startMs + removedSourceOffset,
                endMs: clip.sourceRange.endMs
            )
            right.projectStartMs = deletion.startMs
            right.audio.fadeInMs = 0
            output.append(right)
        }
        return output
    }

    static func shiftedAnnotation(
        _ segment: TranscriptSegment,
        deleting range: MillisecondRange
    ) -> TranscriptSegment? {
        if segment.endMs <= range.startMs { return segment }
        if segment.startMs >= range.endMs {
            var shifted = segment
            shifted.startMs -= range.durationMs
            shifted.endMs -= range.durationMs
            return shifted
        }
        return nil
    }

    static func shiftedChapter(_ chapter: ChapterMarker, deleting range: MillisecondRange) -> ChapterMarker? {
        if chapter.endMs <= range.startMs { return chapter }
        if chapter.startMs >= range.endMs {
            var shifted = chapter
            shifted.startMs -= range.durationMs
            shifted.endMs -= range.durationMs
            return shifted
        }
        return nil
    }

    static func sourceAnchoredContent(
        in document: RecorderProjectDocument,
        screenClips: [TimelineClip]
    ) -> TimelineSourceAnchoredContent {
        var output = TimelineSourceAnchoredContent()
        for segment in document.transcript.segments {
            if let anchor = sourceRangeAnchor(
                startMs: segment.startMs,
                endMs: segment.endMs,
                screenClips: screenClips
            ) {
                output.transcript[segment.id] = anchor
            }
        }
        for chapter in document.chapters.chapters {
            if let anchor = sourceRangeAnchor(
                startMs: chapter.startMs,
                endMs: chapter.endMs,
                screenClips: screenClips
            ) {
                output.chapters[chapter.id] = anchor
            }
        }
        for event in document.cursorEvents {
            if let anchor = sourcePointAnchor(
                at: event.timeMs,
                edge: .point,
                screenClips: screenClips
            ) {
                output.cursorEvents[event.id] = anchor
            }
        }
        for keyframe in document.zoomKeyframes {
            if let anchor = sourcePointAnchor(
                at: keyframe.timeMs,
                edge: .point,
                screenClips: screenClips
            ) {
                output.zoomKeyframes[keyframe.id] = anchor
            }
        }
        return output
    }

    static func remapSourceAnchoredContent(
        _ document: inout RecorderProjectDocument,
        anchors: TimelineSourceAnchoredContent
    ) throws {
        guard let screen = document.manifest.timeline.tracks.first(where: { $0.type == .screen }) else {
            throw RecorderCoreError.invalidEdit("screen track is missing")
        }
        let durationMs = document.manifest.timeline.durationMs
        document.transcript.segments = try document.transcript.segments.map { segment in
            var mapped = segment
            let segmentDuration = segment.endMs - segment.startMs
            guard segmentDuration > 0, segmentDuration <= durationMs else {
                throw RecorderCoreError.invalidEdit("transcript segment exceeds reordered timeline")
            }
            if let anchor = anchors.transcript[segment.id] {
                guard let range = projectRange(for: anchor, in: screen.clips) else {
                    throw RecorderCoreError.invalidEdit(
                        "transcript segment crosses separated reordered clips"
                    )
                }
                mapped.startMs = range.startMs
                mapped.endMs = range.endMs
                refreshTranscriptSourceAnchor(&mapped, from: anchor)
            } else {
                mapped.startMs = min(max(mapped.startMs, 0), durationMs - segmentDuration)
                mapped.endMs = mapped.startMs + segmentDuration
                mapped.sourceReferenceID = nil
                mapped.sourceRange = nil
            }
            return mapped
        }
        .sorted { ($0.startMs, $0.id.uuidString) < ($1.startMs, $1.id.uuidString) }

        document.chapters.chapters = try remappedChapters(
            document.chapters.chapters,
            anchors: anchors.chapters,
            screenClips: screen.clips,
            durationMs: durationMs
        )

        document.cursorEvents = document.cursorEvents.map { event in
            var mapped = event
            if let anchor = anchors.cursorEvents[event.id],
               let projectTime = projectTime(for: anchor, in: screen.clips) {
                mapped.timeMs = min(max(projectTime, 0), durationMs)
                mapped.sourceReferenceID = anchor.sourceReferenceID
                mapped.sourceTimeMs = anchor.sourceTimeMs
            } else {
                mapped.timeMs = min(max(mapped.timeMs, 0), durationMs)
                mapped.sourceReferenceID = nil
                mapped.sourceTimeMs = nil
            }
            return mapped
        }
        .sorted { ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString) }

        document.zoomKeyframes = document.zoomKeyframes.map { keyframe in
            var mapped = keyframe
            if let anchor = anchors.zoomKeyframes[keyframe.id],
               let projectTime = projectTime(for: anchor, in: screen.clips) {
                mapped.timeMs = min(max(projectTime, 0), durationMs)
            } else {
                mapped.timeMs = min(max(mapped.timeMs, 0), durationMs)
            }
            return mapped
        }
        .sorted { ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString) }
    }

    /// Rebuilds optional persistent transcript anchors from the current screen
    /// timeline. Provider audio chunks are ephemeral and must never become
    /// durable media references.
    public static func anchorTranscriptToScreenSources(
        document: inout RecorderProjectDocument
    ) {
        guard let screen = document.manifest.timeline.tracks.first(where: { $0.type == .screen }) else {
            for index in document.transcript.segments.indices {
                document.transcript.segments[index].sourceReferenceID = nil
                document.transcript.segments[index].sourceRange = nil
            }
            return
        }
        for index in document.transcript.segments.indices {
            guard let anchor = sourceRangeAnchor(
                startMs: document.transcript.segments[index].startMs,
                endMs: document.transcript.segments[index].endMs,
                screenClips: screen.clips
            ) else {
                document.transcript.segments[index].sourceReferenceID = nil
                document.transcript.segments[index].sourceRange = nil
                continue
            }
            refreshTranscriptSourceAnchor(&document.transcript.segments[index], from: anchor)
        }
    }

    private enum TimelineRangeEdge {
        case start
        case end
        case point
    }

    private static func sourceRangeAnchor(
        startMs: Int64,
        endMs: Int64,
        screenClips: [TimelineClip]
    ) -> TimelineSourceRangeAnchor? {
        guard let start = sourcePointAnchor(at: startMs, edge: .start, screenClips: screenClips),
              let end = sourcePointAnchor(at: endMs, edge: .end, screenClips: screenClips)
        else { return nil }
        let coveredClipIDs = screenClips
            .filter { $0.projectStartMs < endMs && startMs < $0.projectEndMs }
            .sorted { ($0.projectStartMs, $0.id.uuidString) < ($1.projectStartMs, $1.id.uuidString) }
            .map(\.id)
        guard !coveredClipIDs.isEmpty else { return nil }
        return TimelineSourceRangeAnchor(start: start, end: end, coveredClipIDs: coveredClipIDs)
    }

    private static func sourcePointAnchor(
        at timeMs: Int64,
        edge: TimelineRangeEdge,
        screenClips: [TimelineClip]
    ) -> TimelineSourcePointAnchor? {
        let clips = screenClips.sorted {
            ($0.projectStartMs, $0.id.uuidString) < ($1.projectStartMs, $1.id.uuidString)
        }
        let clip: TimelineClip?
        switch edge {
        case .start, .point:
            clip = clips.first(where: { $0.projectStartMs <= timeMs && timeMs < $0.projectEndMs })
                ?? clips.last(where: { $0.projectEndMs == timeMs })
        case .end:
            clip = clips.first(where: { $0.projectStartMs < timeMs && timeMs <= $0.projectEndMs })
                ?? clips.first(where: { $0.projectStartMs == timeMs })
        }
        guard let clip else { return nil }
        let offset = timeMs - clip.projectStartMs
        guard offset >= 0, offset <= clip.durationMs else { return nil }
        return TimelineSourcePointAnchor(
            clipID: clip.id,
            sourceReferenceID: clip.sourceReferenceID,
            sourceTimeMs: clip.sourceRange.startMs + offset
        )
    }

    private static func projectTime(
        for anchor: TimelineSourcePointAnchor,
        in screenClips: [TimelineClip]
    ) -> Int64? {
        guard let clip = screenClips.first(where: {
            $0.id == anchor.clipID && $0.sourceReferenceID == anchor.sourceReferenceID
        }) else { return nil }
        let offset = anchor.sourceTimeMs - clip.sourceRange.startMs
        guard offset >= 0, offset <= clip.durationMs else { return nil }
        return clip.projectStartMs + offset
    }

    private static func projectRange(
        for anchor: TimelineSourceRangeAnchor,
        in screenClips: [TimelineClip]
    ) -> MillisecondRange? {
        let orderedClips = screenClips.sorted {
            ($0.projectStartMs, $0.id.uuidString) < ($1.projectStartMs, $1.id.uuidString)
        }
        let indices = anchor.coveredClipIDs.compactMap { clipID in
            orderedClips.firstIndex(where: { $0.id == clipID })
        }
        guard indices.count == anchor.coveredClipIDs.count,
              zip(indices, indices.dropFirst()).allSatisfy({ pair in pair.1 == pair.0 + 1 }),
              let startMs = projectTime(for: anchor.start, in: orderedClips),
              let endMs = projectTime(for: anchor.end, in: orderedClips),
              endMs > startMs
        else { return nil }
        return try? MillisecondRange(startMs: startMs, endMs: endMs)
    }

    private static func refreshTranscriptSourceAnchor(
        _ segment: inout TranscriptSegment,
        from anchor: TimelineSourceRangeAnchor
    ) {
        guard anchor.start.sourceReferenceID == anchor.end.sourceReferenceID,
              anchor.end.sourceTimeMs > anchor.start.sourceTimeMs,
              let range = try? MillisecondRange(
                  startMs: anchor.start.sourceTimeMs,
                  endMs: anchor.end.sourceTimeMs
              )
        else {
            segment.sourceReferenceID = nil
            segment.sourceRange = nil
            return
        }
        segment.sourceReferenceID = anchor.start.sourceReferenceID
        segment.sourceRange = range
    }

    private static func remappedChapters(
        _ chapters: [ChapterMarker],
        anchors: [UUID: TimelineSourceRangeAnchor],
        screenClips: [TimelineClip],
        durationMs: Int64
    ) throws -> [ChapterMarker] {
        let mapped = try chapters.map { chapter in
            let chapterDuration = chapter.endMs - chapter.startMs
            guard chapterDuration > 0, chapterDuration <= durationMs else {
                throw RecorderCoreError.invalidEdit("invalid chapter duration during reorder")
            }
            var result = chapter
            if let anchor = anchors[chapter.id] {
                guard let range = projectRange(for: anchor, in: screenClips) else {
                    throw RecorderCoreError.invalidEdit(
                        "chapter crosses separated reordered clips"
                    )
                }
                result.startMs = range.startMs
                result.endMs = range.endMs
            } else {
                result.startMs = min(max(chapter.startMs, 0), durationMs - chapterDuration)
                result.endMs = result.startMs + chapterDuration
            }
            return result
        }
        .sorted { ($0.startMs, $0.id.uuidString) < ($1.startMs, $1.id.uuidString) }

        var previousEnd: Int64 = 0
        for chapter in mapped {
            guard chapter.startMs >= previousEnd else {
                throw RecorderCoreError.invalidEdit("chapters overlap after reorder")
            }
            previousEnd = chapter.endMs
        }
        return mapped
    }
}
