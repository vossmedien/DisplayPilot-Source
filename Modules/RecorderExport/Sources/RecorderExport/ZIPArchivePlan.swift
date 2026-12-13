import Foundation
import RecorderCore

public enum ZIPCompressionMethod: String, Codable, Equatable, Sendable {
    case stored
    case deflated
}

public struct ZIPArchiveLimits: Equatable, Sendable {
    public let maximumEntryCount: Int
    public let maximumTotalUncompressedBytes: Int64
    public let maximumSingleEntryBytes: Int64
    public let maximumArchiveBytes: Int64

    public init(
        maximumEntryCount: Int = 10_000,
        maximumTotalUncompressedBytes: Int64 = 100 * 1_024 * 1_024 * 1_024,
        maximumSingleEntryBytes: Int64 = 90 * 1_024 * 1_024 * 1_024,
        maximumArchiveBytes: Int64 = 100 * 1_024 * 1_024 * 1_024
    ) {
        self.maximumEntryCount = maximumEntryCount
        self.maximumTotalUncompressedBytes = maximumTotalUncompressedBytes
        self.maximumSingleEntryBytes = maximumSingleEntryBytes
        self.maximumArchiveBytes = maximumArchiveBytes
    }
}

public struct ZIPArchiveEntry: Equatable, Sendable {
    public let relativePath: String
    public let sourceURL: URL
    public let uncompressedByteCount: Int64
    public let compressionMethod: ZIPCompressionMethod
    public let modificationDate: Date

    public init(
        relativePath: String,
        sourceURL: URL,
        uncompressedByteCount: Int64,
        compressionMethod: ZIPCompressionMethod,
        modificationDate: Date
    ) {
        self.relativePath = relativePath
        self.sourceURL = sourceURL
        self.uncompressedByteCount = uncompressedByteCount
        self.compressionMethod = compressionMethod
        self.modificationDate = modificationDate
    }
}

public struct ZIPArchivePlan: Equatable, Sendable {
    public static let deterministicModificationDate = Date(timeIntervalSince1970: 315_532_800)

    public let entries: [ZIPArchiveEntry]
    public let totalUncompressedBytes: Int64
    public let limits: ZIPArchiveLimits

    public init(
        entries: [ZIPArchiveEntry],
        totalUncompressedBytes: Int64,
        limits: ZIPArchiveLimits
    ) {
        self.entries = entries
        self.totalUncompressedBytes = totalUncompressedBytes
        self.limits = limits
    }
}

public enum ZIPArchivePlanner {
    public static func makePlan(
        directory: URL,
        limits: ZIPArchiveLimits = ZIPArchiveLimits()
    ) throws -> ZIPArchivePlan {
        try validate(limits: limits)
        let root = directory.standardizedFileURL
        let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw ZIPArchiveError.invalidSourceDirectory(root.path)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [
                .isDirectoryKey,
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ],
            options: []
        ) else {
            throw ZIPArchiveError.invalidSourceDirectory(root.path)
        }

        var entries: [ZIPArchiveEntry] = []
        var totalBytes: Int64 = 0
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: [
                .isDirectoryKey,
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ])
            let relativePath = try relativePath(for: url, below: root)
            if values.isSymbolicLink == true {
                throw ZIPArchiveError.symbolicLinkRejected(relativePath)
            }
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true else {
                throw ZIPArchiveError.nonRegularEntry(relativePath)
            }
            try PackagePathPolicy.validate(relativePath)
            let size = Int64(values.fileSize ?? 0)
            guard size >= 0, size <= limits.maximumSingleEntryBytes else {
                throw ZIPArchiveError.singleEntryLimitExceeded(relativePath, size)
            }
            let (nextTotal, overflow) = totalBytes.addingReportingOverflow(size)
            guard !overflow, nextTotal <= limits.maximumTotalUncompressedBytes else {
                throw ZIPArchiveError.totalSizeLimitExceeded
            }
            entries.append(ZIPArchiveEntry(
                relativePath: relativePath,
                sourceURL: url.standardizedFileURL,
                uncompressedByteCount: size,
                compressionMethod: compressionMethod(for: relativePath),
                modificationDate: ZIPArchivePlan.deterministicModificationDate
            ))
            totalBytes = nextTotal
            guard entries.count <= limits.maximumEntryCount else {
                throw ZIPArchiveError.entryCountLimitExceeded
            }
        }
        entries.sort { $0.relativePath < $1.relativePath }
        return ZIPArchivePlan(
            entries: entries,
            totalUncompressedBytes: totalBytes,
            limits: limits
        )
    }

    private static func relativePath(for url: URL, below root: URL) throws -> String {
        let candidate = url.standardizedFileURL
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard candidate.path.hasPrefix(prefix) else {
            throw ZIPArchiveError.unsafeEntryPath(candidate.path)
        }
        let relativePath = String(candidate.path.dropFirst(prefix.count))
        try PackagePathPolicy.validate(relativePath)
        return relativePath
    }

    private static func compressionMethod(for path: String) -> ZIPCompressionMethod {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "mp4", "mov", "m4a", "jpg", "jpeg", "png", "heic", "zip": .stored
        default: .deflated
        }
    }

    private static func validate(limits: ZIPArchiveLimits) throws {
        guard limits.maximumEntryCount > 0,
              limits.maximumTotalUncompressedBytes > 0,
              limits.maximumSingleEntryBytes > 0,
              limits.maximumArchiveBytes > 0,
              limits.maximumSingleEntryBytes <= limits.maximumTotalUncompressedBytes
        else {
            throw ZIPArchiveError.invalidLimits
        }
    }
}

public protocol ZIPArchiveWriting: Sendable {
    func writeArchive(
        from sourceDirectory: URL,
        to archiveURL: URL,
        plan: ZIPArchivePlan,
        cancellation: any ExportCancellationChecking
    ) async throws
}

public enum ZIPArchiveError: Error, Equatable, Sendable {
    case invalidLimits
    case invalidSourceDirectory(String)
    case unsafeEntryPath(String)
    case symbolicLinkRejected(String)
    case nonRegularEntry(String)
    case entryCountLimitExceeded
    case singleEntryLimitExceeded(String, Int64)
    case totalSizeLimitExceeded
    case archiveSizeLimitExceeded(Int64)
    case writerDidNotCreateArchive
}
