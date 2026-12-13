import Foundation

public struct DPVideoFileReferences: Codable, Equatable, Sendable {
    public var video: String
    public var transcript: String
    public var chapters: String
    public var captionsByLanguage: [String: String]
    public var chaptersVTT: String
    public var poster: String
    public var thumbnails: [String]

    public init(
        video: String = "video.mp4",
        transcript: String = "transcript.json",
        chapters: String = "chapters.json",
        captionsByLanguage: [String: String],
        chaptersVTT: String = "chapters.vtt",
        poster: String = "poster.jpg",
        thumbnails: [String]
    ) {
        self.video = video
        self.transcript = transcript
        self.chapters = chapters
        self.captionsByLanguage = captionsByLanguage
        self.chaptersVTT = chaptersVTT
        self.poster = poster
        self.thumbnails = thumbnails
    }

    public var allPaths: [String] {
        [video, transcript, chapters, chaptersVTT, poster] +
            captionsByLanguage.values.sorted() + thumbnails
    }

    private enum CodingKeys: String, CodingKey {
        case video
        case transcript
        case chapters
        case captionsByLanguage = "captions"
        case chaptersVTT
        case poster
        case thumbnails
    }
}

public struct DPVideoManifest: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var videoID: UUID
    public var revision: Int
    public var title: String
    public var description: String
    public var language: String
    public var durationMs: Int64
    public var exportedAt: Date
    public var appVersion: String
    public var appBuild: String
    public var sourceCommit: String
    public var files: DPVideoFileReferences

    public init(
        schemaVersion: Int = currentSchemaVersion,
        videoID: UUID,
        revision: Int,
        title: String,
        description: String,
        language: String,
        durationMs: Int64,
        exportedAt: Date,
        appVersion: String,
        appBuild: String,
        sourceCommit: String,
        files: DPVideoFileReferences
    ) {
        self.schemaVersion = schemaVersion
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
        self.files = files
    }
}

public struct DPVideoChecksums: Codable, Equatable, Sendable {
    public var algorithm: String
    public var files: [String: String]

    public init(algorithm: String = "sha256", files: [String: String]) {
        self.algorithm = algorithm
        self.files = files
    }
}

public struct DPVideoPackageLimits: Equatable, Sendable {
    public var maximumFileCount: Int
    public var maximumTotalBytes: Int64
    public var maximumSingleFileBytes: Int64

    public init(
        maximumFileCount: Int = 10_000,
        maximumTotalBytes: Int64 = 100 * 1_024 * 1_024 * 1_024,
        maximumSingleFileBytes: Int64 = 90 * 1_024 * 1_024 * 1_024
    ) {
        self.maximumFileCount = maximumFileCount
        self.maximumTotalBytes = maximumTotalBytes
        self.maximumSingleFileBytes = maximumSingleFileBytes
    }
}
