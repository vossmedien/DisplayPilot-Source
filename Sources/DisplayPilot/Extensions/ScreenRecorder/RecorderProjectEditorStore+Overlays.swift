import Foundation
import RecorderCore

extension RecorderProjectEditorStore {
    @discardableResult
    func addOverlay(
        kind: RecorderOverlayKind,
        text: String,
        startMs: Int64,
        durationMs: Int64
    ) throws -> UUID {
        let overlay = RecorderOverlayClip(
            kind: kind,
            text: text,
            startMs: startMs,
            durationMs: durationMs
        )
        try upsertOverlay(overlay)
        return overlay.id
    }

    func updateOverlay(_ overlay: RecorderOverlayClip) throws {
        try upsertOverlay(overlay)
    }

    func removeOverlay(id: UUID) throws {
        try mutate { candidate in
            guard let trackIndex = candidate.manifest.timeline.tracks.firstIndex(where: { $0.type == .futureOverlay }),
                  candidate.manifest.timeline.tracks[trackIndex].clips.contains(where: { $0.id == id })
            else { throw RecorderProjectEditorStoreError.clipMissing(id) }
            candidate.manifest.timeline.tracks[trackIndex].clips.removeAll { $0.id == id }
            if candidate.manifest.timeline.tracks[trackIndex].clips.isEmpty {
                candidate.manifest.timeline.tracks.remove(at: trackIndex)
            }
        }
    }

    private func upsertOverlay(_ overlay: RecorderOverlayClip) throws {
        try mutate { candidate in
            guard let clip = overlay.timelineClip,
                  overlay.startMs <= candidate.manifest.timeline.durationMs,
                  overlay.durationMs <= candidate.manifest.timeline.durationMs - overlay.startMs
            else { throw RecorderProjectEditorStoreError.invalidEditorValue }

            let trackIndex: Int
            if let existing = candidate.manifest.timeline.tracks.firstIndex(where: { $0.type == .futureOverlay }) {
                trackIndex = existing
            } else {
                candidate.manifest.timeline.tracks.append(TimelineTrack(
                    type: .futureOverlay,
                    name: L10n.string("recorder.overlay.track", "Titel & Hinweise"),
                    metadata: [TimelineTrackMetadataKey.clipStorage: TimelineClipStorage.inlineMetadata]
                ))
                trackIndex = candidate.manifest.timeline.tracks.index(before: candidate.manifest.timeline.tracks.endIndex)
            }
            candidate.manifest.timeline.tracks[trackIndex].metadata[TimelineTrackMetadataKey.clipStorage] =
                TimelineClipStorage.inlineMetadata
            if let clipIndex = candidate.manifest.timeline.tracks[trackIndex].clips.firstIndex(where: { $0.id == clip.id }) {
                candidate.manifest.timeline.tracks[trackIndex].clips[clipIndex] = clip
            } else {
                candidate.manifest.timeline.tracks[trackIndex].clips.append(clip)
            }
            candidate.manifest.timeline.tracks[trackIndex].clips.sort {
                ($0.projectStartMs, $0.id.uuidString) < ($1.projectStartMs, $1.id.uuidString)
            }
        }
    }
}
