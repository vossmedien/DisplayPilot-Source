import Foundation
import RecorderCore

public struct AnalysisJobCheckpoint: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var jobID: UUID
    public var projectID: UUID
    public var provider: AIProviderKind
    public var model: String
    public var languageCode: String
    public var inputSource: TranscriptionInputSource
    public var inputFingerprintSHA256: String
    public var configurationFingerprintSHA256: String
    public var confirmedThroughMs: Int64
    public var segments: [TranscriptSegment]
    public var updatedAt: String

    public init(
        schemaVersion: Int = AnalysisJobCheckpoint.currentSchemaVersion,
        jobID: UUID,
        projectID: UUID,
        provider: AIProviderKind,
        model: String,
        languageCode: String,
        inputSource: TranscriptionInputSource,
        inputFingerprintSHA256: String,
        configurationFingerprintSHA256: String,
        confirmedThroughMs: Int64,
        segments: [TranscriptSegment],
        updatedAt: String
    ) {
        self.schemaVersion = schemaVersion
        self.jobID = jobID
        self.projectID = projectID
        self.provider = provider
        self.model = model
        self.languageCode = languageCode
        self.inputSource = inputSource
        self.inputFingerprintSHA256 = inputFingerprintSHA256
        self.configurationFingerprintSHA256 = configurationFingerprintSHA256
        self.confirmedThroughMs = confirmedThroughMs
        self.segments = segments
        self.updatedAt = updatedAt
    }
}

public struct AnalysisCheckpointIdentity: Equatable, Sendable {
    public var projectID: UUID
    public var provider: AIProviderKind
    public var model: String
    public var languageCode: String
    public var inputSource: TranscriptionInputSource
    public var inputFingerprintSHA256: String
    public var configurationFingerprintSHA256: String

    public init(checkpoint: AnalysisJobCheckpoint) {
        projectID = checkpoint.projectID
        provider = checkpoint.provider
        model = checkpoint.model
        languageCode = checkpoint.languageCode
        inputSource = checkpoint.inputSource
        inputFingerprintSHA256 = checkpoint.inputFingerprintSHA256
        configurationFingerprintSHA256 = checkpoint.configurationFingerprintSHA256
    }
}

public struct AnalysisCheckpointStore: Sendable {
    public static let maximumCheckpointBytes = 16 * 1_024 * 1_024

    public init() {}

    public func save(_ checkpoint: AnalysisJobCheckpoint, to fileURL: URL) throws {
        try validate(checkpoint)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(checkpoint)
        guard (1 ... Self.maximumCheckpointBytes).contains(data.count) else {
            throw RecorderAIError.invalidCheckpoint("Checkpoint exceeds the supported size")
        }
        let directoryURL = fileURL.deletingLastPathComponent()
        try ensureDirectory(directoryURL)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw RecorderAIError.invalidCheckpoint("Checkpoint path is unsafe")
            }
        }
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    public func load(
        from fileURL: URL,
        expected identity: AnalysisCheckpointIdentity
    ) throws -> AnalysisJobCheckpoint {
        do {
            let values = try fileURL.resourceValues(forKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ])
            guard values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  let size = values.fileSize,
                  (1 ... Self.maximumCheckpointBytes).contains(size)
            else { throw RecorderAIError.invalidCheckpoint("Checkpoint file is unsafe") }
            let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
            let checkpoint = try JSONDecoder().decode(AnalysisJobCheckpoint.self, from: data)
            try validate(checkpoint)
            guard AnalysisCheckpointIdentity(checkpoint: checkpoint) == identity else {
                throw RecorderAIError.checkpointConfigurationMismatch
            }
            return checkpoint
        } catch let error as RecorderAIError {
            throw error
        } catch {
            throw RecorderAIError.invalidCheckpoint("Checkpoint could not be decoded")
        }
    }

    public func remove(from fileURL: URL) throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw RecorderAIError.invalidCheckpoint("Checkpoint path is unsafe")
        }
        try FileManager.default.removeItem(at: fileURL)
    }

    private func validate(_ checkpoint: AnalysisJobCheckpoint) throws {
        guard checkpoint.schemaVersion == AnalysisJobCheckpoint.currentSchemaVersion,
              checkpoint.confirmedThroughMs >= 0,
              !checkpoint.model.isEmpty,
              !checkpoint.languageCode.isEmpty,
              Self.isSHA256(checkpoint.inputFingerprintSHA256),
              Self.isSHA256(checkpoint.configurationFingerprintSHA256),
              ISO8601DateFormatter().date(from: checkpoint.updatedAt) != nil
        else { throw RecorderAIError.invalidCheckpoint("Checkpoint metadata is invalid") }
        try AnalysisResultValidator.validateTranscript(
            checkpoint.segments,
            within: checkpoint.confirmedThroughMs
        )
    }

    private func ensureDirectory(_ directoryURL: URL) throws {
        if FileManager.default.fileExists(atPath: directoryURL.path) {
            let values = try directoryURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw RecorderAIError.invalidCheckpoint("Checkpoint directory is unsafe")
            }
        } else {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directoryURL.path)
    }

    private static func isSHA256(_ value: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "0123456789abcdef")
        return value.utf8.count == 64 && value.unicodeScalars.allSatisfy(allowed.contains)
    }
}

/// Owns the restart-safe temporary audio files for one transcription job.
/// Only canonical numeric `.m4a` files below the checkpoint job UUID are ever
/// removed. Unexpected files, directories, or symlinks fail closed.
public struct AnalysisAudioChunkWorkspace: Sendable {
    public let projectBundleURL: URL
    public let jobID: UUID
    public let jobDirectoryURL: URL

    private static let rootPath = "autosave/ai-chunks"
    private static let maximumChunkIndex = 999_999

    public init(projectBundleURL: URL, jobID: UUID) throws {
        let projectBundleURL = projectBundleURL.standardizedFileURL
        guard projectBundleURL.pathExtension.lowercased() == RecorderProjectLayout.bundleExtension else {
            throw RecorderAIError.invalidCheckpoint("AI chunk workspace is outside a recorder project")
        }
        let jobName = jobID.uuidString.lowercased()
        self.projectBundleURL = projectBundleURL
        self.jobID = jobID
        self.jobDirectoryURL = try PackagePathPolicy.resolvedURL(
            for: "\(Self.rootPath)/\(jobName)",
            below: projectBundleURL
        )
    }

    public func prepare() throws {
        do {
            try ensureWorkspaceDirectories()
            _ = try Self.validatedChunkEntries(in: jobDirectoryURL)
        } catch let error as RecorderAIError {
            throw error
        } catch {
            throw RecorderAIError.invalidCheckpoint("AI chunk workspace is unsafe")
        }
    }

    /// Returns a clean destination for a pending chunk. A process may have
    /// terminated after exporting this exact file but before checkpointing its
    /// provider result; that abandoned regular file is safe to replace.
    public func prepareDestination(chunkIndex: Int) throws -> URL {
        do {
            guard (0 ... Self.maximumChunkIndex).contains(chunkIndex) else {
                throw RecorderAIError.invalidCheckpoint("AI chunk index is invalid")
            }
            try prepare()
            let entries = try Self.validatedChunkEntries(in: jobDirectoryURL)
            let destination = jobDirectoryURL.appendingPathComponent(
                Self.chunkFileName(chunkIndex),
                isDirectory: false
            )
            if entries.contains(where: {
                $0.standardizedFileURL.path == destination.standardizedFileURL.path
            }) {
                try FileManager.default.removeItem(at: destination)
            }
            return destination
        } catch let error as RecorderAIError {
            throw error
        } catch {
            throw RecorderAIError.invalidCheckpoint("AI chunk workspace is unsafe")
        }
    }

    public func discardJob() throws {
        do {
            guard FileManager.default.fileExists(atPath: jobDirectoryURL.path) else { return }
            try Self.requireDirectory(jobDirectoryURL)
            for entry in try Self.validatedChunkEntries(in: jobDirectoryURL) {
                try FileManager.default.removeItem(at: entry)
            }
            try FileManager.default.removeItem(at: jobDirectoryURL)
        } catch let error as RecorderAIError {
            throw error
        } catch {
            throw RecorderAIError.invalidCheckpoint("AI chunk workspace could not be removed safely")
        }
    }

    public static func discardAll(in projectBundleURL: URL) throws {
        do {
            let projectBundleURL = projectBundleURL.standardizedFileURL
            try requireProjectBundle(projectBundleURL)
            let rootURL = try PackagePathPolicy.resolvedURL(for: rootPath, below: projectBundleURL)
            guard FileManager.default.fileExists(atPath: rootURL.path) else { return }
            try requireDirectory(rootURL)
            let jobDirectories = try FileManager.default.contentsOfDirectory(
                at: rootURL,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )
            for directory in jobDirectories {
                guard let jobID = UUID(uuidString: directory.lastPathComponent),
                      directory.lastPathComponent == jobID.uuidString.lowercased()
                else { throw RecorderAIError.invalidCheckpoint("AI chunk workspace contains an unexpected entry") }
                try requireDirectory(directory)
                let workspace = try AnalysisAudioChunkWorkspace(
                    projectBundleURL: projectBundleURL,
                    jobID: jobID
                )
                try workspace.discardJob()
            }
            try FileManager.default.removeItem(at: rootURL)
        } catch let error as RecorderAIError {
            throw error
        } catch {
            throw RecorderAIError.invalidCheckpoint("AI chunk workspaces could not be removed safely")
        }
    }

    private func ensureWorkspaceDirectories() throws {
        try Self.requireProjectBundle(projectBundleURL)
        let autosaveURL = try PackagePathPolicy.resolvedURL(for: "autosave", below: projectBundleURL)
        try Self.ensureDirectory(autosaveURL, permissions: nil)
        let rootURL = try PackagePathPolicy.resolvedURL(for: Self.rootPath, below: projectBundleURL)
        try Self.ensureDirectory(rootURL, permissions: 0o700)
        try Self.ensureDirectory(jobDirectoryURL, permissions: 0o700)
    }

    private static func requireProjectBundle(_ url: URL) throws {
        guard url.pathExtension.lowercased() == RecorderProjectLayout.bundleExtension else {
            throw RecorderAIError.invalidCheckpoint("AI chunk workspace is outside a recorder project")
        }
        try requireDirectory(url)
    }

    private static func ensureDirectory(_ url: URL, permissions: Int?) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try requireDirectory(url)
        } else {
            let attributes = permissions.map { [FileAttributeKey.posixPermissions: $0] }
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: false,
                attributes: attributes
            )
        }
        if let permissions {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: url.path
            )
        }
    }

    private static func requireDirectory(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw RecorderAIError.invalidCheckpoint("AI chunk workspace directory is unsafe")
        }
    }

    private static func validatedChunkEntries(in directory: URL) throws -> [URL] {
        let entries = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]
        )
        guard entries.count <= Self.maximumChunkIndex + 1 else {
            throw RecorderAIError.invalidCheckpoint("AI chunk workspace contains too many entries")
        }
        for entry in entries {
            let values = try entry.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            let stem = entry.deletingPathExtension().lastPathComponent
            guard values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  entry.pathExtension == "m4a",
                  let index = Int(stem),
                  (0 ... maximumChunkIndex).contains(index),
                  entry.lastPathComponent == chunkFileName(index)
            else { throw RecorderAIError.invalidCheckpoint("AI chunk workspace contains an unexpected entry") }
        }
        return entries
    }

    private static func chunkFileName(_ index: Int) -> String {
        String(format: "%04d.m4a", index)
    }
}
