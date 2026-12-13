import Foundation
import RecorderCore

public struct AIProviderKind: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public static let appleSpeech = Self(rawValue: "apple-speech")
    public static let whisperKit = Self(rawValue: "whisperkit")
    public static let appleFoundationModels = Self(rawValue: "apple-foundation-models")
    public static let openAI = Self(rawValue: "openai")
    public static let anthropic = Self(rawValue: "anthropic")
    public static let openAICompatible = Self(rawValue: "openai-compatible")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct AIProviderCapability: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public static let transcription = Self(rawValue: "transcription")
    public static let contentAnalysis = Self(rawValue: "content-analysis")
    public static let transcriptRefinement = Self(rawValue: "transcript-refinement")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct AIProviderIdentity: Codable, Equatable, Hashable, Sendable {
    public var kind: AIProviderKind
    public var displayName: String
    public var capabilities: Set<AIProviderCapability>
    public var isLocal: Bool

    public init(
        kind: AIProviderKind,
        displayName: String,
        capabilities: Set<AIProviderCapability>,
        isLocal: Bool
    ) {
        self.kind = kind
        self.displayName = displayName
        self.capabilities = capabilities
        self.isLocal = isLocal
    }
}

public struct TranscriptionInputSource: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public static let microphone = Self(rawValue: "microphone")
    public static let systemAudio = Self(rawValue: "system-audio")
    public static let exportMix = Self(rawValue: "export-mix")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct AudioChunkDescriptor: Codable, Equatable, Sendable {
    public var range: MillisecondRange
    public var fileURL: URL
    public var languageCode: String
    public var source: TranscriptionInputSource

    public init(
        range: MillisecondRange,
        fileURL: URL,
        languageCode: String,
        source: TranscriptionInputSource
    ) {
        self.range = range
        self.fileURL = fileURL
        self.languageCode = languageCode
        self.source = source
    }
}

public struct TranscriptionResult: Codable, Equatable, Sendable {
    public var segments: [TranscriptSegment]
    public var provenance: AnalysisProvenance

    public init(segments: [TranscriptSegment], provenance: AnalysisProvenance) {
        self.segments = segments
        self.provenance = provenance
    }
}

public struct TranscriptRefinementRequest: Codable, Equatable, Sendable {
    public var transcript: [TranscriptSegment]
    public var projectDurationMs: Int64
    public var languageCode: String
    public var glossary: String
    public var promptSchemaVersion: String

    public init(
        transcript: [TranscriptSegment],
        projectDurationMs: Int64,
        languageCode: String,
        glossary: String = "",
        promptSchemaVersion: String
    ) {
        self.transcript = transcript
        self.projectDurationMs = projectDurationMs
        self.languageCode = languageCode
        self.glossary = glossary
        self.promptSchemaVersion = promptSchemaVersion
    }
}

public struct TranscriptRefinementResult: Codable, Equatable, Sendable {
    public var segments: [TranscriptSegment]
    public var provenance: AnalysisProvenance
    public var revisedSegmentCount: Int
    public var guardedSegmentCount: Int

    public init(
        segments: [TranscriptSegment],
        provenance: AnalysisProvenance,
        revisedSegmentCount: Int,
        guardedSegmentCount: Int = 0
    ) {
        self.segments = segments
        self.provenance = provenance
        self.revisedSegmentCount = revisedSegmentCount
        self.guardedSegmentCount = guardedSegmentCount
    }
}

public struct ContentAnalysisRequest: Codable, Equatable, Sendable {
    public var transcript: [TranscriptSegment]
    public var projectDurationMs: Int64
    public var languageCode: String
    public var requestedRange: MillisecondRange
    public var promptSchemaVersion: String

    public init(
        transcript: [TranscriptSegment],
        projectDurationMs: Int64,
        languageCode: String,
        requestedRange: MillisecondRange,
        promptSchemaVersion: String
    ) {
        self.transcript = transcript
        self.projectDurationMs = projectDurationMs
        self.languageCode = languageCode
        self.requestedRange = requestedRange
        self.promptSchemaVersion = promptSchemaVersion
    }
}

public struct ContentAnalysisResult: Codable, Equatable, Sendable {
    public var chapters: [ChapterMarker]
    public var provenance: AnalysisProvenance

    public init(chapters: [ChapterMarker], provenance: AnalysisProvenance) {
        self.chapters = chapters
        self.provenance = provenance
    }
}

public protocol TranscriptionProvider: Sendable {
    var identity: AIProviderIdentity { get }
    func transcribe(_ chunk: AudioChunkDescriptor) async throws -> TranscriptionResult
}

public protocol TranscriptRefinementProvider: Sendable {
    var identity: AIProviderIdentity { get }
    func refine(_ request: TranscriptRefinementRequest) async throws -> TranscriptRefinementResult
}

public protocol ContentAnalysisProvider: Sendable {
    var identity: AIProviderIdentity { get }
    func analyze(_ request: ContentAnalysisRequest) async throws -> ContentAnalysisResult
}
