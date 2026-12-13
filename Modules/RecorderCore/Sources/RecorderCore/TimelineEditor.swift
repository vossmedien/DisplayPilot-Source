import Foundation

public enum TimelineEditor {
    public static func split(
        document: inout RecorderProjectDocument,
        at timeMs: Int64,
        checkpointAt: Date
    ) throws {
        guard timeMs > 0, timeMs < document.manifest.timeline.durationMs else {
            throw RecorderCoreError.invalidEdit("split is outside the timeline")
        }
        var splitCount = 0
        for trackIndex in document.manifest.timeline.tracks.indices {
            var output: [TimelineClip] = []
            for clip in document.manifest.timeline.tracks[trackIndex].clips {
                guard clip.projectStartMs < timeMs, timeMs < clip.projectEndMs else {
                    output.append(clip)
                    continue
                }
                let offset = timeMs - clip.projectStartMs
                var left = clip
                var right = clip
                left.sourceRange = try MillisecondRange(
                    startMs: clip.sourceRange.startMs,
                    endMs: clip.sourceRange.startMs + offset
                )
                left.audio.fadeOutMs = 0
                right.id = StableUUID.derived(
                    from: clip.id,
                    discriminator: "split:\(timeMs):\(clip.sourceRange.startMs + offset)"
                )
                right.linkedGroupID = clip.linkedGroupID.map {
                    StableUUID.derived(from: $0, discriminator: "split:\(timeMs)")
                }
                right.sourceRange = try MillisecondRange(
                    startMs: clip.sourceRange.startMs + offset,
                    endMs: clip.sourceRange.endMs
                )
                right.projectStartMs = timeMs
                right.audio.fadeInMs = 0
                output.append(contentsOf: [left, right])
                splitCount += 1
            }
            document.manifest.timeline.tracks[trackIndex].clips = output
        }
        guard splitCount > 0 else { throw RecorderCoreError.invalidEdit("no clip crosses split") }
        touch(&document, checkpointAt: checkpointAt)
        try RecorderProjectValidator.validate(document)
    }

    public static func rippleDelete(
        document: inout RecorderProjectDocument,
        range: MillisecondRange,
        checkpointAt: Date
    ) throws {
        guard range.endMs <= document.manifest.timeline.durationMs else {
            throw RecorderCoreError.invalidEdit("delete exceeds timeline")
        }
        for trackIndex in document.manifest.timeline.tracks.indices {
            document.manifest.timeline.tracks[trackIndex].clips = try document.manifest
                .timeline.tracks[trackIndex].clips.flatMap { clip in
                    try deleting(range, from: clip)
                }
        }
        document.transcript.segments = document.transcript.segments.compactMap {
            shiftedAnnotation($0, deleting: range)
        }
        document.chapters.chapters = document.chapters.chapters.compactMap {
            shiftedChapter($0, deleting: range)
        }
        document.cursorEvents = document.cursorEvents.compactMap { event in
            guard event.timeMs < range.startMs || event.timeMs >= range.endMs else { return nil }
            var shifted = event
            if shifted.timeMs >= range.endMs { shifted.timeMs -= range.durationMs }
            return shifted
        }
        document.zoomKeyframes = document.zoomKeyframes.compactMap { keyframe in
            guard keyframe.timeMs < range.startMs || keyframe.timeMs >= range.endMs else { return nil }
            var shifted = keyframe
            if shifted.timeMs >= range.endMs { shifted.timeMs -= range.durationMs }
            return shifted
        }
        touch(&document, checkpointAt: checkpointAt)
        try RecorderProjectValidator.validate(document)
    }

    public static func reorderLinkedGroups(
        document: inout RecorderProjectDocument,
        orderedGroupIDs: [UUID],
        checkpointAt: Date
    ) throws {
        var candidate = document
        guard let screenIndex = candidate.manifest.timeline.tracks.firstIndex(where: { $0.type == .screen }) else {
            throw RecorderCoreError.invalidEdit("screen track is missing")
        }
        let screenClips = candidate.manifest.timeline.tracks[screenIndex].clips
        let anchoredContent = sourceAnchoredContent(
            in: candidate,
            screenClips: screenClips
        )
        let existing = screenClips.compactMap(\.linkedGroupID)
        guard existing.count == screenClips.count,
              Set(existing) == Set(orderedGroupIDs),
              existing.count == orderedGroupIDs.count
        else { throw RecorderCoreError.invalidEdit("group order is incomplete") }

        let screenByGroup = Dictionary(uniqueKeysWithValues: screenClips.compactMap { clip in
            clip.linkedGroupID.map { ($0, clip) }
        })
        var nextStart = screenClips.map(\.projectStartMs).min() ?? 0
        var startByGroup: [UUID: Int64] = [:]
        for groupID in orderedGroupIDs {
            guard let clip = screenByGroup[groupID] else {
                throw RecorderCoreError.invalidLinkedGroup(groupID)
            }
            startByGroup[groupID] = nextStart
            nextStart += clip.durationMs
        }
        for trackIndex in candidate.manifest.timeline.tracks.indices {
            candidate.manifest.timeline.tracks[trackIndex].clips = candidate.manifest.timeline
                .tracks[trackIndex].clips.map { clip in
                    var moved = clip
                    if let groupID = clip.linkedGroupID, let start = startByGroup[groupID] {
                        moved.projectStartMs = start
                    }
                    return moved
                }
                .sorted { ($0.projectStartMs, $0.id.uuidString) < ($1.projectStartMs, $1.id.uuidString) }
        }
        try remapSourceAnchoredContent(&candidate, anchors: anchoredContent)
        touch(&candidate, checkpointAt: checkpointAt)
        try RecorderProjectValidator.validate(candidate)
        document = candidate
    }

    private static func touch(_ document: inout RecorderProjectDocument, checkpointAt: Date) {
        document.manifest.modifiedAt = checkpointAt
        document.recovery.autosaveSequence += 1
        document.recovery.lastCheckpointAt = checkpointAt
    }
}
