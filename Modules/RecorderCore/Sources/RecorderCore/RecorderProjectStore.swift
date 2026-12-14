import Foundation

public actor RecorderProjectStore {
    private static let coordinator = RecorderProjectIOCoordinator()

    public init() {}

    public func save(_ document: RecorderProjectDocument, to bundleURL: URL) async throws {
        try await Self.coordinator.save(document, to: bundleURL)
    }

    public func load(from bundleURL: URL) async throws -> RecorderProjectDocument {
        try await Self.coordinator.load(from: bundleURL)
    }

    public func commitStagedMedia(
        at stagedURL: URL,
        relativePath: String,
        to bundleURL: URL
    ) async throws -> URL {
        try await Self.coordinator.commitStagedMedia(
            at: stagedURL,
            relativePath: relativePath,
            to: bundleURL
        )
    }
}

private actor RecorderProjectIOCoordinator {
    private static let metadataCommitSchemaVersion = 1
    private static let maximumRetainedGenerations = 2
    private static let maximumRecoveryCandidates = 16
    private static let abandonedStagingLifetime: TimeInterval = 24 * 60 * 60
    private let fileManager = FileManager()

    private struct MetadataCommit: Codable, Equatable, Sendable {
        var schemaVersion: Int
        var generationID: UUID
        var previousGenerationID: UUID?
        var projectID: UUID
        var autosaveSequence: Int64
    }

    private struct EncodedComponent {
        var path: String
        var data: Data
    }

    func save(
        _ document: RecorderProjectDocument,
        to bundleURL: URL
    ) throws {
        try validateBundleURL(bundleURL, fileManager: fileManager, mustExist: false)
        try RecorderProjectValidator.validate(document)
        try ensureBundleDirectory(bundleURL, fileManager: fileManager)
        for path in RecorderProjectLayout.directories {
            try ensureDirectory(path: path, below: bundleURL, fileManager: fileManager)
        }

        let previousCommit: MetadataCommit?
        if try regularFileExists(
            path: RecorderProjectLayout.metadataCommit,
            below: bundleURL,
            fileManager: fileManager
        ) {
            previousCommit = try metadataCommit(below: bundleURL, fileManager: fileManager)
        } else {
            previousCommit = nil
        }
        let decoder = Self.decoder()
        var currentDocument: RecorderProjectDocument?
        if let previousCommit {
            do {
                currentDocument = try loadCommittedDocument(
                    previousCommit,
                    decoder: decoder,
                    below: bundleURL,
                    fileManager: fileManager
                )
            } catch let RecorderCoreError.unsupportedSchemaVersion(version) {
                throw RecorderCoreError.unsupportedSchemaVersion(version)
            } catch {
                currentDocument = nil
            }
        }
        if let currentDocument {
            guard currentDocument.manifest.projectID == document.manifest.projectID else {
                throw RecorderCoreError.invalidManifestReference(RecorderProjectLayout.metadataCommit)
            }
            guard document.recovery.autosaveSequence >= currentDocument.recovery.autosaveSequence else {
                throw RecorderCoreError.invalidEdit("stale autosave generation")
            }
            if document.recovery.autosaveSequence == currentDocument.recovery.autosaveSequence {
                guard document == currentDocument else {
                    throw RecorderCoreError.invalidEdit("conflicting autosave generation")
                }
            }
        }
        let previousGenerationID: UUID?
        if currentDocument != nil {
            previousGenerationID = previousCommit?.generationID
        } else if let fallbackID = previousCommit?.previousGenerationID,
                  let fallback = try? loadGenerationIfValid(
                      fallbackID,
                      decoder: decoder,
                      below: bundleURL,
                      fileManager: fileManager
                  ),
                  fallback.manifest.projectID == document.manifest.projectID,
                  fallback.recovery.autosaveSequence <= document.recovery.autosaveSequence {
            previousGenerationID = fallbackID
        } else {
            previousGenerationID = nil
        }

        let encoder = Self.encoder()
        let components = try encodedComponents(document, encoder: encoder)
        let generationID = UUID()
        let generationName = generationID.uuidString.lowercased()
        let stagingPath = "\(RecorderProjectLayout.metadataDirectory)/.staging-\(generationName)"
        let generationPath = "\(RecorderProjectLayout.metadataGenerationsDirectory)/\(generationName)"
        let stagingURL = try PackagePathPolicy.resolvedURL(for: stagingPath, below: bundleURL)
        let generationURL = try PackagePathPolicy.resolvedURL(for: generationPath, below: bundleURL)
        try ensureDirectory(path: stagingPath, below: bundleURL, fileManager: fileManager)

        var generationWasPromoted = false
        var commitWasWritten = false
        defer {
            if fileManager.fileExists(atPath: stagingURL.path) {
                try? fileManager.removeItem(at: stagingURL)
            }
            if generationWasPromoted,
               !commitWasWritten,
               fileManager.fileExists(atPath: generationURL.path) {
                try? fileManager.removeItem(at: generationURL)
            }
        }

        for component in components {
            try write(
                component.data,
                path: component.path,
                below: stagingURL,
                fileManager: fileManager
            )
        }
        guard !fileManager.fileExists(atPath: generationURL.path) else {
            throw RecorderCoreError.invalidProjectPath(generationPath)
        }
        try fileManager.moveItem(at: stagingURL, to: generationURL)
        generationWasPromoted = true

        // Keep the documented root files as compatibility mirrors. The commit
        // pointer below remains the single authority for an internally loaded
        // document, so a crash between mirror replacements cannot expose a
        // mixed generation to DisplayPilot.
        for component in components {
            try write(
                component.data,
                path: component.path,
                below: bundleURL,
                fileManager: fileManager
            )
        }

        let commit = MetadataCommit(
            schemaVersion: Self.metadataCommitSchemaVersion,
            generationID: generationID,
            previousGenerationID: previousGenerationID,
            projectID: document.manifest.projectID,
            autosaveSequence: document.recovery.autosaveSequence
        )
        try write(
            encoder.encode(commit),
            path: RecorderProjectLayout.metadataCommit,
            below: bundleURL,
            fileManager: fileManager
        )
        commitWasWritten = true

        try? pruneMetadata(
            below: bundleURL,
            keeping: Set([generationID, previousGenerationID].compactMap { $0 }),
            fileManager: fileManager
        )
    }

    func load(from bundleURL: URL) throws -> RecorderProjectDocument {
        try validateBundleURL(bundleURL, fileManager: fileManager, mustExist: true)
        let decoder = Self.decoder()
        if try regularFileExists(
            path: RecorderProjectLayout.metadataCommit,
            below: bundleURL,
            fileManager: fileManager
        ) {
            let commit: MetadataCommit
            do {
                commit = try metadataCommit(below: bundleURL, fileManager: fileManager)
            } catch let RecorderCoreError.unsupportedSchemaVersion(version) {
                throw RecorderCoreError.unsupportedSchemaVersion(version)
            } catch {
                if let recovered = try recoverLatestGeneration(
                    below: bundleURL,
                    excluding: [],
                    expectedProjectID: nil,
                    decoder: decoder,
                    fileManager: fileManager
                ) {
                    return recovered
                }
                throw error
            }

            do {
                return try loadCommittedDocument(
                    commit,
                    decoder: decoder,
                    below: bundleURL,
                    fileManager: fileManager
                )
            } catch let RecorderCoreError.unsupportedSchemaVersion(version) {
                throw RecorderCoreError.unsupportedSchemaVersion(version)
            } catch {
                if let previousGenerationID = commit.previousGenerationID,
                   let previous = try loadGenerationIfValid(
                       previousGenerationID,
                       decoder: decoder,
                       below: bundleURL,
                       fileManager: fileManager
                   ),
                   previous.manifest.projectID == commit.projectID,
                   previous.recovery.autosaveSequence <= commit.autosaveSequence {
                    return previous
                }
                if let recovered = try recoverLatestGeneration(
                    below: bundleURL,
                    excluding: Set([commit.generationID, commit.previousGenerationID].compactMap { $0 }),
                    expectedProjectID: commit.projectID,
                    decoder: decoder,
                    fileManager: fileManager
                ) {
                    return recovered
                }
                throw error
            }
        }

        // A complete generation can exist before the first commit pointer only
        // if the process stopped during the initial root-mirror phase. Recover
        // it instead of treating that first capture as irretrievably damaged.
        if let recovered = try recoverLatestGeneration(
            below: bundleURL,
            excluding: [],
            expectedProjectID: nil,
            decoder: decoder,
            fileManager: fileManager
        ) {
            return recovered
        }
        return try loadDocument(from: bundleURL, decoder: decoder, fileManager: fileManager)
    }

    func commitStagedMedia(
        at stagedURL: URL,
        relativePath: String,
        to bundleURL: URL
    ) throws -> URL {
        try validateBundleURL(bundleURL, fileManager: fileManager, mustExist: true)
        guard relativePath.hasPrefix("media/") ||
                relativePath.hasPrefix("proxies/") ||
                relativePath.hasPrefix("waveforms/")
        else { throw RecorderCoreError.invalidProjectPath(relativePath) }
        let destination = try PackagePathPolicy.resolvedURL(for: relativePath, below: bundleURL)
        try ensureDirectory(
            path: relativePath.split(separator: "/").dropLast().joined(separator: "/"),
            below: bundleURL,
            fileManager: fileManager
        )
        guard !fileManager.fileExists(atPath: destination.path) else {
            throw RecorderCoreError.invalidProjectPath("destination already exists: \(relativePath)")
        }
        try fileManager.moveItem(at: stagedURL, to: destination)
        return destination
    }

    private func loadDocument(
        from root: URL,
        decoder: JSONDecoder,
        fileManager: FileManager
    ) throws -> RecorderProjectDocument {
        let manifest: RecorderProjectManifest = try decode(
            RecorderProjectManifest.self,
            path: RecorderProjectLayout.manifest,
            below: root,
            decoder: decoder,
            fileManager: fileManager
        )
        guard manifest.schemaVersion == RecorderProjectManifest.currentSchemaVersion else {
            throw RecorderCoreError.unsupportedSchemaVersion(manifest.schemaVersion)
        }
        let document = RecorderProjectDocument(
            manifest: manifest,
            transcript: try decode(
                TranscriptDocument.self,
                path: RecorderProjectLayout.transcript,
                below: root,
                decoder: decoder,
                fileManager: fileManager
            ),
            chapters: try decode(
                ChapterDocument.self,
                path: RecorderProjectLayout.chapters,
                below: root,
                decoder: decoder,
                fileManager: fileManager
            ),
            cursorEvents: try decode(
                [CursorEvent].self,
                path: RecorderProjectLayout.cursorEvents,
                below: root,
                decoder: decoder,
                fileManager: fileManager
            ),
            zoomKeyframes: try decode(
                [ZoomKeyframe].self,
                path: RecorderProjectLayout.zoomKeyframes,
                below: root,
                decoder: decoder,
                fileManager: fileManager
            ),
            recovery: try decode(
                RecorderRecoveryState.self,
                path: RecorderProjectLayout.recovery,
                below: root,
                decoder: decoder,
                fileManager: fileManager
            )
        )
        try RecorderProjectValidator.validate(document)
        return document
    }

    private func loadCommittedDocument(
        _ commit: MetadataCommit,
        decoder: JSONDecoder,
        below bundleURL: URL,
        fileManager: FileManager
    ) throws -> RecorderProjectDocument {
        guard commit.schemaVersion == Self.metadataCommitSchemaVersion else {
            throw RecorderCoreError.unsupportedSchemaVersion(commit.schemaVersion)
        }
        guard let document = try loadGenerationIfValid(
            commit.generationID,
            decoder: decoder,
            below: bundleURL,
            fileManager: fileManager
        ),
        document.manifest.projectID == commit.projectID,
        document.recovery.autosaveSequence == commit.autosaveSequence
        else {
            throw RecorderCoreError.invalidManifestReference(RecorderProjectLayout.metadataCommit)
        }
        return document
    }

    private func loadGenerationIfValid(
        _ generationID: UUID,
        decoder: JSONDecoder,
        below bundleURL: URL,
        fileManager: FileManager
    ) throws -> RecorderProjectDocument? {
        let path = generationPath(generationID)
        guard try directoryExists(path: path, below: bundleURL, fileManager: fileManager) else {
            return nil
        }
        let root = try PackagePathPolicy.resolvedURL(for: path, below: bundleURL)
        return try loadDocument(from: root, decoder: decoder, fileManager: fileManager)
    }

    private func recoverLatestGeneration(
        below bundleURL: URL,
        excluding excluded: Set<UUID>,
        expectedProjectID: UUID?,
        decoder: JSONDecoder,
        fileManager: FileManager
    ) throws -> RecorderProjectDocument? {
        guard try directoryExists(
            path: RecorderProjectLayout.metadataGenerationsDirectory,
            below: bundleURL,
            fileManager: fileManager
        ) else { return nil }
        let directory = try PackagePathPolicy.resolvedURL(
            for: RecorderProjectLayout.metadataGenerationsDirectory,
            below: bundleURL
        )
        let candidates = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ).compactMap { url -> (UUID, URL, Date)? in
            guard let generationID = canonicalGenerationID(url.lastPathComponent),
                  !excluded.contains(generationID),
                  let values = try? url.resourceValues(forKeys: [
                      .contentModificationDateKey,
                      .isDirectoryKey,
                      .isSymbolicLinkKey
                  ]),
                  values.isDirectory == true,
                  values.isSymbolicLink != true
            else { return nil }
            return (generationID, url, values.contentModificationDate ?? .distantPast)
        }.sorted {
            if $0.2 != $1.2 { return $0.2 > $1.2 }
            return $0.0.uuidString < $1.0.uuidString
        }.prefix(Self.maximumRecoveryCandidates)

        for (_, url, _) in candidates {
            do {
                let document = try loadDocument(from: url, decoder: decoder, fileManager: fileManager)
                guard expectedProjectID == nil || document.manifest.projectID == expectedProjectID else {
                    continue
                }
                return document
            } catch let RecorderCoreError.unsupportedSchemaVersion(version) {
                throw RecorderCoreError.unsupportedSchemaVersion(version)
            } catch {
                continue
            }
        }
        return nil
    }

    private func encodedComponents(
        _ document: RecorderProjectDocument,
        encoder: JSONEncoder
    ) throws -> [EncodedComponent] {
        [
            EncodedComponent(path: RecorderProjectLayout.transcript, data: try encoder.encode(document.transcript)),
            EncodedComponent(path: RecorderProjectLayout.chapters, data: try encoder.encode(document.chapters)),
            EncodedComponent(path: RecorderProjectLayout.cursorEvents, data: try encoder.encode(document.cursorEvents)),
            EncodedComponent(path: RecorderProjectLayout.zoomKeyframes, data: try encoder.encode(document.zoomKeyframes)),
            EncodedComponent(path: RecorderProjectLayout.recovery, data: try encoder.encode(document.recovery)),
            EncodedComponent(path: RecorderProjectLayout.manifest, data: try encoder.encode(document.manifest))
        ]
    }

    private func metadataCommit(below root: URL, fileManager: FileManager) throws -> MetadataCommit {
        let commit: MetadataCommit = try decode(
            MetadataCommit.self,
            path: RecorderProjectLayout.metadataCommit,
            below: root,
            decoder: Self.decoder(),
            fileManager: fileManager
        )
        guard commit.schemaVersion == Self.metadataCommitSchemaVersion else {
            throw RecorderCoreError.unsupportedSchemaVersion(commit.schemaVersion)
        }
        return commit
    }

    private func write(
        _ data: Data,
        path: String,
        below root: URL,
        fileManager: FileManager
    ) throws {
        let parentPath = path.split(separator: "/").dropLast().joined(separator: "/")
        if !parentPath.isEmpty {
            try ensureDirectory(path: parentPath, below: root, fileManager: fileManager)
        }
        let url = try safeFileURL(path: path, below: root, fileManager: fileManager)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    private func decode<T: Decodable>(
        _ type: T.Type,
        path: String,
        below root: URL,
        decoder: JSONDecoder,
        fileManager: FileManager
    ) throws -> T {
        guard try regularFileExists(path: path, below: root, fileManager: fileManager) else {
            throw RecorderCoreError.missingRequiredFile(path)
        }
        let url = try safeFileURL(path: path, below: root, fileManager: fileManager)
        return try decoder.decode(type, from: Data(contentsOf: url, options: .mappedIfSafe))
    }

    private func validateBundleURL(
        _ url: URL,
        fileManager: FileManager,
        mustExist: Bool
    ) throws {
        guard url.pathExtension.lowercased() == RecorderProjectLayout.bundleExtension else {
            throw RecorderCoreError.invalidProjectPath(url.path)
        }
        guard fileManager.fileExists(atPath: url.path) else {
            if mustExist { throw RecorderCoreError.invalidProjectPath(url.path) }
            return
        }
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(url.path)
        }
    }

    private func ensureBundleDirectory(_ url: URL, fileManager: FileManager) throws {
        if !fileManager.fileExists(atPath: url.path) {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
        try validateBundleURL(url, fileManager: fileManager, mustExist: true)
    }

    private func ensureDirectory(
        path: String,
        below root: URL,
        fileManager: FileManager
    ) throws {
        try PackagePathPolicy.validate(path)
        let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(root.path)
        }
        var current = root.standardizedFileURL
        for component in path.split(separator: "/") {
            current.appendPathComponent(String(component), isDirectory: true)
            if fileManager.fileExists(atPath: current.path) {
                let values = try current.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else {
                    throw RecorderCoreError.invalidProjectPath(path)
                }
            } else {
                try fileManager.createDirectory(at: current, withIntermediateDirectories: false)
            }
        }
    }

    private func directoryExists(
        path: String,
        below root: URL,
        fileManager: FileManager
    ) throws -> Bool {
        try PackagePathPolicy.validate(path)
        let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(root.path)
        }
        var url = root.standardizedFileURL
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component), isDirectory: true)
            guard fileManager.fileExists(atPath: url.path) else { return false }
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw RecorderCoreError.invalidProjectPath(path)
            }
        }
        return true
    }

    private func regularFileExists(
        path: String,
        below root: URL,
        fileManager: FileManager
    ) throws -> Bool {
        let url = try PackagePathPolicy.resolvedURL(for: path, below: root)
        let parentPath = path.split(separator: "/").dropLast().joined(separator: "/")
        if !parentPath.isEmpty,
           try !directoryExists(path: parentPath, below: root, fileManager: fileManager) {
            return false
        }
        guard fileManager.fileExists(atPath: url.path) else { return false }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(path)
        }
        return true
    }

    private func safeFileURL(
        path: String,
        below root: URL,
        fileManager: FileManager
    ) throws -> URL {
        let url = try PackagePathPolicy.resolvedURL(for: path, below: root)
        let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(root.path)
        }
        var parent = root.standardizedFileURL
        for component in path.split(separator: "/").dropLast() {
            parent.appendPathComponent(String(component), isDirectory: true)
            let values = try parent.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw RecorderCoreError.invalidProjectPath(path)
            }
        }
        if fileManager.fileExists(atPath: url.path) {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw RecorderCoreError.invalidProjectPath(path)
            }
        }
        return url
    }

    private func generationPath(_ id: UUID) -> String {
        "\(RecorderProjectLayout.metadataGenerationsDirectory)/\(id.uuidString.lowercased())"
    }

    private func canonicalGenerationID(_ value: String) -> UUID? {
        guard let id = UUID(uuidString: value), id.uuidString.lowercased() == value else { return nil }
        return id
    }

    private func pruneMetadata(
        below bundleURL: URL,
        keeping required: Set<UUID>,
        fileManager: FileManager
    ) throws {
        let metadataURL = try PackagePathPolicy.resolvedURL(
            for: RecorderProjectLayout.metadataDirectory,
            below: bundleURL
        )
        let now = Date()
        for url in try fileManager.contentsOfDirectory(
            at: metadataURL,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ) where url.lastPathComponent.hasPrefix(".staging-") {
            let values = try url.resourceValues(forKeys: [
                .contentModificationDateKey,
                .isDirectoryKey,
                .isSymbolicLinkKey
            ])
            guard values.isDirectory == true, values.isSymbolicLink != true else { continue }
            guard now.timeIntervalSince(values.contentModificationDate ?? now) >= Self.abandonedStagingLifetime else {
                continue
            }
            try? fileManager.removeItem(at: url)
        }

        let generationsURL = try PackagePathPolicy.resolvedURL(
            for: RecorderProjectLayout.metadataGenerationsDirectory,
            below: bundleURL
        )
        let generations = try fileManager.contentsOfDirectory(
            at: generationsURL,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ).compactMap { url -> (UUID, URL, Date)? in
            guard let id = canonicalGenerationID(url.lastPathComponent),
                  let values = try? url.resourceValues(forKeys: [
                      .contentModificationDateKey,
                      .isDirectoryKey,
                      .isSymbolicLinkKey
                  ]),
                  values.isDirectory == true,
                  values.isSymbolicLink != true
            else { return nil }
            return (id, url, values.contentModificationDate ?? .distantPast)
        }.sorted {
            if $0.2 != $1.2 { return $0.2 > $1.2 }
            return $0.0.uuidString < $1.0.uuidString
        }
        var retained = required
        retained.formUnion(generations.prefix(Self.maximumRetainedGenerations).map(\.0))
        for (id, url, _) in generations where !retained.contains(id) {
            try? fileManager.removeItem(at: url)
        }
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
