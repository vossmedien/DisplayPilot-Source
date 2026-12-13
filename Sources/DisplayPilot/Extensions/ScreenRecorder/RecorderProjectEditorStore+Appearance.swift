import Combine
import Foundation
import RecorderCore

extension RecorderProjectEditorStore {
    func applyPresentationPreset(_ preset: RecorderPresentationPreset) throws {
        try mutate { candidate in
            RecorderPresentationService.apply(preset, to: &candidate)
        }
    }

    func setSystemAudio(
        gainDecibels: Double,
        isMuted: Bool,
        fadeInMs: Int64,
        fadeOutMs: Int64,
        clipID: UUID? = nil
    ) throws {
        try setAudio(
            trackType: .systemAudio,
            gainDecibels: gainDecibels,
            isMuted: isMuted,
            fadeInMs: fadeInMs,
            fadeOutMs: fadeOutMs,
            clipID: clipID
        )
    }

    func setMicrophoneAudio(
        gainDecibels: Double,
        isMuted: Bool,
        fadeInMs: Int64,
        fadeOutMs: Int64,
        clipID: UUID? = nil
    ) throws {
        try setAudio(
            trackType: .microphone,
            gainDecibels: gainDecibels,
            isMuted: isMuted,
            fadeInMs: fadeInMs,
            fadeOutMs: fadeOutMs,
            clipID: clipID
        )
    }

    func setWebcamAppearance(transform: TimelineTransform, clipID: UUID? = nil) throws {
        try mutate { candidate in
            guard transform.positionX.isFinite,
                  transform.positionY.isFinite,
                  transform.scale.isFinite,
                  transform.opacity.isFinite,
                  (0 ... 1).contains(transform.positionX),
                  (0 ... 1).contains(transform.positionY),
                  (0.05 ... 10).contains(transform.scale),
                  (0 ... 1).contains(transform.opacity),
                  transform.cropTop.isFinite,
                  transform.cropLeading.isFinite,
                  transform.cropBottom.isFinite,
                  transform.cropTrailing.isFinite,
                  (0 ... 1).contains(transform.cropTop),
                  (0 ... 1).contains(transform.cropLeading),
                  (0 ... 1).contains(transform.cropBottom),
                  (0 ... 1).contains(transform.cropTrailing),
                  transform.cropTop + transform.cropBottom < 1,
                  transform.cropLeading + transform.cropTrailing < 1
            else { throw RecorderProjectEditorStoreError.invalidEditorValue }
            try Self.updateClips(in: &candidate, trackType: .webcam, clipID: clipID) { clip in
                clip.transform = transform
            }
        }
    }

    func setCursorPresentation(_ presentation: RecorderCursorPresentation) throws {
        try mutate { candidate in
            let allowedStyleCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
            guard presentation.scale.isFinite,
                  (0.25 ... 4).contains(presentation.scale),
                  presentation.haloDiameter.isFinite,
                  (8 ... 160).contains(presentation.haloDiameter),
                  (1 ... 64).contains(presentation.style.count),
                  presentation.style.unicodeScalars.allSatisfy(allowedStyleCharacters.contains)
            else { throw RecorderProjectEditorStoreError.invalidEditorValue }

            let trackIndex: Int
            if let existing = candidate.manifest.timeline.tracks.firstIndex(where: { $0.type == .cursorEvents }) {
                trackIndex = existing
            } else {
                candidate.manifest.timeline.tracks.append(TimelineTrack(type: .cursorEvents, name: "Cursor"))
                trackIndex = candidate.manifest.timeline.tracks.index(before: candidate.manifest.timeline.tracks.endIndex)
            }
            candidate.manifest.timeline.tracks[trackIndex].metadata[RecorderCursorMetadataKey.visibility] =
                presentation.isVisible ? "visible" : "hidden"
            candidate.manifest.timeline.tracks[trackIndex].metadata[RecorderCursorMetadataKey.scale] =
                String(presentation.scale)
            candidate.manifest.timeline.tracks[trackIndex].metadata[RecorderCursorMetadataKey.haloDiameter] =
                String(presentation.haloDiameter)
            candidate.manifest.timeline.tracks[trackIndex].metadata[RecorderCursorMetadataKey.clickHighlight] =
                presentation.showsClickHighlight ? "enabled" : "disabled"
            candidate.manifest.timeline.tracks[trackIndex].metadata[RecorderCursorMetadataKey.smoothing] =
                presentation.isSmoothed ? "enabled" : "disabled"
            candidate.manifest.timeline.tracks[trackIndex].metadata[RecorderCursorMetadataKey.style] = presentation.style
        }
    }

    @discardableResult
    func addManualZoomKeyframe(
        timeMs: Int64,
        scale: Double,
        focusX: Double,
        focusY: Double,
        id: UUID = UUID()
    ) throws -> UUID {
        try mutate { candidate in
            candidate.zoomKeyframes.append(ZoomKeyframe(
                id: id,
                timeMs: timeMs,
                scale: scale,
                focusX: focusX,
                focusY: focusY,
                isSuggested: false,
                isAccepted: true
            ))
            Self.sortZoomKeyframes(&candidate)
        }
        return id
    }

    func updateManualZoomKeyframe(
        id: UUID,
        timeMs: Int64,
        scale: Double,
        focusX: Double,
        focusY: Double
    ) throws {
        try mutate { candidate in
            guard let index = candidate.zoomKeyframes.firstIndex(where: { $0.id == id }) else {
                throw RecorderProjectEditorStoreError.zoomKeyframeMissing(id)
            }
            candidate.zoomKeyframes[index].timeMs = timeMs
            candidate.zoomKeyframes[index].scale = scale
            candidate.zoomKeyframes[index].focusX = focusX
            candidate.zoomKeyframes[index].focusY = focusY
            candidate.zoomKeyframes[index].isSuggested = false
            candidate.zoomKeyframes[index].isAccepted = true
            Self.sortZoomKeyframes(&candidate)
        }
    }

    func removeZoomKeyframe(id: UUID) throws {
        try mutate { candidate in
            guard let index = candidate.zoomKeyframes.firstIndex(where: { $0.id == id }) else {
                throw RecorderProjectEditorStoreError.zoomKeyframeMissing(id)
            }
            candidate.zoomKeyframes.remove(at: index)
        }
    }

    func replacePendingAIZoomSuggestions(_ suggestions: [ZoomKeyframe]) throws {
        try mutate { candidate in
            candidate.zoomKeyframes.removeAll { $0.isSuggested && !$0.isAccepted }
            candidate.zoomKeyframes.append(contentsOf: suggestions.map { suggestion in
                var pending = suggestion
                pending.isSuggested = true
                pending.isAccepted = false
                return pending
            })
            Self.sortZoomKeyframes(&candidate)
        }
    }

    @discardableResult
    func generateRuleBasedZoomSuggestions(
        policy: CursorZoomSuggestionPolicy = .trainingDefault
    ) throws -> Int {
        guard let document else { throw RecorderProjectEditorStoreError.projectNotLoaded }
        let suggestions = CursorZoomSuggestionEngine.suggestions(
            cursorEvents: document.cursorEvents,
            durationMs: document.manifest.timeline.durationMs,
            projectID: document.manifest.projectID,
            policy: policy
        )
        try replacePendingAIZoomSuggestions(suggestions)
        return suggestions.count
    }

    func acceptAIZoomSuggestion(id: UUID) throws {
        try mutate { candidate in
            guard let index = candidate.zoomKeyframes.firstIndex(where: { $0.id == id }) else {
                throw RecorderProjectEditorStoreError.zoomKeyframeMissing(id)
            }
            guard candidate.zoomKeyframes[index].isSuggested else {
                throw RecorderProjectEditorStoreError.zoomSuggestionRequired(id)
            }
            candidate.zoomKeyframes[index].isAccepted = true
        }
    }

    func rejectAIZoomSuggestion(id: UUID) throws {
        try mutate { candidate in
            guard let index = candidate.zoomKeyframes.firstIndex(where: { $0.id == id }) else {
                throw RecorderProjectEditorStoreError.zoomKeyframeMissing(id)
            }
            guard candidate.zoomKeyframes[index].isSuggested else {
                throw RecorderProjectEditorStoreError.zoomSuggestionRequired(id)
            }
            candidate.zoomKeyframes.remove(at: index)
        }
    }

}
