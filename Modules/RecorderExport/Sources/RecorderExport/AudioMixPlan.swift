import Foundation
import RecorderCore

public enum ExportAudioBus: String, CaseIterable, Codable, Hashable, Sendable {
    case systemAudio
    case microphone
    case camera
    case other
}

public struct ExportAudioMixInput: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let bus: ExportAudioBus
    public let projectRange: MillisecondRange
    public let gainDecibels: Double
    public let isMuted: Bool
    public let fadeInMs: Int64
    public let fadeOutMs: Int64

    public init(
        id: UUID,
        bus: ExportAudioBus,
        projectRange: MillisecondRange,
        gainDecibels: Double,
        isMuted: Bool,
        fadeInMs: Int64,
        fadeOutMs: Int64
    ) {
        self.id = id
        self.bus = bus
        self.projectRange = projectRange
        self.gainDecibels = gainDecibels
        self.isMuted = isMuted
        self.fadeInMs = fadeInMs
        self.fadeOutMs = fadeOutMs
    }

    public init(
        track: TimelineTrack,
        clip: TimelineClip,
        bus: ExportAudioBus
    ) throws {
        guard track.clips.contains(where: { $0.id == clip.id }) else {
            throw AudioMixPlanError.clipNotInTrack(clip.id)
        }
        self.init(
            id: clip.id,
            bus: bus,
            projectRange: try MillisecondRange(
                startMs: clip.projectStartMs,
                endMs: clip.projectEndMs
            ),
            gainDecibels: clip.audio.gainDecibels,
            isMuted: track.isMuted || clip.audio.isMuted,
            fadeInMs: clip.audio.fadeInMs,
            fadeOutMs: clip.audio.fadeOutMs
        )
    }
}

public enum AudioGainCurve: String, Codable, Equatable, Sendable {
    case constant
    case linear
}

public struct AudioGainAutomationSegment: Equatable, Sendable {
    public let range: MillisecondRange
    public let startLinearGain: Float
    public let endLinearGain: Float
    public let curve: AudioGainCurve

    public init(
        range: MillisecondRange,
        startLinearGain: Float,
        endLinearGain: Float,
        curve: AudioGainCurve
    ) {
        self.range = range
        self.startLinearGain = startLinearGain
        self.endLinearGain = endLinearGain
        self.curve = curve
    }
}

public struct AudioMixTrackPlan: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let bus: ExportAudioBus
    public let isMuted: Bool
    public let baseLinearGain: Float
    public let automation: [AudioGainAutomationSegment]

    public init(
        id: UUID,
        bus: ExportAudioBus,
        isMuted: Bool,
        baseLinearGain: Float,
        automation: [AudioGainAutomationSegment]
    ) {
        self.id = id
        self.bus = bus
        self.isMuted = isMuted
        self.baseLinearGain = baseLinearGain
        self.automation = automation
    }
}

public struct AudioMixPlan: Equatable, Sendable {
    public let tracks: [AudioMixTrackPlan]

    public init(tracks: [AudioMixTrackPlan]) {
        self.tracks = tracks
    }
}

public enum AudioMixPlanError: Error, Equatable, Sendable {
    case duplicateInput(UUID)
    case clipNotInTrack(UUID)
    case nonFiniteGain(UUID)
    case gainOutOfRange(UUID, Double)
    case negativeFade(UUID)
    case fadesExceedDuration(UUID)
}

public enum AudioMixPlanner {
    public static let minimumGainDecibels = -96.0
    public static let maximumGainDecibels = 24.0

    public static func makePlan(inputs: [ExportAudioMixInput]) throws -> AudioMixPlan {
        var seen = Set<UUID>()
        for input in inputs where !seen.insert(input.id).inserted {
            throw AudioMixPlanError.duplicateInput(input.id)
        }
        let tracks = try inputs.map(makeTrackPlan).sorted {
            ($0.bus.rawValue, $0.id.uuidString) < ($1.bus.rawValue, $1.id.uuidString)
        }
        return AudioMixPlan(tracks: tracks)
    }

    public static func linearGain(decibels: Double) -> Float {
        Float(pow(10.0, decibels / 20.0))
    }

    private static func makeTrackPlan(input: ExportAudioMixInput) throws -> AudioMixTrackPlan {
        guard input.gainDecibels.isFinite else {
            throw AudioMixPlanError.nonFiniteGain(input.id)
        }
        guard (minimumGainDecibels...maximumGainDecibels).contains(input.gainDecibels) else {
            throw AudioMixPlanError.gainOutOfRange(input.id, input.gainDecibels)
        }
        guard input.fadeInMs >= 0, input.fadeOutMs >= 0 else {
            throw AudioMixPlanError.negativeFade(input.id)
        }
        let (combinedFades, overflow) = input.fadeInMs.addingReportingOverflow(input.fadeOutMs)
        guard !overflow, combinedFades <= input.projectRange.durationMs else {
            throw AudioMixPlanError.fadesExceedDuration(input.id)
        }

        let baseGain = input.isMuted ? Float.zero : linearGain(decibels: input.gainDecibels)
        let automation: [AudioGainAutomationSegment]
        if input.isMuted {
            automation = [try segment(
                startMs: input.projectRange.startMs,
                endMs: input.projectRange.endMs,
                startGain: 0,
                endGain: 0,
                curve: .constant
            )]
        } else {
            automation = try automationSegments(input: input, baseGain: baseGain)
        }
        return AudioMixTrackPlan(
            id: input.id,
            bus: input.bus,
            isMuted: input.isMuted,
            baseLinearGain: baseGain,
            automation: automation
        )
    }

    private static func automationSegments(
        input: ExportAudioMixInput,
        baseGain: Float
    ) throws -> [AudioGainAutomationSegment] {
        var segments: [AudioGainAutomationSegment] = []
        var cursor = input.projectRange.startMs
        if input.fadeInMs > 0 {
            let end = cursor + input.fadeInMs
            segments.append(try segment(
                startMs: cursor,
                endMs: end,
                startGain: 0,
                endGain: baseGain,
                curve: .linear
            ))
            cursor = end
        }

        let fadeOutStart = input.projectRange.endMs - input.fadeOutMs
        if cursor < fadeOutStart {
            segments.append(try segment(
                startMs: cursor,
                endMs: fadeOutStart,
                startGain: baseGain,
                endGain: baseGain,
                curve: .constant
            ))
        }
        if input.fadeOutMs > 0 {
            segments.append(try segment(
                startMs: fadeOutStart,
                endMs: input.projectRange.endMs,
                startGain: baseGain,
                endGain: 0,
                curve: .linear
            ))
        }
        if segments.isEmpty {
            segments.append(try segment(
                startMs: input.projectRange.startMs,
                endMs: input.projectRange.endMs,
                startGain: baseGain,
                endGain: baseGain,
                curve: .constant
            ))
        }
        return segments
    }

    private static func segment(
        startMs: Int64,
        endMs: Int64,
        startGain: Float,
        endGain: Float,
        curve: AudioGainCurve
    ) throws -> AudioGainAutomationSegment {
        AudioGainAutomationSegment(
            range: try MillisecondRange(startMs: startMs, endMs: endMs),
            startLinearGain: startGain,
            endLinearGain: endGain,
            curve: curve
        )
    }
}
