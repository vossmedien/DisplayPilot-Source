import Foundation

public enum RecorderProjectValidator {
    public static func validate(_ document: RecorderProjectDocument) throws {
        let manifest = document.manifest
        guard manifest.schemaVersion == RecorderProjectManifest.currentSchemaVersion else {
            throw RecorderCoreError.unsupportedSchemaVersion(manifest.schemaVersion)
        }
        try validateTimeline(manifest.timeline)
        try validateMedia(manifest.media)
        try validateMediaReferences(timeline: manifest.timeline, media: manifest.media)
        try validateCapturePerformance(manifest.capturePerformance)
        let duration = manifest.timeline.durationMs
        try validateTranscript(document.transcript, durationMs: duration)
        try validateChapters(document.chapters, durationMs: duration)
        try validateSourceAnchors(
            transcript: document.transcript.segments,
            cursorEvents: document.cursorEvents,
            media: manifest.media
        )
        try validateCursorEvents(document.cursorEvents, durationMs: duration)
        try validateZoomKeyframes(document.zoomKeyframes, durationMs: duration)
    }

    public static func validateTimeline(_ timeline: RecorderTimeline) throws {
        guard timeline.schemaVersion == 1 else {
            throw RecorderCoreError.unsupportedSchemaVersion(timeline.schemaVersion)
        }
        try requireUnique(timeline.tracks.map(\.id))
        try requireUnique(timeline.tracks.flatMap(\.clips).map(\.id))
        for track in timeline.tracks {
            try validateTrack(track)
        }
        let linked = Dictionary(grouping: timeline.tracks.flatMap(\.clips)) { $0.linkedGroupID }
        for (groupID, clips) in linked {
            guard let groupID else { continue }
            let ranges = Set(clips.map { "\($0.projectStartMs):\($0.projectEndMs)" })
            guard ranges.count == 1 else { throw RecorderCoreError.invalidLinkedGroup(groupID) }
        }
    }

    private static func validateTrack(_ track: TimelineTrack) throws {
        var previousEnd: Int64 = 0
        for (index, clip) in track.clips.enumerated() {
            let (projectEnd, projectEndOverflow) = clip.projectStartMs.addingReportingOverflow(clip.durationMs)
            let (fadeDuration, fadeOverflow) = clip.audio.fadeInMs.addingReportingOverflow(clip.audio.fadeOutMs)
            guard !clip.sourceReferenceID.isEmpty,
                  clip.projectStartMs >= 0,
                  !projectEndOverflow,
                  clip.audio.fadeInMs >= 0,
                  clip.audio.fadeOutMs >= 0,
                  !fadeOverflow,
                  fadeDuration <= clip.durationMs,
                  clip.audio.gainDecibels.isFinite,
                  (-96...24).contains(clip.audio.gainDecibels),
                  clip.transform.positionX.isFinite,
                  clip.transform.positionY.isFinite,
                  (0...1).contains(clip.transform.positionX),
                  (0...1).contains(clip.transform.positionY),
                  clip.transform.scale.isFinite,
                  clip.transform.scale > 0,
                  clip.transform.opacity.isFinite,
                  (0...1).contains(clip.transform.opacity)
            else {
                throw RecorderCoreError.invalidEdit("invalid clip \(clip.id)")
            }
            let crops = [
                clip.transform.cropTop, clip.transform.cropLeading,
                clip.transform.cropBottom, clip.transform.cropTrailing
            ]
            guard crops.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
                  clip.transform.cropTop + clip.transform.cropBottom < 1,
                  clip.transform.cropLeading + clip.transform.cropTrailing < 1
            else {
                throw RecorderCoreError.invalidEdit("invalid crop \(clip.id)")
            }
            if index > 0, clip.projectStartMs < previousEnd {
                throw RecorderCoreError.overlappingClips(trackID: track.id)
            }
            previousEnd = projectEnd
        }
    }

    private static func validateMedia(_ media: [RecorderMediaReference]) throws {
        try requireUnique(media.map(\.relativePath))
        try requireUnique(media.map(\.sourceReferenceID))
        for reference in media {
            try PackagePathPolicy.validate(reference.relativePath)
            guard !reference.sourceReferenceID.isEmpty,
                  !reference.mediaType.isEmpty,
                  reference.durationMs > 0,
                  reference.byteCount >= 0
            else {
                throw RecorderCoreError.invalidManifestReference(reference.relativePath)
            }
        }
    }

    private static func validateCapturePerformance(_ performance: RecorderCapturePerformance?) throws {
        guard let performance else { return }
        guard performance.schemaVersion == RecorderCapturePerformance.currentSchemaVersion else {
            throw RecorderCoreError.unsupportedSchemaVersion(performance.schemaVersion)
        }
        guard performance.observedScreenFrames >= 0,
              performance.droppedScreenFrames >= 0,
              performance.droppedNonScreenSamples >= 0,
              performance.droppedScreenFrames <= performance.observedScreenFrames
        else { throw RecorderCoreError.invalidEdit("invalid capture performance") }
    }

    private static func validateMediaReferences(
        timeline: RecorderTimeline,
        media: [RecorderMediaReference]
    ) throws {
        let mediaByID = Dictionary(uniqueKeysWithValues: media.map { ($0.sourceReferenceID, $0) })
        for track in timeline.tracks {
            if track.metadata[TimelineTrackMetadataKey.clipStorage] == TimelineClipStorage.inlineMetadata {
                guard track.type == .futureOverlay else {
                    throw RecorderCoreError.invalidEdit(
                        "inline clip storage is only valid for overlay tracks \(track.id)"
                    )
                }
                continue
            }
            for clip in track.clips {
                guard let reference = mediaByID[clip.sourceReferenceID],
                      clip.sourceRange.endMs <= reference.durationMs
                else { throw RecorderCoreError.invalidManifestReference(clip.sourceReferenceID) }
            }
        }
    }

    private static func validateSourceAnchors(
        transcript: [TranscriptSegment],
        cursorEvents: [CursorEvent],
        media: [RecorderMediaReference]
    ) throws {
        let mediaByID = Dictionary(uniqueKeysWithValues: media.map { ($0.sourceReferenceID, $0) })
        for segment in transcript {
            switch (segment.sourceReferenceID, segment.sourceRange) {
            case (nil, nil):
                break
            case (let sourceID?, let sourceRange?):
                guard let reference = mediaByID[sourceID],
                      sourceRange.endMs <= reference.durationMs
                else { throw RecorderCoreError.invalidManifestReference(sourceID) }
            default:
                throw RecorderCoreError.invalidManifestReference(segment.sourceReferenceID ?? "transcript-source-range")
            }
        }
        for event in cursorEvents {
            switch (event.sourceReferenceID, event.sourceTimeMs) {
            case (nil, nil):
                break
            case (let sourceID?, let sourceTimeMs?):
                guard let reference = mediaByID[sourceID],
                      sourceTimeMs >= 0,
                      sourceTimeMs <= reference.durationMs
                else { throw RecorderCoreError.invalidManifestReference(sourceID) }
            default:
                throw RecorderCoreError.invalidManifestReference(event.sourceReferenceID ?? "cursor-source-time")
            }
        }
    }

    private static func validateTranscript(_ document: TranscriptDocument, durationMs: Int64) throws {
        guard document.schemaVersion == 1 else {
            throw RecorderCoreError.unsupportedSchemaVersion(document.schemaVersion)
        }
        try requireUnique(document.segments.map(\.id))
        var lastStart: Int64 = -1
        for segment in document.segments {
            guard segment.startMs >= 0,
                  segment.endMs > segment.startMs,
                  segment.endMs <= durationMs,
                  segment.startMs >= lastStart,
                  !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  segment.confidence.map({ $0.isFinite && (0 ... 1).contains($0) }) ?? true
            else { throw RecorderCoreError.invalidEdit("invalid transcript segment \(segment.id)") }
            lastStart = segment.startMs
        }
    }

    private static func validateChapters(_ document: ChapterDocument, durationMs: Int64) throws {
        guard document.schemaVersion == 1 else {
            throw RecorderCoreError.unsupportedSchemaVersion(document.schemaVersion)
        }
        try requireUnique(document.chapters.map(\.id))
        var previousEnd: Int64 = 0
        for chapter in document.chapters {
            guard chapter.startMs >= previousEnd,
                  chapter.endMs > chapter.startMs,
                  chapter.endMs <= durationMs,
                  !chapter.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw RecorderCoreError.invalidEdit("invalid chapter \(chapter.id)") }
            previousEnd = chapter.endMs
        }
    }

    private static func validateCursorEvents(_ events: [CursorEvent], durationMs: Int64) throws {
        try requireUnique(events.map(\.id))
        guard events.allSatisfy({
            $0.timeMs >= 0 && $0.timeMs <= durationMs &&
                (0...1).contains($0.normalizedX) && (0...1).contains($0.normalizedY) &&
                ($0.deltaX?.isFinite ?? true) && ($0.deltaY?.isFinite ?? true)
        }) else { throw RecorderCoreError.invalidEdit("invalid cursor event") }
    }

    private static func validateZoomKeyframes(_ keyframes: [ZoomKeyframe], durationMs: Int64) throws {
        try requireUnique(keyframes.map(\.id))
        guard keyframes.allSatisfy({
            $0.timeMs >= 0 && $0.timeMs <= durationMs &&
                $0.scale.isFinite && (1...8).contains($0.scale) &&
                (0...1).contains($0.focusX) && (0...1).contains($0.focusY)
        }) else { throw RecorderCoreError.invalidEdit("invalid zoom keyframe") }
    }

    private static func requireUnique<T: Hashable>(_ values: [T]) throws {
        guard Set(values).count == values.count else {
            throw RecorderCoreError.duplicateIdentifier(String(describing: values))
        }
    }
}
