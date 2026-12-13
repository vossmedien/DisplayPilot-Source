import Foundation

public struct CaptureSourceKind: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public static let window = Self(rawValue: "window")
    public static let display = Self(rawValue: "display")
    public static let region = Self(rawValue: "region")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct RecorderSourceDescriptor: Codable, Equatable, Sendable {
    public var kind: CaptureSourceKind
    public var stableIdentifier: String
    public var displayIdentifier: String?
    public var sourceWidth: Int
    public var sourceHeight: Int
    public var framesPerSecond: Int

    public init(
        kind: CaptureSourceKind,
        stableIdentifier: String,
        displayIdentifier: String? = nil,
        sourceWidth: Int,
        sourceHeight: Int,
        framesPerSecond: Int
    ) {
        self.kind = kind
        self.stableIdentifier = stableIdentifier
        self.displayIdentifier = displayIdentifier
        self.sourceWidth = sourceWidth
        self.sourceHeight = sourceHeight
        self.framesPerSecond = framesPerSecond
    }
}

public struct RecorderMediaReference: Codable, Equatable, Identifiable, Sendable {
    public var id: String { relativePath }
    public var relativePath: String
    public var mediaType: String
    public var sourceReferenceID: String
    public var durationMs: Int64
    public var byteCount: Int64

    public init(
        relativePath: String,
        mediaType: String,
        sourceReferenceID: String,
        durationMs: Int64,
        byteCount: Int64
    ) {
        self.relativePath = relativePath
        self.mediaType = mediaType
        self.sourceReferenceID = sourceReferenceID
        self.durationMs = durationMs
        self.byteCount = byteCount
    }
}

public struct RecorderCapturePerformance: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var observedScreenFrames: Int64
    public var droppedScreenFrames: Int64
    public var droppedNonScreenSamples: Int64

    public init(
        schemaVersion: Int = currentSchemaVersion,
        observedScreenFrames: Int64,
        droppedScreenFrames: Int64,
        droppedNonScreenSamples: Int64
    ) {
        self.schemaVersion = schemaVersion
        self.observedScreenFrames = observedScreenFrames
        self.droppedScreenFrames = droppedScreenFrames
        self.droppedNonScreenSamples = droppedNonScreenSamples
    }

    public var droppedScreenFrameRatio: Double {
        guard observedScreenFrames > 0 else { return 0 }
        return Double(droppedScreenFrames) / Double(observedScreenFrames)
    }

    public var droppedScreenFramePercent: Double {
        droppedScreenFrameRatio * 100
    }
}

public struct RecorderProjectManifest: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var projectID: UUID
    public var createdAt: Date
    public var modifiedAt: Date
    public var appVersion: String
    public var appBuild: String
    public var sourceCommit: String
    public var source: RecorderSourceDescriptor
    public var media: [RecorderMediaReference]
    public var timeline: RecorderTimeline
    public var capturePerformance: RecorderCapturePerformance?

    public init(
        schemaVersion: Int = currentSchemaVersion,
        projectID: UUID = UUID(),
        createdAt: Date,
        modifiedAt: Date,
        appVersion: String,
        appBuild: String,
        sourceCommit: String,
        source: RecorderSourceDescriptor,
        media: [RecorderMediaReference] = [],
        timeline: RecorderTimeline = RecorderTimeline(),
        capturePerformance: RecorderCapturePerformance? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.projectID = projectID
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.sourceCommit = sourceCommit
        self.source = source
        self.media = media
        self.timeline = timeline
        self.capturePerformance = capturePerformance
    }
}

public struct RecorderRecoveryState: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var autosaveSequence: Int64
    public var lastCommittedSegment: Int
    public var isIncompleteCapture: Bool
    public var lastCheckpointAt: Date
    public var failureCode: String?

    public init(
        schemaVersion: Int = 1,
        autosaveSequence: Int64 = 0,
        lastCommittedSegment: Int = -1,
        isIncompleteCapture: Bool = false,
        lastCheckpointAt: Date,
        failureCode: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.autosaveSequence = autosaveSequence
        self.lastCommittedSegment = lastCommittedSegment
        self.isIncompleteCapture = isIncompleteCapture
        self.lastCheckpointAt = lastCheckpointAt
        self.failureCode = failureCode
    }
}

public struct RecorderProjectDocument: Codable, Equatable, Sendable {
    public var manifest: RecorderProjectManifest
    public var transcript: TranscriptDocument
    public var chapters: ChapterDocument
    public var cursorEvents: [CursorEvent]
    public var zoomKeyframes: [ZoomKeyframe]
    public var recovery: RecorderRecoveryState

    public init(
        manifest: RecorderProjectManifest,
        transcript: TranscriptDocument = TranscriptDocument(segments: []),
        chapters: ChapterDocument = ChapterDocument(chapters: []),
        cursorEvents: [CursorEvent] = [],
        zoomKeyframes: [ZoomKeyframe] = [],
        recovery: RecorderRecoveryState
    ) {
        self.manifest = manifest
        self.transcript = transcript
        self.chapters = chapters
        self.cursorEvents = cursorEvents
        self.zoomKeyframes = zoomKeyframes
        self.recovery = recovery
    }
}
