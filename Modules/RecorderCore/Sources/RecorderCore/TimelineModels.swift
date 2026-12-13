import Foundation

public struct TimelineTrackType: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let screen = Self(rawValue: "screen")
    public static let systemAudio = Self(rawValue: "system-audio")
    public static let microphone = Self(rawValue: "microphone")
    public static let webcam = Self(rawValue: "webcam")
    public static let cursorEvents = Self(rawValue: "cursor-events")
    public static let captions = Self(rawValue: "captions")
    public static let futureOverlay = Self(rawValue: "overlay")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum TimelineTrackMetadataKey {
    public static let clipStorage = "timeline.clip-storage"
}

public enum TimelineClipStorage {
    public static let inlineMetadata = "inline-metadata"
}

public struct TimelineTransform: Codable, Equatable, Sendable {
    public var positionX: Double
    public var positionY: Double
    public var scale: Double
    public var cropTop: Double
    public var cropLeading: Double
    public var cropBottom: Double
    public var cropTrailing: Double
    public var opacity: Double

    public init(
        positionX: Double = 0.5,
        positionY: Double = 0.5,
        scale: Double = 1,
        cropTop: Double = 0,
        cropLeading: Double = 0,
        cropBottom: Double = 0,
        cropTrailing: Double = 0,
        opacity: Double = 1
    ) {
        self.positionX = positionX
        self.positionY = positionY
        self.scale = scale
        self.cropTop = cropTop
        self.cropLeading = cropLeading
        self.cropBottom = cropBottom
        self.cropTrailing = cropTrailing
        self.opacity = opacity
    }
}

public struct TimelineAudioSettings: Codable, Equatable, Sendable {
    public var gainDecibels: Double
    public var isMuted: Bool
    public var fadeInMs: Int64
    public var fadeOutMs: Int64

    public init(
        gainDecibels: Double = 0,
        isMuted: Bool = false,
        fadeInMs: Int64 = 0,
        fadeOutMs: Int64 = 0
    ) {
        self.gainDecibels = gainDecibels
        self.isMuted = isMuted
        self.fadeInMs = fadeInMs
        self.fadeOutMs = fadeOutMs
    }
}

public struct TimelineClip: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var sourceReferenceID: String
    public var sourceRange: MillisecondRange
    public var projectStartMs: Int64
    public var linkedGroupID: UUID?
    public var transform: TimelineTransform
    public var audio: TimelineAudioSettings
    public var metadata: [String: String]

    public init(
        id: UUID = UUID(),
        sourceReferenceID: String,
        sourceRange: MillisecondRange,
        projectStartMs: Int64,
        linkedGroupID: UUID? = nil,
        transform: TimelineTransform = TimelineTransform(),
        audio: TimelineAudioSettings = TimelineAudioSettings(),
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.sourceReferenceID = sourceReferenceID
        self.sourceRange = sourceRange
        self.projectStartMs = projectStartMs
        self.linkedGroupID = linkedGroupID
        self.transform = transform
        self.audio = audio
        self.metadata = metadata
    }

    public var durationMs: Int64 { sourceRange.durationMs }
    public var projectEndMs: Int64 {
        let (value, overflow) = projectStartMs.addingReportingOverflow(durationMs)
        return overflow ? .max : value
    }
}

public struct TimelineTrack: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var type: TimelineTrackType
    public var name: String
    public var isMuted: Bool
    public var clips: [TimelineClip]
    public var metadata: [String: String]

    public init(
        id: UUID = UUID(),
        type: TimelineTrackType,
        name: String,
        isMuted: Bool = false,
        clips: [TimelineClip] = [],
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.isMuted = isMuted
        self.clips = clips
        self.metadata = metadata
    }
}

public struct RecorderTimeline: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var tracks: [TimelineTrack]

    public init(schemaVersion: Int = 1, tracks: [TimelineTrack] = []) {
        self.schemaVersion = schemaVersion
        self.tracks = tracks
    }

    public var durationMs: Int64 {
        tracks.flatMap(\.clips).map(\.projectEndMs).max() ?? 0
    }
}
