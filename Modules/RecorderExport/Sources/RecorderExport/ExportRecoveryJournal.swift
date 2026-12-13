import Foundation
import RecorderCore

public enum ExportRecoveryKind: String, Codable, Equatable, Sendable {
    case media
    case animatedGIF
    case portablePackage
}

public enum ExportRecoveryPhase: String, Codable, Equatable, Sendable {
    case rendering
    case packaging
    case inspecting
    case promoting

    fileprivate var order: Int {
        switch self {
        case .rendering: 0
        case .packaging: 1
        case .inspecting: 2
        case .promoting: 3
        }
    }
}

public struct ExportRecoveryArtifact: Codable, Equatable, Sendable {
    public let byteCount: Int64
    public let sha256: String
    public let videoID: UUID?
    public let revision: Int?

    public init(byteCount: Int64, sha256: String, videoID: UUID?, revision: Int?) {
        self.byteCount = byteCount
        self.sha256 = sha256
        self.videoID = videoID
        self.revision = revision
    }

    fileprivate func validated() throws -> Self {
        guard byteCount > 0,
              sha256.count == 64,
              sha256.allSatisfy({ "0123456789abcdef".contains($0) }),
              revision.map({ $0 > 0 }) ?? true
        else { throw ExportRecoveryJournalError.invalidRecord }
        return self
    }
}

public struct ExportRecoveryRecord: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let transactionID: UUID
    public let projectID: UUID
    public let kind: ExportRecoveryKind
    public let destinationURL: URL
    public var phase: ExportRecoveryPhase
    public var expectedArtifact: ExportRecoveryArtifact?
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        schemaVersion: Int = 1,
        transactionID: UUID = UUID(),
        projectID: UUID,
        kind: ExportRecoveryKind,
        destinationURL: URL,
        phase: ExportRecoveryPhase = .rendering,
        expectedArtifact: ExportRecoveryArtifact? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.transactionID = transactionID
        self.projectID = projectID
        self.kind = kind
        self.destinationURL = destinationURL.standardizedFileURL
        self.phase = phase
        self.expectedArtifact = expectedArtifact
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var stagedOutputURL: URL {
        destinationURL.deletingLastPathComponent().appendingPathComponent(
            ".displaypilot-export-\(transactionID.uuidString.lowercased()).\(destinationURL.pathExtension)",
            isDirectory: false
        )
    }

    public func temporaryDirectoryURL(below rootURL: URL) -> URL? {
        guard kind == .portablePackage else { return nil }
        return rootURL.standardizedFileURL.appendingPathComponent(
            "displaypilot-export-\(transactionID.uuidString.lowercased())",
            isDirectory: true
        )
    }

    fileprivate var packageStagingDirectoryURL: URL? {
        guard kind == .portablePackage else { return nil }
        return stagedOutputURL.deletingLastPathComponent().appendingPathComponent(
            ".\(stagedOutputURL.lastPathComponent).staging",
            isDirectory: true
        )
    }

    fileprivate var packagePartialURL: URL? {
        guard kind == .portablePackage else { return nil }
        return stagedOutputURL.deletingLastPathComponent().appendingPathComponent(
            ".\(stagedOutputURL.lastPathComponent).partial",
            isDirectory: false
        )
    }

    fileprivate func validated(temporaryRootURL: URL) throws -> Self {
        // Cocoa can round-trip the same temporary destination as either
        // /private/tmp or /tmp. Canonicalize the decoded value instead of
        // quarantining a journal that the app itself just wrote.
        let standardizedDestinationURL = destinationURL.standardizedFileURL
        let allowedExtensions: Set<String> = switch kind {
        case .media: ["mp4", "mov"]
        case .animatedGIF: ["gif"]
        case .portablePackage: ["dpvideo"]
        }
        guard schemaVersion == 1,
              standardizedDestinationURL.isFileURL,
              !standardizedDestinationURL.lastPathComponent.isEmpty,
              allowedExtensions.contains(standardizedDestinationURL.pathExtension.lowercased()),
              createdAt <= updatedAt,
              (phase == .promoting ? expectedArtifact != nil : expectedArtifact == nil)
        else { throw ExportRecoveryJournalError.invalidRecord }
        if let expectedArtifact {
            _ = try expectedArtifact.validated()
        }
        let standardizedRecord = Self(
            schemaVersion: schemaVersion,
            transactionID: transactionID,
            projectID: projectID,
            kind: kind,
            destinationURL: standardizedDestinationURL,
            phase: phase,
            expectedArtifact: expectedArtifact,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
        if let temporaryDirectoryURL = standardizedRecord.temporaryDirectoryURL(
            below: temporaryRootURL
        ) {
            guard temporaryDirectoryURL.deletingLastPathComponent().standardizedFileURL
                    == temporaryRootURL.standardizedFileURL
            else { throw ExportRecoveryJournalError.invalidRecord }
        }
        return standardizedRecord
    }
}

public enum ExportRecoveryOutcome: Equatable, Sendable {
    case interrupted(ExportRecoveryRecord)
    case completed(ExportRecoveryRecord, ExportRecoveryArtifact)
    case invalidJournalQuarantined
}

public enum ExportRecoveryJournalError: Error, Equatable, Sendable {
    case invalidRecord
    case activeTransactionExists
    case transactionArtifactExists
    case transactionMismatch
    case invalidPhaseTransition
    case unsafeRecoveryArtifact
}

/// Persists one active export transaction. The journal never contains media or
/// secrets. Recovery paths are derived from a random transaction identifier,
/// so relaunch cleanup cannot remove the selected destination or project data.
public actor FileExportRecoveryJournal {
    private let directoryURL: URL
    private let temporaryRootURL: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(
        directoryURL: URL,
        temporaryRootURL: URL = FileManager.default.temporaryDirectory,
        fileManager: FileManager = .default
    ) {
        self.directoryURL = directoryURL.standardizedFileURL
        self.temporaryRootURL = temporaryRootURL.standardizedFileURL
        self.fileManager = fileManager
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }

    public func begin(_ record: ExportRecoveryRecord) throws {
        let record = try record.validated(temporaryRootURL: temporaryRootURL)
        try ensureDirectory()
        try validateDestinationDirectory(for: record)
        guard !fileManager.fileExists(atPath: journalURL.path) else {
            throw ExportRecoveryJournalError.activeTransactionExists
        }
        guard recoveryArtifactURLs(for: record).allSatisfy({
            !fileManager.fileExists(atPath: $0.path)
        }) else {
            throw ExportRecoveryJournalError.transactionArtifactExists
        }
        try write(record)
    }

    public func updatePhase(
        transactionID: UUID,
        phase: ExportRecoveryPhase,
        now: Date = Date()
    ) throws {
        var record = try requiredRecord(transactionID: transactionID)
        guard phase != .promoting,
              phase.order >= record.phase.order,
              record.phase != .promoting
        else { throw ExportRecoveryJournalError.invalidPhaseTransition }
        record.phase = phase
        record.expectedArtifact = nil
        record.updatedAt = max(now, record.createdAt)
        try write(record)
    }

    public func prepareForPromotion(
        transactionID: UUID,
        artifact: ExportRecoveryArtifact,
        now: Date = Date()
    ) throws {
        var record = try requiredRecord(transactionID: transactionID)
        guard record.phase != .promoting else {
            throw ExportRecoveryJournalError.invalidPhaseTransition
        }
        record.phase = .promoting
        record.expectedArtifact = try artifact.validated()
        record.updatedAt = max(now, record.createdAt)
        try write(record)
    }

    public func finish(transactionID: UUID) throws {
        guard fileManager.fileExists(atPath: journalURL.path) else { return }
        _ = try requiredRecord(transactionID: transactionID)
        try fileManager.removeItem(at: journalURL)
    }

    public func discard(transactionID: UUID) throws {
        let record = try requiredRecord(transactionID: transactionID)
        try cleanupArtifacts(for: record)
        try fileManager.removeItem(at: journalURL)
    }

    public func recoverInterrupted() throws -> ExportRecoveryOutcome? {
        guard fileManager.fileExists(atPath: journalURL.path) else { return nil }
        let record: ExportRecoveryRecord
        do {
            record = try loadRecord().validated(temporaryRootURL: temporaryRootURL)
        } catch {
            try quarantineInvalidJournal()
            return .invalidJournalQuarantined
        }

        if record.phase == .promoting,
           let artifact = record.expectedArtifact,
           try destinationMatches(record.destinationURL, artifact: artifact) {
            try cleanupArtifacts(for: record)
            try fileManager.removeItem(at: journalURL)
            return .completed(record, artifact)
        }

        try cleanupArtifacts(for: record)
        try fileManager.removeItem(at: journalURL)
        return .interrupted(record)
    }

    private var journalURL: URL {
        directoryURL.appendingPathComponent("active-export.json", isDirectory: false)
    }

    private func requiredRecord(transactionID: UUID) throws -> ExportRecoveryRecord {
        let record = try loadRecord().validated(temporaryRootURL: temporaryRootURL)
        guard record.transactionID == transactionID else {
            throw ExportRecoveryJournalError.transactionMismatch
        }
        return record
    }

    private func loadRecord() throws -> ExportRecoveryRecord {
        let values = try journalURL.resourceValues(forKeys: [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ])
        guard values.isRegularFile == true,
              values.isSymbolicLink != true,
              let size = values.fileSize,
              (1 ... 128 * 1_024).contains(size)
        else { throw ExportRecoveryJournalError.invalidRecord }
        return try decoder.decode(
            ExportRecoveryRecord.self,
            from: Data(contentsOf: journalURL, options: [.mappedIfSafe])
        )
    }

    private func write(_ record: ExportRecoveryRecord) throws {
        _ = try record.validated(temporaryRootURL: temporaryRootURL)
        try ensureDirectory()
        let data = try encoder.encode(record)
        try data.write(to: journalURL, options: [.atomic, .completeFileProtection])
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: journalURL.path)
    }

    private func ensureDirectory() throws {
        if fileManager.fileExists(atPath: directoryURL.path) {
            let values = try directoryURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw ExportRecoveryJournalError.unsafeRecoveryArtifact
            }
        } else {
            try fileManager.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directoryURL.path)
    }

    private func cleanupArtifacts(for record: ExportRecoveryRecord) throws {
        try validateDestinationDirectory(for: record)
        try removeExpectedItem(record.stagedOutputURL, expectsDirectory: false)
        if let packageStagingDirectoryURL = record.packageStagingDirectoryURL {
            try removeExpectedItem(packageStagingDirectoryURL, expectsDirectory: true)
        }
        if let packagePartialURL = record.packagePartialURL {
            try removeExpectedItem(packagePartialURL, expectsDirectory: false)
        }
        if let temporaryDirectoryURL = record.temporaryDirectoryURL(below: temporaryRootURL) {
            try removeExpectedItem(temporaryDirectoryURL, expectsDirectory: true)
        }
    }

    private func recoveryArtifactURLs(for record: ExportRecoveryRecord) -> [URL] {
        var urls = [record.stagedOutputURL]
        if let packageStagingDirectoryURL = record.packageStagingDirectoryURL {
            urls.append(packageStagingDirectoryURL)
        }
        if let packagePartialURL = record.packagePartialURL {
            urls.append(packagePartialURL)
        }
        if let temporaryDirectoryURL = record.temporaryDirectoryURL(below: temporaryRootURL) {
            urls.append(temporaryDirectoryURL)
        }
        return urls
    }

    private func validateDestinationDirectory(for record: ExportRecoveryRecord) throws {
        let directory = record.destinationURL.deletingLastPathComponent()
        guard fileManager.fileExists(atPath: directory.path) else {
            throw ExportRecoveryJournalError.unsafeRecoveryArtifact
        }
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw ExportRecoveryJournalError.unsafeRecoveryArtifact
        }
    }

    private func removeExpectedItem(_ url: URL, expectsDirectory: Bool) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        let values = try url.resourceValues(forKeys: [
            .isDirectoryKey,
            .isRegularFileKey,
            .isSymbolicLinkKey
        ])
        guard values.isSymbolicLink == true
                || expectsDirectory && values.isDirectory == true
                || !expectsDirectory && values.isRegularFile == true
        else { throw ExportRecoveryJournalError.unsafeRecoveryArtifact }
        try fileManager.removeItem(at: url)
    }

    private func destinationMatches(_ url: URL, artifact: ExportRecoveryArtifact) throws -> Bool {
        guard fileManager.fileExists(atPath: url.path) else { return false }
        let values = try url.resourceValues(forKeys: [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ])
        guard values.isRegularFile == true,
              values.isSymbolicLink != true,
              Int64(values.fileSize ?? 0) == artifact.byteCount
        else { return false }
        return try FileSHA256.hexadecimalDigest(of: url) == artifact.sha256
    }

    private func quarantineInvalidJournal() throws {
        try ensureDirectory()
        let quarantineURL = directoryURL.appendingPathComponent(
            "invalid-export-\(UUID().uuidString.lowercased()).json",
            isDirectory: false
        )
        try fileManager.moveItem(at: journalURL, to: quarantineURL)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: quarantineURL.path)
    }
}
