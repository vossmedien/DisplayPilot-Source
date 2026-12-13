import Foundation

public enum CaptureArtifactRole: String, CaseIterable, Codable, Hashable, Sendable {
    case screenVideo
    case systemAudio
    case microphoneAudio
    case cameraVideo
    case cursorEvents

    public var fileName: String {
        switch self {
        case .screenVideo: "screen.mov"
        case .systemAudio: "system-audio.m4a"
        case .microphoneAudio: "microphone.m4a"
        case .cameraVideo: "camera.mov"
        case .cursorEvents: "cursor-events.jsonl"
        }
    }
}

public enum CaptureRecoveryState: String, Codable, Sendable {
    case recording
    case paused
    case stopped
    case interrupted
}

public enum CaptureRecoverySegmentState: String, Codable, Sendable {
    case writing
    case promoting
    case finalized
    case interrupted
}

public struct CaptureRecoveryArtifact: Codable, Equatable, Sendable {
    public let role: CaptureArtifactRole
    public let relativePath: String
    public let byteCount: Int64

    public init(role: CaptureArtifactRole, relativePath: String, byteCount: Int64) {
        self.role = role
        self.relativePath = relativePath
        self.byteCount = byteCount
    }
}

public struct CaptureRecoverySegment: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let index: Int
    public let timelineSegmentID: UUID
    public var state: CaptureRecoverySegmentState
    public let stagingRelativePath: String
    public let finalRelativePath: String
    public var artifacts: [CaptureRecoveryArtifact]
    /// Exact pause-free project placement committed before this segment is
    /// promoted. Optional only so schema-v1 manifests can be migrated and
    /// recovered from their finalized media duration.
    public var projectStartMs: Int64?
    public var durationMs: Int64?
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID,
        index: Int,
        timelineSegmentID: UUID,
        state: CaptureRecoverySegmentState,
        stagingRelativePath: String,
        finalRelativePath: String,
        artifacts: [CaptureRecoveryArtifact],
        projectStartMs: Int64? = nil,
        durationMs: Int64? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.index = index
        self.timelineSegmentID = timelineSegmentID
        self.state = state
        self.stagingRelativePath = stagingRelativePath
        self.finalRelativePath = finalRelativePath
        self.artifacts = artifacts
        self.projectStartMs = projectStartMs
        self.durationMs = durationMs
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct CaptureRecoveryManifest: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public let captureID: UUID
    public let configuration: CaptureConfiguration
    public var state: CaptureRecoveryState
    public let createdAt: Date
    public var updatedAt: Date
    public var interruptionCode: String?
    public var segments: [CaptureRecoverySegment]

    public init(
        schemaVersion: Int = CaptureRecoveryManifest.currentSchemaVersion,
        captureID: UUID,
        configuration: CaptureConfiguration,
        state: CaptureRecoveryState,
        createdAt: Date,
        updatedAt: Date,
        interruptionCode: String? = nil,
        segments: [CaptureRecoverySegment] = []
    ) {
        self.schemaVersion = schemaVersion
        self.captureID = captureID
        self.configuration = configuration
        self.state = state
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.interruptionCode = interruptionCode
        self.segments = segments
    }
}

public struct CaptureSegmentWorkspace: Equatable, Sendable {
    public let segmentID: UUID
    public let timelineSegmentID: UUID
    public let stagingDirectory: URL

    public init(segmentID: UUID, timelineSegmentID: UUID, stagingDirectory: URL) {
        self.segmentID = segmentID
        self.timelineSegmentID = timelineSegmentID
        self.stagingDirectory = stagingDirectory
    }

    public func artifactURL(for role: CaptureArtifactRole) -> URL {
        stagingDirectory.appendingPathComponent(role.fileName, isDirectory: false)
    }
}

public struct RecoverableCaptureSegment: Equatable, Sendable {
    public let segmentID: UUID
    public let index: Int
    public let directory: URL
    public let presentRoles: Set<CaptureArtifactRole>
    public let totalByteCount: Int64

    public init(
        segmentID: UUID,
        index: Int,
        directory: URL,
        presentRoles: Set<CaptureArtifactRole>,
        totalByteCount: Int64
    ) {
        self.segmentID = segmentID
        self.index = index
        self.directory = directory
        self.presentRoles = presentRoles
        self.totalByteCount = totalByteCount
    }
}

public enum CaptureRecoveryError: Error, Equatable, Sendable {
    case alreadyInitialized
    case manifestMissing
    case unsupportedManifestSchema(Int)
    case corruptManifest
    case invalidCaptureState(CaptureRecoveryState)
    case duplicateSegmentIndex(Int)
    case segmentMissing(UUID)
    case invalidSegmentState(CaptureRecoverySegmentState)
    case noArtifacts
    case missingArtifact(CaptureArtifactRole)
    case emptyArtifact(CaptureArtifactRole)
    case invalidProjectRange(startMs: Int64?, durationMs: Int64?)
    case unfinishedSegments
    case unsafeRelativePath(String)
    case fileOperationFailed(String)
}
