@preconcurrency import AVFoundation
import AppKit
import CoreMedia
import Foundation
import QuartzCore
import RecorderCore

struct RecorderMediaComposition: @unchecked Sendable {
    let composition: AVMutableComposition
    let videoComposition: AVVideoComposition
    let audioMix: AVMutableAudioMix?
    let trackIDsByTimelineType: [TimelineTrackType: CMPersistentTrackID]
    let renderSize: CGSize
    let duration: CMTime
}

enum RecorderMediaCompositionPurpose: Equatable, Sendable {
    case playback
    case offlineRender

    var includesCoreAnimationOverlays: Bool {
        self == .offlineRender
    }
}

enum RecorderMediaCompositionError: LocalizedError {
    case missingScreenTrack
    case missingMedia(String)
    case unreadableMedia(String)
    case emptyTimeline

    var errorDescription: String? {
        switch self {
        case .missingScreenTrack:
            L10n.string("recorder.render.screenMissing", "Das Projekt enthält keine renderbare Bildschirmspur.")
        case .missingMedia:
            L10n.string("recorder.render.mediaMissing", "Eine benötigte Projektdatei fehlt.")
        case .unreadableMedia:
            L10n.string("recorder.render.mediaUnreadable", "Eine Projektdatei kann nicht gelesen werden.")
        case .emptyTimeline:
            L10n.string("recorder.render.timelineEmpty", "Die Timeline enthält keinen exportierbaren Inhalt.")
        }
    }
}

actor RecorderMediaCompositionBuilder {
    struct InsertedTrack {
        var timelineTrack: TimelineTrack
        var compositionTrack: AVMutableCompositionTrack
        var firstNaturalSize: CGSize
        var firstPreferredTransform: CGAffineTransform
    }

    func build(
        document: RecorderProjectDocument,
        bundleURL: URL,
        maximumRenderDimension: CGFloat? = nil,
        maximumRenderWidth: CGFloat? = nil,
        maximumFramesPerSecond: Int? = nil,
        burnsInCaptions: Bool = false,
        purpose: RecorderMediaCompositionPurpose
    ) async throws -> RecorderMediaComposition {
        try RecorderProjectValidator.validate(document)
        let durationMs = document.manifest.timeline.durationMs
        guard durationMs > 0 else { throw RecorderMediaCompositionError.emptyTimeline }

        let composition = AVMutableComposition()
        let mediaByReference = Dictionary(
            uniqueKeysWithValues: document.manifest.media.map { ($0.sourceReferenceID, $0) }
        )
        var inserted: [TimelineTrackType: InsertedTrack] = [:]

        for timelineTrack in document.manifest.timeline.tracks {
            let mediaType: AVMediaType
            switch timelineTrack.type {
            case .screen, .webcam:
                mediaType = .video
            case .systemAudio, .microphone:
                mediaType = .audio
            default:
                continue
            }
            guard let target = composition.addMutableTrack(
                withMediaType: mediaType,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                throw RecorderMediaCompositionError.unreadableMedia(timelineTrack.type.rawValue)
            }
            var naturalSize = CGSize(
                width: document.manifest.source.sourceWidth,
                height: document.manifest.source.sourceHeight
            )
            var preferredTransform = CGAffineTransform.identity
            var insertedAny = false

            for clip in timelineTrack.clips.sorted(by: Self.clipOrder) {
                guard let reference = mediaByReference[clip.sourceReferenceID] else {
                    throw RecorderMediaCompositionError.missingMedia(clip.sourceReferenceID)
                }
                let sourceURL = try PackagePathPolicy.resolvedURL(
                    for: reference.relativePath,
                    below: bundleURL
                )
                guard FileManager.default.fileExists(atPath: sourceURL.path) else {
                    throw RecorderMediaCompositionError.missingMedia(reference.sourceReferenceID)
                }
                let asset = AVURLAsset(url: sourceURL)
                guard let sourceTrack = try await asset.loadTracks(withMediaType: mediaType).first else {
                    throw RecorderMediaCompositionError.unreadableMedia(reference.sourceReferenceID)
                }
                if !insertedAny, mediaType == .video {
                    naturalSize = try await sourceTrack.load(.naturalSize)
                    preferredTransform = try await sourceTrack.load(.preferredTransform)
                }
                let requestedSourceRange = CMTimeRange(
                    start: Self.time(clip.sourceRange.startMs),
                    duration: Self.time(clip.sourceRange.durationMs)
                )
                let availableSourceRange = try await sourceTrack.load(.timeRange)
                let readableSourceRange = CMTimeRangeGetIntersection(
                    requestedSourceRange,
                    otherRange: availableSourceRange
                )
                guard readableSourceRange.isValid,
                      readableSourceRange.duration.isValid,
                      readableSourceRange.duration.isNumeric,
                      readableSourceRange.duration > .zero
                else {
                    throw RecorderMediaCompositionError.unreadableMedia(reference.sourceReferenceID)
                }
                let leadingUnavailableDuration = CMTimeSubtract(
                    readableSourceRange.start,
                    requestedSourceRange.start
                )
                let insertionTime = CMTimeAdd(
                    Self.time(clip.projectStartMs),
                    max(leadingUnavailableDuration, .zero)
                )
                try target.insertTimeRange(
                    readableSourceRange,
                    of: sourceTrack,
                    at: insertionTime
                )
                insertedAny = true
            }
            if insertedAny {
                inserted[timelineTrack.type] = InsertedTrack(
                    timelineTrack: timelineTrack,
                    compositionTrack: target,
                    firstNaturalSize: naturalSize,
                    firstPreferredTransform: preferredTransform
                )
            } else {
                // Empty timeline tracks must not survive in the composition.
                // The transcription source selector maps composition audio
                // tracks to the non-empty system/microphone tracks by order;
                // retaining an empty predecessor could mute the real source.
                composition.removeTrack(target)
            }
        }

        guard let screen = inserted[.screen] else {
            throw RecorderMediaCompositionError.missingScreenTrack
        }
        let renderSize = Self.renderSize(
            sourceWidth: document.manifest.source.sourceWidth,
            sourceHeight: document.manifest.source.sourceHeight,
            maximumDimension: maximumRenderDimension,
            maximumWidth: maximumRenderWidth
        )
        let duration = Self.time(durationMs)
        let videoComposition = makeVideoComposition(
            document: document,
            screen: screen,
            webcam: inserted[.webcam],
            renderSize: renderSize,
            duration: duration,
            framesPerSecond: maximumFramesPerSecond.map {
                min(max($0, 1), max(document.manifest.source.framesPerSecond, 1))
            } ?? max(document.manifest.source.framesPerSecond, 1),
            burnsInCaptions: burnsInCaptions,
            includesCoreAnimationOverlays: purpose.includesCoreAnimationOverlays
        )
        let audioMix = makeAudioMix(
            tracks: [inserted[.systemAudio], inserted[.microphone]].compactMap { $0 }
        )
        return RecorderMediaComposition(
            composition: composition,
            videoComposition: videoComposition,
            audioMix: audioMix,
            trackIDsByTimelineType: inserted.mapValues { $0.compositionTrack.trackID },
            renderSize: renderSize,
            duration: duration
        )
    }

}
