import Foundation

public enum TusUploadState: String, Codable, Equatable, Sendable {
    case uploading
    case validating
    case completed
    case failed
    case terminated
}

public struct TusCapabilities: Equatable, Sendable {
    public let versions: Set<String>
    public let extensions: Set<String>
    public let checksumAlgorithms: Set<String>
    public let maximumUploadBytes: Int64

    public init(
        versions: Set<String>,
        extensions: Set<String>,
        checksumAlgorithms: Set<String>,
        maximumUploadBytes: Int64
    ) {
        self.versions = versions
        self.extensions = extensions
        self.checksumAlgorithms = checksumAlgorithms
        self.maximumUploadBytes = maximumUploadBytes
    }
}

public struct TusUploadSourceIdentity: Codable, Equatable, Sendable {
    public let standardizedFileURL: URL
    public let size: Int64
    public let modificationTimeNanoseconds: Int64
    public let fileNumber: UInt64?

    public init(
        standardizedFileURL: URL,
        size: Int64,
        modificationTimeNanoseconds: Int64,
        fileNumber: UInt64?
    ) {
        self.standardizedFileURL = standardizedFileURL
        self.size = size
        self.modificationTimeNanoseconds = modificationTimeNanoseconds
        self.fileNumber = fileNumber
    }
}

public struct TusUploadRequest: Equatable, Sendable {
    public static let dpvideoMediaType = "application/vnd.displaypilot.dpvideo+zip"

    public let transferID: UUID
    public let fileURL: URL
    public let mediaType: String
    public let chunkSize: Int

    public init(
        transferID: UUID = UUID(),
        fileURL: URL,
        mediaType: String = TusUploadRequest.dpvideoMediaType,
        chunkSize: Int = 4 * 1_024 * 1_024
    ) {
        self.transferID = transferID
        self.fileURL = fileURL
        self.mediaType = mediaType
        self.chunkSize = chunkSize
    }
}

public struct TusUploadCheckpoint: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let transferID: UUID
    public let endpointID: String
    public let source: TusUploadSourceIdentity
    public let uploadURL: URL
    public let idempotencyKey: String
    public var uploadOffset: Int64
    public let uploadLength: Int64
    public var expiresAt: Date?
    public var remoteState: TusUploadState
    public var completedVideoID: UUID?
    public var updatedAt: Date

    public init(
        schemaVersion: Int = 1,
        transferID: UUID,
        endpointID: String,
        source: TusUploadSourceIdentity,
        uploadURL: URL,
        idempotencyKey: String,
        uploadOffset: Int64,
        uploadLength: Int64,
        expiresAt: Date?,
        remoteState: TusUploadState = .uploading,
        completedVideoID: UUID? = nil,
        updatedAt: Date
    ) {
        self.schemaVersion = schemaVersion
        self.transferID = transferID
        self.endpointID = endpointID
        self.source = source
        self.uploadURL = uploadURL
        self.idempotencyKey = idempotencyKey
        self.uploadOffset = uploadOffset
        self.uploadLength = uploadLength
        self.expiresAt = expiresAt
        self.remoteState = remoteState
        self.completedVideoID = completedVideoID
        self.updatedAt = updatedAt
    }

    public func validated(for endpoint: HubEndpoint, transferID: UUID) throws -> TusUploadCheckpoint {
        guard schemaVersion == 1,
              self.transferID == transferID,
              endpointID == endpoint.identifier,
              uploadLength == source.size,
              uploadLength > 0,
              source.standardizedFileURL.isFileURL,
              source.standardizedFileURL == source.standardizedFileURL.standardizedFileURL,
              source.standardizedFileURL.pathExtension.lowercased() == "dpvideo",
              uploadOffset >= 0,
              uploadOffset <= uploadLength,
              remoteState != .completed || uploadOffset == uploadLength,
              (16 ... 128).contains(idempotencyKey.count),
              endpoint.contains(uploadURL),
              uploadURL.path.hasPrefix("/api/v1/uploads/")
        else { throw TusUploadError.checkpointCorrupt }
        return self
    }
}

public struct TusCheckpointInventory: Equatable, Sendable {
    public let checkpoints: [TusUploadCheckpoint]
    public let invalidEntryCount: Int

    public init(checkpoints: [TusUploadCheckpoint], invalidEntryCount: Int) {
        self.checkpoints = checkpoints
        self.invalidEntryCount = invalidEntryCount
    }
}

public struct TusUploadProgress: Equatable, Sendable {
    public let transferID: UUID
    public let bytesUploaded: Int64
    public let totalBytes: Int64

    public init(transferID: UUID, bytesUploaded: Int64, totalBytes: Int64) {
        self.transferID = transferID
        self.bytesUploaded = bytesUploaded
        self.totalBytes = totalBytes
    }
}

public struct TusUploadResult: Equatable, Sendable {
    public let transferID: UUID
    public let uploadURL: URL
    public let videoID: UUID?
    public let totalBytes: Int64

    public init(transferID: UUID, uploadURL: URL, videoID: UUID?, totalBytes: Int64) {
        self.transferID = transferID
        self.uploadURL = uploadURL
        self.videoID = videoID
        self.totalBytes = totalBytes
    }
}

public enum TusUploadError: Error, Equatable, Sendable {
    case invalidSource
    case sourceChanged
    case invalidChunkSize
    case checkpointCorrupt
    case uploadExpired
    case uploadFailed
    case uploadTerminated
    case uploadNotWritable
    case offsetConflict(expected: Int64, remote: Int64)
    case invalidTusResponse
    case checksumRejected
    case paused
    case cancelled
    case server(HubServerError)
    case transport(HubTransportError)
    case secret(HubSecretError)
}

public actor TusUploadControl {
    private enum Mode { case running, paused, cancelled }
    private var mode: Mode = .running

    public init() {}
    public func pause() { mode = .paused }
    public func resume() { mode = .running }
    public func cancel() { mode = .cancelled }

    internal func check() throws {
        switch mode {
        case .running: return
        case .paused: throw TusUploadError.paused
        case .cancelled: throw TusUploadError.cancelled
        }
    }
}

public protocol TusCheckpointStore: Sendable {
    func load(transferID: UUID) async throws -> TusUploadCheckpoint?
    func save(_ checkpoint: TusUploadCheckpoint) async throws
    func remove(transferID: UUID) async throws
}

public protocol TusFileSource: Sendable {
    func identity(for fileURL: URL) async throws -> TusUploadSourceIdentity
    func read(fileURL: URL, offset: Int64, maximumLength: Int) async throws -> Data
}

public struct LocalTusFileSource: TusFileSource {
    public init() {}

    public func identity(for fileURL: URL) async throws -> TusUploadSourceIdentity {
        try await Task.detached(priority: .utility) {
            let url = fileURL.standardizedFileURL
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let size = (attributes[.size] as? NSNumber)?.int64Value,
                  size > 0,
                  let modified = attributes[.modificationDate] as? Date
            else { throw TusUploadError.invalidSource }
            let nanoseconds = Int64((modified.timeIntervalSince1970 * 1_000_000_000).rounded())
            let fileNumber = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
            return TusUploadSourceIdentity(
                standardizedFileURL: url,
                size: size,
                modificationTimeNanoseconds: nanoseconds,
                fileNumber: fileNumber
            )
        }.value
    }

    public func read(fileURL: URL, offset: Int64, maximumLength: Int) async throws -> Data {
        try await Task.detached(priority: .utility) {
            guard offset >= 0, maximumLength > 0 else { throw TusUploadError.invalidSource }
            let handle = try FileHandle(forReadingFrom: fileURL)
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(offset))
            return try handle.read(upToCount: maximumLength) ?? Data()
        }.value
    }
}
