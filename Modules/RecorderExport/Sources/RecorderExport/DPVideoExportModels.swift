import Foundation
import RecorderCore

public struct DPVideoExportMetadata: Equatable, Sendable {
    public let videoID: UUID
    public let revision: Int
    public let title: String
    public let description: String
    public let language: String
    public let durationMs: Int64
    public let exportedAt: Date
    public let appVersion: String
    public let appBuild: String
    public let sourceCommit: String

    public init(
        videoID: UUID,
        revision: Int,
        title: String,
        description: String,
        language: String,
        durationMs: Int64,
        exportedAt: Date,
        appVersion: String,
        appBuild: String,
        sourceCommit: String
    ) {
        self.videoID = videoID
        self.revision = revision
        self.title = title
        self.description = description
        self.language = language
        self.durationMs = durationMs
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.sourceCommit = sourceCommit
    }
}

public struct DPVideoExportRequest: Equatable, Sendable {
    public let metadata: DPVideoExportMetadata
    public let videoSourceURL: URL
    public let videoFormat: ExportFormat
    public let transcript: TranscriptDocument
    public let chapters: ChapterDocument
    public let captionsByLanguage: [String: TranscriptDocument]
    public let posterTimestampMs: Int64
    public let thumbnailTimestampsMs: [Int64]

    public init(
        metadata: DPVideoExportMetadata,
        videoSourceURL: URL,
        videoFormat: ExportFormat = .mp4H264AAC,
        transcript: TranscriptDocument,
        chapters: ChapterDocument,
        captionsByLanguage: [String: TranscriptDocument],
        posterTimestampMs: Int64 = 0,
        thumbnailTimestampsMs: [Int64]
    ) {
        self.metadata = metadata
        self.videoSourceURL = videoSourceURL
        self.videoFormat = videoFormat
        self.transcript = transcript
        self.chapters = chapters
        self.captionsByLanguage = captionsByLanguage
        self.posterTimestampMs = posterTimestampMs
        self.thumbnailTimestampsMs = thumbnailTimestampsMs
    }
}

public protocol DPVideoThumbnailGenerating: Sendable {
    func writeJPEGThumbnail(
        videoURL: URL,
        timestampMs: Int64,
        destinationURL: URL,
        cancellation: any ExportCancellationChecking
    ) async throws
}

public struct DPVideoStagedPackage: Equatable, Sendable {
    public let directoryURL: URL
    public let manifest: DPVideoManifest

    public init(directoryURL: URL, manifest: DPVideoManifest) {
        self.directoryURL = directoryURL
        self.manifest = manifest
    }
}

public struct DPVideoArchiveBuildResult: Equatable, Sendable {
    public let outputURL: URL
    public let manifest: DPVideoManifest
    public let archiveByteCount: Int64
    public let entryCount: Int

    public init(
        outputURL: URL,
        manifest: DPVideoManifest,
        archiveByteCount: Int64,
        entryCount: Int
    ) {
        self.outputURL = outputURL
        self.manifest = manifest
        self.archiveByteCount = archiveByteCount
        self.entryCount = entryCount
    }
}

public enum DPVideoExportError: Error, Equatable, Sendable {
    case invalidMetadata(String)
    case portablePackageRequiresMP4H264AAC
    case emptyVideo
    case invalidLanguageTag(String)
    case duplicateLanguageTag(String)
    case primaryCaptionMissing(String)
    case invalidDocumentSchema(String, Int)
    case invalidTimedContent(String)
    case thumbnailsRequired
    case duplicateThumbnailTimestamp(Int64)
    case thumbnailTimestampOutsideDuration(Int64)
    case emptyGeneratedThumbnail(String)
    case invalidOutputExtension(String)
    case invalidOutputDirectory(String)
    case destinationExists(String)
    case transactionPathExists(String)
}
