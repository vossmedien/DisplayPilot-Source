import Foundation
import RecorderCore

public actor DPVideoPackageBuilder {
    public static let videoPath = "video.mp4"
    public static let transcriptPath = "transcript.json"
    public static let chaptersPath = "chapters.json"
    public static let chaptersVTTPath = "chapters.vtt"
    public static let posterPath = "poster.jpg"
    public static let manifestPath = "manifest.json"
    public static let checksumsPath = "checksums.json"

    private let fileSystem: any StreamingExportFileSystem
    private let copyChunkSize: Int

    public init(
        fileSystem: any StreamingExportFileSystem = LocalStreamingExportFileSystem(),
        copyChunkSize: Int = 1_048_576
    ) {
        self.fileSystem = fileSystem
        self.copyChunkSize = copyChunkSize
    }

    public func stage(
        request: DPVideoExportRequest,
        at stagingDirectory: URL,
        thumbnailGenerator: any DPVideoThumbnailGenerating,
        limits: DPVideoPackageLimits = DPVideoPackageLimits(),
        cancellation: any ExportCancellationChecking = TaskExportCancellationChecker()
    ) async throws -> DPVideoStagedPackage {
        let normalized = try Self.validateAndNormalize(request)
        let stagingDirectory = stagingDirectory.standardizedFileURL
        guard !fileSystem.itemExists(stagingDirectory) else {
            throw DPVideoExportError.transactionPathExists(stagingDirectory.path)
        }

        do {
            try cancellation.checkCancellation()
            try fileSystem.createDirectory(stagingDirectory)
            try fileSystem.createDirectory(stagingDirectory.appendingPathComponent("thumbnails", isDirectory: true))

            let files = Self.fileReferences(
                captionLanguages: normalized.captions.map(\.language),
                thumbnailCount: normalized.thumbnailTimestamps.count
            )
            let videoURL = try PackagePathPolicy.resolvedURL(for: files.video, below: stagingDirectory)
            let videoByteCount = try fileSystem.copyFileStreaming(
                from: request.videoSourceURL,
                to: videoURL,
                maximumBytes: limits.maximumSingleFileBytes,
                chunkSize: copyChunkSize,
                cancellation: cancellation
            )
            guard videoByteCount > 0 else { throw DPVideoExportError.emptyVideo }

            try writeJSON(
                PortableTranscriptDocument(normalized.transcript),
                path: files.transcript,
                below: stagingDirectory
            )
            try writeJSON(
                PortableChapterDocument(normalized.chapters),
                path: files.chapters,
                below: stagingDirectory
            )
            for caption in normalized.captions {
                try cancellation.checkCancellation()
                let path = try requiredCaptionPath(caption.language, files: files)
                let content = try WebVTTWriter.captions(from: caption.document.segments)
                try writeText(content, path: path, below: stagingDirectory)
            }
            let chaptersVTT = try WebVTTWriter.chapters(from: normalized.chapters.chapters)
            try writeText(chaptersVTT, path: files.chaptersVTT, below: stagingDirectory)

            try await writeThumbnail(
                videoURL: videoURL,
                timestampMs: request.posterTimestampMs,
                path: files.poster,
                below: stagingDirectory,
                generator: thumbnailGenerator,
                limits: limits,
                cancellation: cancellation
            )
            for (index, timestamp) in normalized.thumbnailTimestamps.enumerated() {
                try await writeThumbnail(
                    videoURL: videoURL,
                    timestampMs: timestamp,
                    path: files.thumbnails[index],
                    below: stagingDirectory,
                    generator: thumbnailGenerator,
                    limits: limits,
                    cancellation: cancellation
                )
            }

            let metadata = request.metadata
            let manifest = DPVideoManifest(
                videoID: metadata.videoID,
                revision: metadata.revision,
                title: metadata.title.trimmingCharacters(in: .whitespacesAndNewlines),
                description: metadata.description,
                language: normalized.primaryLanguage,
                durationMs: metadata.durationMs,
                exportedAt: metadata.exportedAt,
                appVersion: metadata.appVersion,
                appBuild: metadata.appBuild,
                sourceCommit: metadata.sourceCommit,
                files: files
            )
            try writeJSON(manifest, path: Self.manifestPath, below: stagingDirectory)
            try cancellation.checkCancellation()
            let checksumPaths = [Self.manifestPath] + files.allPaths
            let checksums = try DPVideoPackageValidator.checksums(
                for: checksumPaths,
                below: stagingDirectory
            )
            try writeJSON(checksums, path: Self.checksumsPath, below: stagingDirectory)
            try cancellation.checkCancellation()
            let validated = try DPVideoPackageValidator.validate(
                directory: stagingDirectory,
                limits: limits
            )
            return DPVideoStagedPackage(directoryURL: stagingDirectory, manifest: validated)
        } catch {
            try? removeIfPresent(stagingDirectory)
            throw error
        }
    }

    public func buildArchive(
        request: DPVideoExportRequest,
        outputURL: URL,
        thumbnailGenerator: any DPVideoThumbnailGenerating,
        archiveWriter: any ZIPArchiveWriting,
        packageLimits: DPVideoPackageLimits = DPVideoPackageLimits(),
        archiveLimits: ZIPArchiveLimits = ZIPArchiveLimits(),
        cancellation: any ExportCancellationChecking = TaskExportCancellationChecker()
    ) async throws -> DPVideoArchiveBuildResult {
        let outputURL = outputURL.standardizedFileURL
        guard outputURL.pathExtension.lowercased() == "dpvideo" else {
            throw DPVideoExportError.invalidOutputExtension(outputURL.pathExtension)
        }
        let outputDirectory = outputURL.deletingLastPathComponent()
        let outputValues = try outputDirectory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard outputValues.isDirectory == true, outputValues.isSymbolicLink != true else {
            throw DPVideoExportError.invalidOutputDirectory(outputDirectory.path)
        }
        guard !fileSystem.itemExists(outputURL) else {
            throw DPVideoExportError.destinationExists(outputURL.path)
        }
        let stagingURL = outputDirectory.appendingPathComponent(
            ".\(outputURL.lastPathComponent).staging",
            isDirectory: true
        )
        let partialURL = outputDirectory.appendingPathComponent(
            ".\(outputURL.lastPathComponent).partial",
            isDirectory: false
        )
        for transactionURL in [stagingURL, partialURL] where fileSystem.itemExists(transactionURL) {
            throw DPVideoExportError.transactionPathExists(transactionURL.path)
        }

        do {
            let staged = try await stage(
                request: request,
                at: stagingURL,
                thumbnailGenerator: thumbnailGenerator,
                limits: packageLimits,
                cancellation: cancellation
            )
            let archivePlan = try ZIPArchivePlanner.makePlan(
                directory: staged.directoryURL,
                limits: archiveLimits
            )
            try cancellation.checkCancellation()
            try await archiveWriter.writeArchive(
                from: staged.directoryURL,
                to: partialURL,
                plan: archivePlan,
                cancellation: cancellation
            )
            try cancellation.checkCancellation()
            guard fileSystem.itemExists(partialURL) else {
                throw ZIPArchiveError.writerDidNotCreateArchive
            }
            let archiveByteCount = try fileSystem.regularFileSize(partialURL)
            guard archiveByteCount > 0 else {
                throw ZIPArchiveError.writerDidNotCreateArchive
            }
            guard archiveByteCount <= archiveLimits.maximumArchiveBytes else {
                throw ZIPArchiveError.archiveSizeLimitExceeded(archiveByteCount)
            }
            try fileSystem.removeItem(staged.directoryURL)
            try fileSystem.moveItem(at: partialURL, to: outputURL)
            return DPVideoArchiveBuildResult(
                outputURL: outputURL,
                manifest: staged.manifest,
                archiveByteCount: archiveByteCount,
                entryCount: archivePlan.entries.count
            )
        } catch {
            try? removeIfPresent(stagingURL)
            try? removeIfPresent(partialURL)
            throw error
        }
    }

    public func rollback(_ stagedPackage: DPVideoStagedPackage) throws {
        try removeIfPresent(stagedPackage.directoryURL)
    }

    private func writeThumbnail(
        videoURL: URL,
        timestampMs: Int64,
        path: String,
        below directory: URL,
        generator: any DPVideoThumbnailGenerating,
        limits: DPVideoPackageLimits,
        cancellation: any ExportCancellationChecking
    ) async throws {
        try cancellation.checkCancellation()
        let destinationURL = try PackagePathPolicy.resolvedURL(for: path, below: directory)
        try await generator.writeJPEGThumbnail(
            videoURL: videoURL,
            timestampMs: timestampMs,
            destinationURL: destinationURL,
            cancellation: cancellation
        )
        try cancellation.checkCancellation()
        let size = try fileSystem.regularFileSize(destinationURL)
        guard size > 0 else { throw DPVideoExportError.emptyGeneratedThumbnail(path) }
        guard size <= limits.maximumSingleFileBytes else {
            throw StreamingExportFileSystemError.fileTooLarge(destinationURL.path, size)
        }
    }

    private func writeText(_ text: String, path: String, below directory: URL) throws {
        guard let data = text.data(using: .utf8) else {
            throw DPVideoExportError.invalidTimedContent(path)
        }
        let url = try PackagePathPolicy.resolvedURL(for: path, below: directory)
        try fileSystem.writeDataAtomically(data, to: url)
    }

    private func writeJSON<T: Encodable>(_ value: T, path: String, below directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        let url = try PackagePathPolicy.resolvedURL(for: path, below: directory)
        try fileSystem.writeDataAtomically(data, to: url)
    }

    private func requiredCaptionPath(
        _ language: String,
        files: DPVideoFileReferences
    ) throws -> String {
        guard let path = files.captionsByLanguage[language] else {
            throw DPVideoExportError.primaryCaptionMissing(language)
        }
        return path
    }

    private func removeIfPresent(_ url: URL) throws {
        if fileSystem.itemExists(url) {
            try fileSystem.removeItem(url)
        }
    }

    private static func fileReferences(
        captionLanguages: [String],
        thumbnailCount: Int
    ) -> DPVideoFileReferences {
        let captions = Dictionary(uniqueKeysWithValues: captionLanguages.map {
            ($0, "captions.\($0).vtt")
        })
        let thumbnails = (0..<thumbnailCount).map {
            String(format: "thumbnails/%04d.jpg", $0 + 1)
        }
        return DPVideoFileReferences(
            video: videoPath,
            transcript: transcriptPath,
            chapters: chaptersPath,
            captionsByLanguage: captions,
            chaptersVTT: chaptersVTTPath,
            poster: posterPath,
            thumbnails: thumbnails
        )
    }

    private static func validateAndNormalize(
        _ request: DPVideoExportRequest
    ) throws -> NormalizedRequest {
        let metadata = request.metadata
        guard metadata.revision > 0,
              metadata.durationMs > 0,
              !metadata.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              validProvenanceValue(metadata.appVersion),
              validProvenanceValue(metadata.appBuild),
              validProvenanceValue(metadata.sourceCommit)
        else {
            throw DPVideoExportError.invalidMetadata("required-fields")
        }
        guard request.videoFormat == .mp4H264AAC else {
            throw DPVideoExportError.portablePackageRequiresMP4H264AAC
        }
        guard request.transcript.schemaVersion == 1 else {
            throw DPVideoExportError.invalidDocumentSchema("transcript", request.transcript.schemaVersion)
        }
        guard request.chapters.schemaVersion == 1 else {
            throw DPVideoExportError.invalidDocumentSchema("chapters", request.chapters.schemaVersion)
        }

        let primaryLanguage = try canonicalLanguageTag(metadata.language)
        var canonicalCaptions: [String: TranscriptDocument] = [:]
        for (language, document) in request.captionsByLanguage {
            guard document.schemaVersion == 1 else {
                throw DPVideoExportError.invalidDocumentSchema("caption:\(language)", document.schemaVersion)
            }
            let canonical = try canonicalLanguageTag(language)
            guard canonicalCaptions[canonical] == nil else {
                throw DPVideoExportError.duplicateLanguageTag(canonical)
            }
            canonicalCaptions[canonical] = try normalizedTranscript(
                document,
                durationMs: metadata.durationMs,
                label: "caption:\(canonical)"
            )
        }
        guard canonicalCaptions[primaryLanguage] != nil else {
            throw DPVideoExportError.primaryCaptionMissing(primaryLanguage)
        }
        guard !request.thumbnailTimestampsMs.isEmpty else {
            throw DPVideoExportError.thumbnailsRequired
        }
        let thumbnailTimestamps = request.thumbnailTimestampsMs.sorted()
        for (index, timestamp) in thumbnailTimestamps.enumerated() {
            guard timestamp >= 0, timestamp < metadata.durationMs else {
                throw DPVideoExportError.thumbnailTimestampOutsideDuration(timestamp)
            }
            if index > 0, timestamp == thumbnailTimestamps[index - 1] {
                throw DPVideoExportError.duplicateThumbnailTimestamp(timestamp)
            }
        }
        guard request.posterTimestampMs >= 0, request.posterTimestampMs < metadata.durationMs else {
            throw DPVideoExportError.thumbnailTimestampOutsideDuration(request.posterTimestampMs)
        }

        let transcript = try normalizedTranscript(
            request.transcript,
            durationMs: metadata.durationMs,
            label: "transcript"
        )
        let chapters = try normalizedChapters(request.chapters, durationMs: metadata.durationMs)
        let captions = canonicalCaptions.keys.sorted().map {
            Caption(language: $0, document: canonicalCaptions[$0]!)
        }
        return NormalizedRequest(
            primaryLanguage: primaryLanguage,
            transcript: transcript,
            chapters: chapters,
            captions: captions,
            thumbnailTimestamps: thumbnailTimestamps
        )
    }

    private static func validProvenanceValue(_ value: String) -> Bool {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value == normalized && !normalized.isEmpty && normalized.count <= 64
    }

    private static func canonicalLanguageTag(_ value: String) throws -> String {
        let canonical = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let components = canonical.split(separator: "-", omittingEmptySubsequences: false)
        guard !components.isEmpty,
              components.allSatisfy({ component in
                  !component.isEmpty && component.unicodeScalars.allSatisfy { scalar in
                      (97...122).contains(scalar.value) || (48...57).contains(scalar.value)
                  }
              })
        else {
            throw DPVideoExportError.invalidLanguageTag(value)
        }
        return canonical
    }

    private static func normalizedTranscript(
        _ document: TranscriptDocument,
        durationMs: Int64,
        label: String
    ) throws -> TranscriptDocument {
        let segments = document.segments.sorted {
            ($0.startMs, $0.endMs, $0.id.uuidString) < ($1.startMs, $1.endMs, $1.id.uuidString)
        }
        for segment in segments {
            guard segment.startMs >= 0,
                  segment.endMs > segment.startMs,
                  segment.endMs <= durationMs,
                  !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw DPVideoExportError.invalidTimedContent(label)
            }
        }
        _ = try WebVTTWriter.captions(from: segments)
        return TranscriptDocument(
            schemaVersion: document.schemaVersion,
            provenance: document.provenance,
            segments: segments
        )
    }

    private static func normalizedChapters(
        _ document: ChapterDocument,
        durationMs: Int64
    ) throws -> ChapterDocument {
        let chapters = document.chapters.sorted {
            ($0.startMs, $0.endMs, $0.id.uuidString) < ($1.startMs, $1.endMs, $1.id.uuidString)
        }
        for chapter in chapters {
            guard chapter.startMs >= 0,
                  chapter.endMs > chapter.startMs,
                  chapter.endMs <= durationMs,
                  !chapter.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw DPVideoExportError.invalidTimedContent("chapters")
            }
        }
        _ = try WebVTTWriter.chapters(from: chapters)
        return ChapterDocument(
            schemaVersion: document.schemaVersion,
            provenance: document.provenance,
            chapters: chapters
        )
    }

    private struct Caption {
        let language: String
        let document: TranscriptDocument
    }

    /// Strict Hub wire model. Local source references and AI provenance remain
    /// in the editable project and are intentionally not published.
    private struct PortableTranscriptDocument: Encodable {
        let schemaVersion: Int
        let segments: [PortableTranscriptSegment]

        init(_ document: TranscriptDocument) {
            schemaVersion = document.schemaVersion
            segments = document.segments.map(PortableTranscriptSegment.init)
        }
    }

    private struct PortableTranscriptSegment: Encodable {
        let id: UUID
        let startMs: Int64
        let endMs: Int64
        let text: String
        let speaker: String?
        let confidence: Double?

        init(_ segment: TranscriptSegment) {
            id = segment.id
            startMs = segment.startMs
            endMs = segment.endMs
            text = segment.text
            speaker = segment.speaker
            confidence = segment.confidence
        }
    }

    private struct PortableChapterDocument: Encodable {
        let schemaVersion: Int
        let chapters: [ChapterMarker]

        init(_ document: ChapterDocument) {
            schemaVersion = document.schemaVersion
            chapters = document.chapters
        }
    }

    private struct NormalizedRequest {
        let primaryLanguage: String
        let transcript: TranscriptDocument
        let chapters: ChapterDocument
        let captions: [Caption]
        let thumbnailTimestamps: [Int64]
    }
}
