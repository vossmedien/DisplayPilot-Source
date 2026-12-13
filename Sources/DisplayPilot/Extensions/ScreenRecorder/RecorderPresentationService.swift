import Foundation
import RecorderCore

enum RecorderPresentationService {
    static func apply(
        _ preset: RecorderPresentationPreset,
        to document: inout RecorderProjectDocument
    ) {
        let preset = preset.normalized()
        if let screenIndex = document.manifest.timeline.tracks.firstIndex(where: { $0.type == .screen }) {
            document.manifest.timeline.tracks[screenIndex].metadata.merge(preset.screenTrackMetadata) { _, new in new }
        }

        for trackIndex in document.manifest.timeline.tracks.indices
        where document.manifest.timeline.tracks[trackIndex].type == .webcam {
            for clipIndex in document.manifest.timeline.tracks[trackIndex].clips.indices {
                document.manifest.timeline.tracks[trackIndex].clips[clipIndex].transform = preset.webcamTransform
            }
        }

        let cursorTrackIndex: Int
        if let existing = document.manifest.timeline.tracks.firstIndex(where: { $0.type == .cursorEvents }) {
            cursorTrackIndex = existing
        } else {
            document.manifest.timeline.tracks.append(TimelineTrack(type: .cursorEvents, name: "Cursor"))
            cursorTrackIndex = document.manifest.timeline.tracks.index(before: document.manifest.timeline.tracks.endIndex)
        }
        let cursor = preset.cursorPresentation
        document.manifest.timeline.tracks[cursorTrackIndex].metadata[RecorderCursorMetadataKey.haloDiameter] =
            String(cursor.haloDiameter)
        document.manifest.timeline.tracks[cursorTrackIndex].metadata[RecorderCursorMetadataKey.clickHighlight] =
            cursor.showsClickHighlight ? "enabled" : "disabled"

        let baseZoomID = StableUUID.derived(
            from: document.manifest.projectID,
            discriminator: "displaypilot.presentation.base-zoom"
        )
        document.zoomKeyframes.removeAll { $0.id == baseZoomID }
        if preset.baseZoomScale > 1.001 {
            document.zoomKeyframes.append(ZoomKeyframe(
                id: baseZoomID,
                timeMs: 0,
                scale: preset.baseZoomScale,
                focusX: 0.5,
                focusY: 0.5,
                isSuggested: false,
                isAccepted: true
            ))
            document.zoomKeyframes.sort { ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString) }
        }
    }

    static func presetID(in document: RecorderProjectDocument) -> String? {
        document.manifest.timeline.tracks
            .first(where: { $0.type == .screen })?
            .metadata[RecorderPresentationMetadataKey.presetID]
    }
}

struct RecorderResolvedCanvasPresentation: Equatable, Sendable {
    var background: RecorderCanvasBackground
    var paddingFraction: Double
    var cornerRadiusFraction: Double
    var shadowStrength: Double

    init(metadata: [String: String]) {
        background = RecorderCanvasBackground(
            rawValue: metadata[RecorderPresentationMetadataKey.background] ?? ""
        ) ?? .transparent
        paddingFraction = Self.number(
            metadata[RecorderPresentationMetadataKey.paddingFraction],
            in: 0 ... 0.18
        )
        cornerRadiusFraction = Self.number(
            metadata[RecorderPresentationMetadataKey.cornerRadiusFraction],
            in: 0 ... 0.08
        )
        shadowStrength = Self.number(
            metadata[RecorderPresentationMetadataKey.shadowStrength],
            in: 0 ... 1
        )
    }

    var isStyled: Bool {
        background != .transparent || paddingFraction > 0 || cornerRadiusFraction > 0 || shadowStrength > 0
    }

    private static func number(_ rawValue: String?, in range: ClosedRange<Double>) -> Double {
        guard let rawValue, let value = Double(rawValue), value.isFinite else { return 0 }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
