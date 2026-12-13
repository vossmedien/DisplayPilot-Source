@preconcurrency import AVFoundation
import AppKit
import CoreMedia
import Foundation
import QuartzCore
import RecorderCore

extension RecorderMediaCompositionBuilder {
    func makeVideoComposition(
        document: RecorderProjectDocument,
        screen: InsertedTrack,
        webcam: InsertedTrack?,
        renderSize: CGSize,
        duration: CMTime,
        framesPerSecond: Int,
        burnsInCaptions: Bool,
        includesCoreAnimationOverlays: Bool
    ) -> AVVideoComposition {
        let frameDuration = CMTime(
            value: 1,
            timescale: CMTimeScale(max(framesPerSecond, 1))
        )
        var screenConfiguration = AVVideoCompositionLayerInstruction.Configuration(
            assetTrack: screen.compositionTrack
        )
        applyScreenTransforms(
            document: document,
            configuration: &screenConfiguration,
            naturalSize: screen.firstNaturalSize,
            preferredTransform: screen.firstPreferredTransform,
            renderSize: renderSize
        )
        let screenInstruction = AVVideoCompositionLayerInstruction(
            configuration: screenConfiguration
        )

        var layerInstructions: [AVVideoCompositionLayerInstruction] = []
        if let webcam {
            var webcamConfiguration = AVVideoCompositionLayerInstruction.Configuration(
                assetTrack: webcam.compositionTrack
            )
            applyWebcamTransforms(
                track: webcam.timelineTrack,
                configuration: &webcamConfiguration,
                naturalSize: webcam.firstNaturalSize,
                preferredTransform: webcam.firstPreferredTransform,
                renderSize: renderSize
            )
            let webcamInstruction = AVVideoCompositionLayerInstruction(
                configuration: webcamConfiguration
            )
            layerInstructions.append(webcamInstruction)
        }
        layerInstructions.append(screenInstruction)
        let instruction = AVVideoCompositionInstruction(configuration: .init(
            layerInstructions: layerInstructions,
            timeRange: CMTimeRange(start: .zero, duration: duration)
        ))
        let animationTool = includesCoreAnimationOverlays
            ? makeOverlayToolIfNeeded(
                document: document,
                renderSize: renderSize,
                durationMs: document.manifest.timeline.durationMs,
                burnsInCaptions: burnsInCaptions
            )
            : nil
        return AVVideoComposition(configuration: .init(
            animationTool: animationTool,
            frameDuration: frameDuration,
            instructions: [instruction],
            renderSize: renderSize
        ))
    }

    func applyScreenTransforms(
        document: RecorderProjectDocument,
        configuration: inout AVVideoCompositionLayerInstruction.Configuration,
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize
    ) {
        let base = Self.aspectFillTransform(
            naturalSize: naturalSize,
            preferredTransform: preferredTransform,
            renderSize: renderSize
        )
        configuration.setTransform(base, at: .zero)
        let accepted = document.zoomKeyframes
            .filter { !$0.isSuggested || $0.isAccepted }
            .sorted { ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString) }
        guard !accepted.isEmpty else { return }

        var previousTime = CMTime.zero
        var previousTransform = base
        for keyframe in accepted {
            let targetTime = Self.time(keyframe.timeMs)
            let target = Self.zoomTransform(
                naturalSize: naturalSize,
                preferredTransform: preferredTransform,
                renderSize: renderSize,
                scale: keyframe.scale,
                focusX: keyframe.focusX,
                focusY: keyframe.focusY
            )
            if targetTime > previousTime {
                configuration.addTransformRamp(.init(
                    timeRange: CMTimeRange(start: previousTime, end: targetTime),
                    start: previousTransform,
                    end: target
                ))
            } else {
                configuration.setTransform(target, at: targetTime)
            }
            previousTime = targetTime
            previousTransform = target
        }
    }

    func applyWebcamTransforms(
        track: TimelineTrack,
        configuration: inout AVVideoCompositionLayerInstruction.Configuration,
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize
    ) {
        configuration.setOpacity(0, at: .zero)
        for clip in track.clips.sorted(by: Self.clipOrder) {
            let start = Self.time(clip.projectStartMs)
            let end = Self.time(clip.projectEndMs)
            let transform = Self.webcamTransform(
                clip.transform,
                naturalSize: naturalSize,
                preferredTransform: preferredTransform,
                renderSize: renderSize
            )
            configuration.setCropRectangle(
                Self.webcamCropRectangle(clip.transform, naturalSize: naturalSize),
                at: start
            )
            configuration.setTransform(transform, at: start)
            configuration.setOpacity(Float(min(max(clip.transform.opacity, 0), 1)), at: start)
            configuration.setOpacity(0, at: end)
        }
    }

    func makeAudioMix(tracks: [InsertedTrack]) -> AVMutableAudioMix? {
        guard !tracks.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = tracks.map { inserted in
            let parameters = AVMutableAudioMixInputParameters(track: inserted.compositionTrack)
            for clip in inserted.timelineTrack.clips.sorted(by: Self.clipOrder) {
                let start = Self.time(clip.projectStartMs)
                let end = Self.time(clip.projectEndMs)
                let muted = inserted.timelineTrack.isMuted || clip.audio.isMuted
                let gain = muted ? Float.zero : Self.linearGain(clip.audio.gainDecibels)
                parameters.setVolume(gain, at: start)
                if !muted, clip.audio.fadeInMs > 0 {
                    parameters.setVolumeRamp(
                        fromStartVolume: 0,
                        toEndVolume: gain,
                        timeRange: CMTimeRange(
                            start: start,
                            duration: Self.time(min(clip.audio.fadeInMs, clip.durationMs))
                        )
                    )
                }
                if !muted, clip.audio.fadeOutMs > 0 {
                    let fade = min(clip.audio.fadeOutMs, clip.durationMs)
                    parameters.setVolumeRamp(
                        fromStartVolume: gain,
                        toEndVolume: 0,
                        timeRange: CMTimeRange(
                            start: Self.time(clip.projectEndMs - fade),
                            duration: Self.time(fade)
                        )
                    )
                }
                parameters.setVolume(0, at: end)
            }
            return parameters
        }
        return mix
    }

}
