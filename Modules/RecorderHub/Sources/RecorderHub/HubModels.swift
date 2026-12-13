import Foundation
import RecorderCore

public struct HubVersion: Codable, Equatable, Sendable {
    public let name: String
    public let version: String
    public let apiVersion: String
    public let stage: String
    public let capabilities: [String]
}

public struct HubSystemStatus: Codable, Equatable, Sendable {
    public let setupRequired: Bool
    public let authenticated: Bool
    public let adminEmail: String?
}

public struct HubLiveStatus: Codable, Equatable, Sendable {
    public let status: String
}

public enum HubPublicReadinessStatus: String, Codable, Equatable, Sendable {
    case ready
    case notReady = "not_ready"
}

public struct HubPublicReadiness: Codable, Equatable, Sendable {
    public let status: HubPublicReadinessStatus

    public var ready: Bool { status == .ready }
}

public struct HubMigrationHealth: Codable, Equatable, Sendable {
    public let status: String
    public let appliedVersion: Int
    public let expectedVersion: Int
}

public struct HubStorageHealth: Codable, Equatable, Sendable {
    public let writable: Bool
    public let freeBytes: Int64
    public let totalBytes: Int64
    public let minimumFreeBytes: Int64
}

public struct HubReadiness: Codable, Equatable, Sendable {
    public let ready: Bool
    public let database: String
    public let migrations: HubMigrationHealth
    public let mediaStorage: HubStorageHealth
}

public struct HubActivationStatus: Codable, Equatable, Sendable {
    public let activated: Bool
    public let receiptID: UUID?
    public let status: String
    public let purchasedAt: Date?
    public let updateEligibleUntil: Date?
    public let issuedAt: Date?
    public let deactivatedAt: Date?
}

public struct HubDevice: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let deviceIdentifier: UUID
    public let displayName: String
    public let appBuild: String
    public let pairedAt: Date
    public let lastSeenAt: Date
    public let revokedAt: Date?
}

public struct HubPairingResult: Sendable {
    public let device: HubDevice

    public init(device: HubDevice) {
        self.device = device
    }
}

public struct HubPage: Codable, Equatable, Sendable {
    public let offset: Int
    public let limit: Int
    public let total: Int
    public let hasMore: Bool
}

public struct HubVideoSummary: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID { videoID }
    public let videoID: UUID
    public let title: String
    public let description: String
    public let language: String
    public let durationMs: Int64
    public let contentRevision: Int
    public let currentRevisionID: UUID
    public let currentMediaRevision: Int
    public let createdAt: Date
    public let updatedAt: Date
    public let deletedAt: Date?
    public let purgeAfter: Date?
    public let etag: String
    public let posterURL: String?
}

public struct HubVideoPage: Codable, Equatable, Sendable {
    public let videos: [HubVideoSummary]
    public let page: HubPage
}

public struct HubTranscriptSegment: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let startMs: Int64
    public let endMs: Int64
    public let text: String
    public let speaker: String?
    public let confidence: Double?

    public init(
        id: UUID,
        startMs: Int64,
        endMs: Int64,
        text: String,
        speaker: String? = nil,
        confidence: Double? = nil
    ) {
        self.id = id
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
        self.speaker = speaker
        self.confidence = confidence
    }

    public init(_ segment: TranscriptSegment) {
        self.init(
            id: segment.id,
            startMs: segment.startMs,
            endMs: segment.endMs,
            text: segment.text,
            speaker: segment.speaker,
            confidence: segment.confidence
        )
    }

    public var recorderCoreValue: TranscriptSegment {
        TranscriptSegment(
            id: id,
            startMs: startMs,
            endMs: endMs,
            text: text,
            speaker: speaker,
            confidence: confidence
        )
    }
}

public struct HubChapterMarker: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let startMs: Int64
    public let endMs: Int64
    public let title: String
    public let summary: String
    public let keywords: [String]?

    public init(
        id: UUID,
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

    public init(_ chapter: ChapterMarker) {
        self.init(
            id: chapter.id,
            startMs: chapter.startMs,
            endMs: chapter.endMs,
            title: chapter.title,
            summary: chapter.summary,
            keywords: chapter.keywords
        )
    }

    public var recorderCoreValue: ChapterMarker {
        ChapterMarker(
            id: id,
            startMs: startMs,
            endMs: endMs,
            title: title,
            summary: summary,
            keywords: keywords
        )
    }
}

public struct HubMediaCaption: Codable, Equatable, Sendable {
    public let language: String
    public let url: String
}

public struct HubMediaDescriptor: Codable, Equatable, Sendable {
    public let videoURL: String
    public let posterURL: String?
    public let chaptersVTTURL: String?
    public let captions: [HubMediaCaption]
}

public struct HubVideoDetail: Codable, Equatable, Sendable {
    public let videoID: UUID
    public let title: String
    public let description: String
    public let language: String
    public let durationMs: Int64
    public let contentRevision: Int
    public let currentRevisionID: UUID
    public let currentMediaRevision: Int
    public let createdAt: Date
    public let updatedAt: Date
    public let deletedAt: Date?
    public let purgeAfter: Date?
    public let transcript: [HubTranscriptSegment]
    public let chapters: [HubChapterMarker]
    public let assets: HubMediaDescriptor?
}

public struct HubETag: RawRepresentable, Codable, Equatable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init?(rawValue: String) {
        guard rawValue.first == "\"", rawValue.last == "\"", rawValue.count <= 512,
              !rawValue.contains("\r"), !rawValue.contains("\n")
        else { return nil }
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

public struct HubVersioned<Value: Sendable>: Sendable {
    public let value: Value
    public let etag: HubETag

    public init(value: Value, etag: HubETag) {
        self.value = value
        self.etag = etag
    }
}

public struct HubVideoRevision: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let revisionNumber: Int
    public let sourceRevision: Int
    public let packageChecksum: String
    public let createdAt: Date
    public let current: Bool
}

public struct HubSearchResult: Codable, Equatable, Sendable {
    public let videoID: UUID
    public let title: String
    public let startMs: Int64
    public let matchType: String
    public let excerpt: String
    public let deepLink: String
}

public struct HubShare: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let videoID: UUID
    public let passwordProtected: Bool
    public let createdAt: Date
    public let expiresAt: Date?
    public let revokedAt: Date?
}

public struct HubCreatedShare: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let shareID: UUID
    public let token: HubShareToken
    public let expiresAt: Date?

    public init(shareID: UUID, token: HubShareToken, expiresAt: Date?) {
        self.shareID = shareID
        self.token = token
        self.expiresAt = expiresAt
    }

    public var description: String { "HubCreatedShare(id: \(shareID), token: <redacted>)" }
    public var debugDescription: String { description }
}

public struct HubVideoMetadataPatch: Codable, Equatable, Sendable {
    public let title: String?
    public let description: String?
    public let language: String?

    public init(title: String? = nil, description: String? = nil, language: String? = nil) throws {
        guard title != nil || description != nil || language != nil else {
            throw HubClientError.invalidModel("metadata_patch_empty")
        }
        if let title, title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.count > 300 {
            throw HubClientError.invalidModel("metadata_title_invalid")
        }
        if let description, description.count > 10_000 {
            throw HubClientError.invalidModel("metadata_description_invalid")
        }
        if let language, !(2 ... 35).contains(language.count) {
            throw HubClientError.invalidModel("metadata_language_invalid")
        }
        self.title = title
        self.description = description
        self.language = language
    }
}

internal enum HubJSON {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = parseDate(value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid RFC 3339 date")
            }
            return date
        }
        return decoder
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatDate(date))
        }
        return encoder
    }

    static func parseDate(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) { return date }
        let regular = ISO8601DateFormatter()
        regular.formatOptions = [.withInternetDateTime]
        return regular.date(from: value)
    }

    static func formatDate(_ value: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: value)
    }
}
