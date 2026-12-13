import Foundation

public struct AnalysisProvenance: Codable, Equatable, Sendable {
    public var provider: String
    public var model: String
    public var promptVersion: String
    public var schemaVersion: Int
    public var language: String
    public var processedRange: MillisecondRange

    public init(
        provider: String,
        model: String,
        promptVersion: String,
        schemaVersion: Int,
        language: String,
        processedRange: MillisecondRange
    ) {
        self.provider = provider
        self.model = model
        self.promptVersion = promptVersion
        self.schemaVersion = schemaVersion
        self.language = language
        self.processedRange = processedRange
    }
}

public struct TranscriptSegment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var startMs: Int64
    public var endMs: Int64
    public var text: String
    public var speaker: String?
    public var confidence: Double?
    public var sourceReferenceID: String?
    public var sourceRange: MillisecondRange?
    /// The exact speech-to-text result before optional local language-model cleanup.
    /// Kept per segment so refined captions always remain auditable and reversible.
    public var rawText: String?
    public var refinementProvenance: AnalysisProvenance?

    public init(
        id: UUID = UUID(),
        startMs: Int64,
        endMs: Int64,
        text: String,
        speaker: String? = nil,
        confidence: Double? = nil,
        sourceReferenceID: String? = nil,
        sourceRange: MillisecondRange? = nil,
        rawText: String? = nil,
        refinementProvenance: AnalysisProvenance? = nil
    ) {
        self.id = id
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
        self.speaker = speaker
        self.confidence = confidence
        self.sourceReferenceID = sourceReferenceID
        self.sourceRange = sourceRange
        self.rawText = rawText
        self.refinementProvenance = refinementProvenance
    }
}

public struct ChapterMarker: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var startMs: Int64
    public var endMs: Int64
    public var title: String
    public var summary: String
    public var keywords: [String]?

    public init(
        id: UUID = UUID(),
        startMs: Int64,
        endMs: Int64,
        title: String,
        summary: String,
        keywords: [String]? = nil
    ) {
        self.id = id
        self.startMs = startMs
        self.endMs = endMs
        self.title = title
        self.summary = summary
        self.keywords = keywords
    }
}

public struct TranscriptDocument: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var provenance: AnalysisProvenance?
    public var segments: [TranscriptSegment]

    public init(schemaVersion: Int = 1, provenance: AnalysisProvenance? = nil, segments: [TranscriptSegment]) {
        self.schemaVersion = schemaVersion
        self.provenance = provenance
        self.segments = segments
    }
}

public struct ChapterDocument: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var provenance: AnalysisProvenance?
    public var chapters: [ChapterMarker]

    public init(schemaVersion: Int = 1, provenance: AnalysisProvenance? = nil, chapters: [ChapterMarker]) {
        self.schemaVersion = schemaVersion
        self.provenance = provenance
        self.chapters = chapters
    }
}
