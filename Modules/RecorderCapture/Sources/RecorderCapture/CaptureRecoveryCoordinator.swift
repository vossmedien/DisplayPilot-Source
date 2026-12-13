import Foundation

public protocol CaptureRecoveryCoordinating: Sendable {
    func prepare(captureID: UUID, configuration: CaptureConfiguration, now: Date) async throws
    func beginSegment(index: Int, timelineSegmentID: UUID, now: Date) async throws -> CaptureSegmentWorkspace
    func finalizeSegment(
        id: UUID,
        roles: Set<CaptureArtifactRole>,
        projectStartMs: Int64,
        durationMs: Int64,
        now: Date
    ) async throws
    func markPaused(now: Date) async throws
    func markRecording(now: Date) async throws
    func markInterrupted(code: String, now: Date) async throws
    func markStopped(now: Date) async throws
}

public actor CaptureRecoveryCoordinator: CaptureRecoveryCoordinating {
    public static let manifestFileName = "capture-recovery.json"

    private let rootURL: URL
    private let fileSystem: any CaptureRecoveryFileSystem
    private var manifest: CaptureRecoveryManifest?

    public init(
        rootURL: URL,
        fileSystem: any CaptureRecoveryFileSystem = LocalCaptureRecoveryFileSystem()
    ) {
        self.rootURL = rootURL.standardizedFileURL
        self.fileSystem = fileSystem
    }

    public func prepare(
        captureID: UUID,
        configuration: CaptureConfiguration,
        now: Date = Date()
    ) throws {
        guard manifest == nil, !fileSystem.itemExists(manifestURL) else {
            throw CaptureRecoveryError.alreadyInitialized
        }
        try performFileOperation("create-root") {
            try fileSystem.createDirectory(rootURL)
            try fileSystem.createDirectory(stagingRootURL)
            try fileSystem.createDirectory(finalRootURL)
        }
        let manifest = CaptureRecoveryManifest(
            captureID: captureID,
            configuration: configuration,
            state: .recording,
            createdAt: now,
            updatedAt: now
        )
        try persist(manifest)
        self.manifest = manifest
    }

    public func load() throws -> CaptureRecoveryManifest {
        guard fileSystem.itemExists(manifestURL) else { throw CaptureRecoveryError.manifestMissing }
        var loaded: CaptureRecoveryManifest
        do {
            let data = try fileSystem.readData(from: manifestURL)
            loaded = try Self.decoder.decode(CaptureRecoveryManifest.self, from: data)
        } catch let error as CaptureRecoveryError {
            throw error
        } catch {
            throw CaptureRecoveryError.corruptManifest
        }
        guard (1 ... CaptureRecoveryManifest.currentSchemaVersion).contains(loaded.schemaVersion) else {
            throw CaptureRecoveryError.unsupportedManifestSchema(loaded.schemaVersion)
        }
        let requiresMigration = loaded.schemaVersion == 1
        if requiresMigration {
            loaded.schemaVersion = CaptureRecoveryManifest.currentSchemaVersion
        }
        try validateManifest(loaded)
        if requiresMigration {
            try persist(loaded)
        }
        manifest = loaded
        return loaded
    }

    public func beginSegment(
        index: Int,
        timelineSegmentID: UUID,
        now: Date = Date()
    ) throws -> CaptureSegmentWorkspace {
        var manifest = try requireManifest()
        guard manifest.state == .recording else {
            throw CaptureRecoveryError.invalidCaptureState(manifest.state)
        }
        guard !manifest.segments.contains(where: { $0.index == index }) else {
            throw CaptureRecoveryError.duplicateSegmentIndex(index)
        }
        let segmentID = UUID()
        let directoryName = String(format: "segment-%06d-%@", index, segmentID.uuidString.lowercased())
        let stagingRelativePath = "staging/\(directoryName)"
        let finalRelativePath = "segments/\(directoryName)"
        let stagingURL = try safeURL(relativePath: stagingRelativePath)
        try performFileOperation("create-segment") {
            try fileSystem.createDirectory(stagingURL)
        }
        manifest.segments.append(CaptureRecoverySegment(
            id: segmentID,
            index: index,
            timelineSegmentID: timelineSegmentID,
            state: .writing,
            stagingRelativePath: stagingRelativePath,
            finalRelativePath: finalRelativePath,
            artifacts: [],
            createdAt: now,
            updatedAt: now
        ))
        manifest.updatedAt = now
        try commit(manifest)
        return CaptureSegmentWorkspace(
            segmentID: segmentID,
            timelineSegmentID: timelineSegmentID,
            stagingDirectory: stagingURL
        )
    }

    public func finalizeSegment(
        id: UUID,
        roles: Set<CaptureArtifactRole>,
        projectStartMs: Int64,
        durationMs: Int64,
        now: Date = Date()
    ) throws {
        guard !roles.isEmpty else { throw CaptureRecoveryError.noArtifacts }
        try validateProjectRange(startMs: projectStartMs, durationMs: durationMs)
        var manifest = try requireManifest()
        guard let index = manifest.segments.firstIndex(where: { $0.id == id }) else {
            throw CaptureRecoveryError.segmentMissing(id)
        }
        guard manifest.segments[index].state == .writing || manifest.segments[index].state == .interrupted else {
            throw CaptureRecoveryError.invalidSegmentState(manifest.segments[index].state)
        }
        let segment = manifest.segments[index]
        let stagingURL = try safeURL(relativePath: segment.stagingRelativePath)
        let finalURL = try safeURL(relativePath: segment.finalRelativePath)
        var artifacts: [CaptureRecoveryArtifact] = []
        for role in roles.sorted(by: { $0.rawValue < $1.rawValue }) {
            let artifactURL = stagingURL.appendingPathComponent(role.fileName, isDirectory: false)
            guard fileSystem.itemExists(artifactURL) else { throw CaptureRecoveryError.missingArtifact(role) }
            let size = try performFileOperation("inspect-artifact") {
                try fileSystem.regularFileSize(artifactURL)
            }
            guard size > 0 else { throw CaptureRecoveryError.emptyArtifact(role) }
            artifacts.append(CaptureRecoveryArtifact(
                role: role,
                relativePath: "\(segment.finalRelativePath)/\(role.fileName)",
                byteCount: size
            ))
        }

        manifest.segments[index].state = .promoting
        manifest.segments[index].artifacts = artifacts
        manifest.segments[index].projectStartMs = projectStartMs
        manifest.segments[index].durationMs = durationMs
        manifest.segments[index].updatedAt = now
        manifest.updatedAt = now
        try commit(manifest)

        try performFileOperation("promote-segment") {
            try fileSystem.moveItem(at: stagingURL, to: finalURL)
        }

        manifest.segments[index].state = .finalized
        manifest.segments[index].updatedAt = now
        manifest.updatedAt = now
        try commit(manifest)
    }

    public func markPaused(now: Date = Date()) throws {
        var manifest = try requireManifest()
        guard manifest.state == .recording else {
            throw CaptureRecoveryError.invalidCaptureState(manifest.state)
        }
        manifest.state = .paused
        manifest.updatedAt = now
        try commit(manifest)
    }

    public func markRecording(now: Date = Date()) throws {
        var manifest = try requireManifest()
        guard manifest.state == .paused || manifest.state == .interrupted else {
            throw CaptureRecoveryError.invalidCaptureState(manifest.state)
        }
        manifest.state = .recording
        manifest.interruptionCode = nil
        manifest.updatedAt = now
        try commit(manifest)
    }

    public func markInterrupted(code: String, now: Date = Date()) throws {
        var manifest = try requireManifest()
        guard manifest.state != .stopped else {
            throw CaptureRecoveryError.invalidCaptureState(manifest.state)
        }
        manifest.state = .interrupted
        manifest.interruptionCode = Self.sanitizedCode(code)
        manifest.updatedAt = now
        for index in manifest.segments.indices where manifest.segments[index].state == .writing {
            manifest.segments[index].state = .interrupted
            manifest.segments[index].updatedAt = now
        }
        try commit(manifest)
    }

    public func markStopped(now: Date = Date()) throws {
        var manifest = try requireManifest()
        guard manifest.state == .recording || manifest.state == .paused else {
            throw CaptureRecoveryError.invalidCaptureState(manifest.state)
        }
        guard manifest.segments.allSatisfy({ $0.state == .finalized }) else {
            throw CaptureRecoveryError.unfinishedSegments
        }
        manifest.state = .stopped
        manifest.updatedAt = now
        try commit(manifest)
    }

    public func reconcilePromotions(now: Date = Date()) throws -> CaptureRecoveryManifest {
        var manifest = try requireManifest()
        for index in manifest.segments.indices where manifest.segments[index].state == .promoting {
            let segment = manifest.segments[index]
            let finalURL = try safeURL(relativePath: segment.finalRelativePath)
            let stagingURL = try safeURL(relativePath: segment.stagingRelativePath)
            if fileSystem.itemExists(finalURL), try artifactsExist(segment.artifacts) {
                manifest.segments[index].state = .finalized
            } else if fileSystem.itemExists(stagingURL) {
                manifest.segments[index].state = .interrupted
                manifest.state = .interrupted
                manifest.interruptionCode = "promotion-incomplete"
            } else {
                manifest.segments[index].state = .interrupted
                manifest.state = .interrupted
                manifest.interruptionCode = "segment-artifacts-missing"
            }
            manifest.segments[index].updatedAt = now
            manifest.updatedAt = now
        }
        try commit(manifest)
        return manifest
    }

    public func recoverableSegments() throws -> [RecoverableCaptureSegment] {
        let manifest = try requireManifest()
        return try manifest.segments.compactMap { segment in
            guard segment.state == .writing || segment.state == .interrupted || segment.state == .promoting else {
                return nil
            }
            let stagingURL = try safeURL(relativePath: segment.stagingRelativePath)
            let finalURL = try safeURL(relativePath: segment.finalRelativePath)
            let directory = fileSystem.itemExists(stagingURL) ? stagingURL : finalURL
            guard fileSystem.itemExists(directory) else { return nil }
            var roles = Set<CaptureArtifactRole>()
            var totalBytes: Int64 = 0
            for role in CaptureArtifactRole.allCases {
                let url = directory.appendingPathComponent(role.fileName, isDirectory: false)
                guard fileSystem.itemExists(url), let size = try? fileSystem.regularFileSize(url), size > 0 else {
                    continue
                }
                roles.insert(role)
                totalBytes += size
            }
            guard !roles.isEmpty else { return nil }
            return RecoverableCaptureSegment(
                segmentID: segment.id,
                index: segment.index,
                directory: directory,
                presentRoles: roles,
                totalByteCount: totalBytes
            )
        }
    }

    public func snapshot() throws -> CaptureRecoveryManifest {
        try requireManifest()
    }

    private var manifestURL: URL {
        rootURL.appendingPathComponent(Self.manifestFileName, isDirectory: false)
    }

    private var stagingRootURL: URL {
        rootURL.appendingPathComponent("staging", isDirectory: true)
    }

    private var finalRootURL: URL {
        rootURL.appendingPathComponent("segments", isDirectory: true)
    }

    private func requireManifest() throws -> CaptureRecoveryManifest {
        guard let manifest else { throw CaptureRecoveryError.manifestMissing }
        return manifest
    }

    private func commit(_ candidate: CaptureRecoveryManifest) throws {
        try validateManifest(candidate)
        try persist(candidate)
        manifest = candidate
    }

    private func persist(_ manifest: CaptureRecoveryManifest) throws {
        let data: Data
        do {
            data = try Self.encoder.encode(manifest)
        } catch {
            throw CaptureRecoveryError.corruptManifest
        }
        try performFileOperation("write-manifest") {
            try fileSystem.writeDataAtomically(data, to: manifestURL)
        }
    }

    private func safeURL(relativePath: String) throws -> URL {
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.split(separator: "/").contains("..")
        else {
            throw CaptureRecoveryError.unsafeRelativePath(relativePath)
        }
        let candidate = rootURL.appendingPathComponent(relativePath).standardizedFileURL
        let rootPath = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        guard candidate.path.hasPrefix(rootPath) else {
            throw CaptureRecoveryError.unsafeRelativePath(relativePath)
        }
        return candidate
    }

    private func validateManifest(_ manifest: CaptureRecoveryManifest) throws {
        var segmentIDs = Set<UUID>()
        var timelineSegmentIDs = Set<UUID>()
        var segmentIndexes = Set<Int>()
        var previousProjectEndMs: Int64?
        for (expectedIndex, segment) in manifest.segments
            .sorted(by: { $0.index < $1.index })
            .enumerated() {
            guard segmentIDs.insert(segment.id).inserted,
                  timelineSegmentIDs.insert(segment.timelineSegmentID).inserted,
                  segmentIndexes.insert(segment.index).inserted,
                  segment.index == expectedIndex,
                  segment.stagingRelativePath.hasPrefix("staging/"),
                  segment.finalRelativePath.hasPrefix("segments/")
            else { throw CaptureRecoveryError.corruptManifest }
            _ = try safeURL(relativePath: segment.stagingRelativePath)
            _ = try safeURL(relativePath: segment.finalRelativePath)
            if segment.projectStartMs != nil || segment.durationMs != nil {
                try validateProjectRange(
                    startMs: segment.projectStartMs,
                    durationMs: segment.durationMs
                )
                guard let startMs = segment.projectStartMs,
                      let durationMs = segment.durationMs
                else { throw CaptureRecoveryError.corruptManifest }
                if let previousProjectEndMs, startMs < previousProjectEndMs {
                    throw CaptureRecoveryError.invalidProjectRange(
                        startMs: startMs,
                        durationMs: durationMs
                    )
                }
                previousProjectEndMs = startMs + durationMs
            }
            var roles = Set<CaptureArtifactRole>()
            for artifact in segment.artifacts {
                guard roles.insert(artifact.role).inserted,
                      artifact.byteCount > 0,
                      artifact.relativePath == "\(segment.finalRelativePath)/\(artifact.role.fileName)"
                else { throw CaptureRecoveryError.corruptManifest }
                _ = try safeURL(relativePath: artifact.relativePath)
            }
        }
    }

    private func validateProjectRange(startMs: Int64?, durationMs: Int64?) throws {
        guard let startMs,
              let durationMs,
              startMs >= 0,
              durationMs > 0,
              !startMs.addingReportingOverflow(durationMs).overflow
        else {
            throw CaptureRecoveryError.invalidProjectRange(
                startMs: startMs,
                durationMs: durationMs
            )
        }
    }

    private func artifactsExist(_ artifacts: [CaptureRecoveryArtifact]) throws -> Bool {
        guard !artifacts.isEmpty else { return false }
        for artifact in artifacts {
            let url = try safeURL(relativePath: artifact.relativePath)
            guard fileSystem.itemExists(url), try fileSystem.regularFileSize(url) == artifact.byteCount else {
                return false
            }
        }
        return true
    }

    private func performFileOperation<T>(_ code: String, operation: () throws -> T) throws -> T {
        do {
            return try operation()
        } catch let error as CaptureRecoveryError {
            throw error
        } catch {
            throw CaptureRecoveryError.fileOperationFailed(code)
        }
    }

    private static func sanitizedCode(_ code: String) -> String {
        let allowed = code.lowercased().map { character -> Character in
            character.isLetter || character.isNumber || character == "-" ? character : "-"
        }
        return String(allowed.prefix(64)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
