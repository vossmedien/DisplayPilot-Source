import Foundation
import RecorderCore
import XCTest
@testable import RecorderExport

final class DPVideoPackageBuilderTests: XCTestCase {
    func testCompletePackageHasDeterministicLayoutWebVTTAndChecksumCoverage() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let builder = DPVideoPackageBuilder(copyChunkSize: 127)
        let archiveWriter = InspectingZIPWriter()
        let firstOutput = fixture.outputDirectory.appendingPathComponent("first.dpvideo")
        let secondOutput = fixture.outputDirectory.appendingPathComponent("second.dpvideo")

        let first = try await builder.buildArchive(
            request: fixture.request,
            outputURL: firstOutput,
            thumbnailGenerator: DeterministicThumbnailGenerator(),
            archiveWriter: archiveWriter
        )
        let second = try await builder.buildArchive(
            request: fixture.request,
            outputURL: secondOutput,
            thumbnailGenerator: DeterministicThumbnailGenerator(),
            archiveWriter: archiveWriter
        )
        let snapshots = await archiveWriter.snapshots()

        XCTAssertEqual(snapshots.count, 2)
        XCTAssertEqual(first.manifest, second.manifest)
        XCTAssertEqual(first.entryCount, 11)
        XCTAssertEqual(second.entryCount, 11)
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstOutput.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondOutput.path))
        XCTAssertEqual(snapshots[0].manifest, first.manifest)
        XCTAssertEqual(snapshots[0].checksums, snapshots[1].checksums)
        XCTAssertEqual(
            Set(snapshots[0].checksums.files.keys),
            Set([DPVideoPackageBuilder.manifestPath] + first.manifest.files.allPaths)
        )
        XCTAssertEqual(
            snapshots[0].plan.entries.map(\.relativePath),
            snapshots[0].plan.entries.map(\.relativePath).sorted()
        )
        XCTAssertEqual(
            snapshots[0].plan.entries.map(\.relativePath),
            snapshots[1].plan.entries.map(\.relativePath)
        )
        XCTAssertEqual(
            snapshots[0].plan.entries.map(\.uncompressedByteCount),
            snapshots[1].plan.entries.map(\.uncompressedByteCount)
        )
        XCTAssertEqual(snapshots[0].manifestKeys, [
            "appBuild", "appVersion", "description", "durationMs", "exportedAt", "files",
            "language", "revision", "schemaVersion", "sourceCommit", "title", "videoID"
        ])
        XCTAssertEqual(snapshots[0].manifestFileKeys, [
            "captions", "chapters", "chaptersVTT", "poster", "thumbnails", "transcript", "video"
        ])
        XCTAssertEqual(snapshots[0].transcriptDocumentKeys, ["schemaVersion", "segments"])
        XCTAssertEqual(snapshots[0].transcriptSegmentKeys, ["endMs", "id", "startMs", "text"])
        XCTAssertEqual(snapshots[0].chapterDocumentKeys, ["chapters", "schemaVersion"])
        XCTAssertEqual(first.manifest.files.captionsByLanguage, [
            "de": "captions.de.vtt",
            "en": "captions.en.vtt"
        ])
        XCTAssertTrue(snapshots[0].captionsDE.contains("00:00:00.000 --> 00:00:02.000"))
        XCTAssertTrue(snapshots[0].chaptersVTT.hasPrefix("WEBVTT\n\n"))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.outputDirectory.appendingPathComponent(".first.dpvideo.staging").path
        ))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.outputDirectory.appendingPathComponent(".first.dpvideo.partial").path
        ))
    }

    func testArchiveCancellationRollsBackStagingPartialAndDestination() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let builder = DPVideoPackageBuilder(copyChunkSize: 64)
        let output = fixture.outputDirectory.appendingPathComponent("cancel.dpvideo")

        do {
            _ = try await builder.buildArchive(
                request: fixture.request,
                outputURL: output,
                thumbnailGenerator: DeterministicThumbnailGenerator(),
                archiveWriter: CancellingZIPWriter()
            )
            XCTFail("Expected archive cancellation")
        } catch is CancellationError {
            // Expected.
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.outputDirectory.appendingPathComponent(".cancel.dpvideo.staging").path
        ))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.outputDirectory.appendingPathComponent(".cancel.dpvideo.partial").path
        ))
    }

    func testPortablePackageRejectsMOVAndUnsafeLanguageTagsBeforeStaging() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let builder = DPVideoPackageBuilder()
        let staging = fixture.outputDirectory.appendingPathComponent("invalid.staging")
        let movRequest = DPVideoExportRequest(
            metadata: fixture.request.metadata,
            videoSourceURL: fixture.request.videoSourceURL,
            videoFormat: .movHEVCAAC,
            transcript: fixture.request.transcript,
            chapters: fixture.request.chapters,
            captionsByLanguage: fixture.request.captionsByLanguage,
            thumbnailTimestampsMs: fixture.request.thumbnailTimestampsMs
        )

        do {
            _ = try await builder.stage(
                request: movRequest,
                at: staging,
                thumbnailGenerator: DeterministicThumbnailGenerator()
            )
            XCTFail("Expected portable-format rejection")
        } catch {
            XCTAssertEqual(error as? DPVideoExportError, .portablePackageRequiresMP4H264AAC)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))

        let unsafeMetadata = DPVideoExportMetadata(
            videoID: fixture.request.metadata.videoID,
            revision: 1,
            title: "Demo",
            description: "",
            language: "../../de",
            durationMs: fixture.request.metadata.durationMs,
            exportedAt: fixture.request.metadata.exportedAt,
            appVersion: "1.0",
            appBuild: "1",
            sourceCommit: "abc123"
        )
        let unsafeRequest = DPVideoExportRequest(
            metadata: unsafeMetadata,
            videoSourceURL: fixture.request.videoSourceURL,
            transcript: fixture.request.transcript,
            chapters: fixture.request.chapters,
            captionsByLanguage: fixture.request.captionsByLanguage,
            thumbnailTimestampsMs: fixture.request.thumbnailTimestampsMs
        )
        do {
            _ = try await builder.stage(
                request: unsafeRequest,
                at: staging,
                thumbnailGenerator: DeterministicThumbnailGenerator()
            )
            XCTFail("Expected unsafe language rejection")
        } catch {
            XCTAssertEqual(error as? DPVideoExportError, .invalidLanguageTag("../../de"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
    }

    func testEmptyVideoFailsClosedAndRollsBackStaging() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        try Data().write(to: fixture.request.videoSourceURL)
        let builder = DPVideoPackageBuilder(copyChunkSize: 64)
        let staging = fixture.outputDirectory.appendingPathComponent("empty.staging")

        do {
            _ = try await builder.stage(
                request: fixture.request,
                at: staging,
                thumbnailGenerator: DeterministicThumbnailGenerator()
            )
            XCTFail("Expected empty-video rejection")
        } catch {
            XCTAssertEqual(error as? DPVideoExportError, .emptyVideo)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
    }

    private func makeFixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-export-package-\(UUID().uuidString)", isDirectory: true)
        let sources = root.appendingPathComponent("sources", isDirectory: true)
        let output = root.appendingPathComponent("output", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let video = sources.appendingPathComponent("rendered.mp4")
        try Data(repeating: 0xA5, count: 4_097).write(to: video)

        let transcript = TranscriptDocument(
            provenance: AnalysisProvenance(
                provider: "synthetic-local",
                model: "fixture",
                promptVersion: "fixture-v1",
                schemaVersion: 1,
                language: "de",
                processedRange: try MillisecondRange(startMs: 0, endMs: 4_000)
            ),
            segments: [
            TranscriptSegment(
                id: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!,
                startMs: 2_000,
                endMs: 4_000,
                text: "Zweiter Satz"
            ),
            TranscriptSegment(
                id: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!,
                startMs: 0,
                endMs: 2_000,
                text: "Erster Satz",
                sourceReferenceID: "private-source-filename.m4a",
                sourceRange: try MillisecondRange(startMs: 0, endMs: 2_000)
            )
        ])
        let english = TranscriptDocument(segments: [
            TranscriptSegment(
                id: UUID(uuidString: "20000000-0000-0000-0000-000000000003")!,
                startMs: 0,
                endMs: 4_000,
                text: "English caption"
            )
        ])
        let chapters = ChapterDocument(chapters: [
            ChapterMarker(
                id: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!,
                startMs: 0,
                endMs: 10_000,
                title: "Einführung",
                summary: "Start"
            )
        ])
        let metadata = DPVideoExportMetadata(
            videoID: UUID(uuidString: "40000000-0000-0000-0000-000000000001")!,
            revision: 1,
            title: "  Deterministischer Export  ",
            description: "Synthetische Testdaten",
            language: "DE",
            durationMs: 10_000,
            exportedAt: Date(timeIntervalSince1970: 1_800_000_000),
            appVersion: "1.0.0",
            appBuild: "500",
            sourceCommit: String(repeating: "a", count: 40)
        )
        let request = DPVideoExportRequest(
            metadata: metadata,
            videoSourceURL: video,
            transcript: transcript,
            chapters: chapters,
            captionsByLanguage: ["en": english, "de": transcript],
            posterTimestampMs: 0,
            thumbnailTimestampsMs: [7_500, 2_500]
        )
        return Fixture(root: root, outputDirectory: output, request: request)
    }
}

private struct Fixture {
    let root: URL
    let outputDirectory: URL
    let request: DPVideoExportRequest
}

private struct DeterministicThumbnailGenerator: DPVideoThumbnailGenerating {
    func writeJPEGThumbnail(
        videoURL: URL,
        timestampMs: Int64,
        destinationURL: URL,
        cancellation: any ExportCancellationChecking
    ) async throws {
        try cancellation.checkCancellation()
        try Data("jpeg:\(timestampMs)".utf8).write(to: destinationURL)
    }
}

private actor InspectingZIPWriter: ZIPArchiveWriting {
    struct Snapshot: Sendable {
        let manifest: DPVideoManifest
        let checksums: DPVideoChecksums
        let plan: ZIPArchivePlan
        let captionsDE: String
        let chaptersVTT: String
        let manifestKeys: [String]
        let manifestFileKeys: [String]
        let transcriptDocumentKeys: [String]
        let transcriptSegmentKeys: [String]
        let chapterDocumentKeys: [String]
    }

    private var recorded: [Snapshot] = []

    func writeArchive(
        from sourceDirectory: URL,
        to archiveURL: URL,
        plan: ZIPArchivePlan,
        cancellation: any ExportCancellationChecking
    ) async throws {
        try cancellation.checkCancellation()
        let manifest = try DPVideoPackageValidator.validate(directory: sourceDirectory)
        let checksumsData = try Data(contentsOf: sourceDirectory.appendingPathComponent("checksums.json"))
        let checksums = try JSONDecoder().decode(DPVideoChecksums.self, from: checksumsData)
        let manifestObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(
                contentsOf: sourceDirectory.appendingPathComponent("manifest.json")
            )) as? [String: Any]
        )
        let manifestFiles = try XCTUnwrap(manifestObject["files"] as? [String: Any])
        let transcriptObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(
                contentsOf: sourceDirectory.appendingPathComponent("transcript.json")
            )) as? [String: Any]
        )
        let transcriptSegments = try XCTUnwrap(transcriptObject["segments"] as? [[String: Any]])
        let chapterObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(
                contentsOf: sourceDirectory.appendingPathComponent("chapters.json")
            )) as? [String: Any]
        )
        let captions = try String(
            contentsOf: sourceDirectory.appendingPathComponent("captions.de.vtt"),
            encoding: .utf8
        )
        let chapters = try String(
            contentsOf: sourceDirectory.appendingPathComponent("chapters.vtt"),
            encoding: .utf8
        )
        recorded.append(Snapshot(
            manifest: manifest,
            checksums: checksums,
            plan: plan,
            captionsDE: captions,
            chaptersVTT: chapters,
            manifestKeys: manifestObject.keys.sorted(),
            manifestFileKeys: manifestFiles.keys.sorted(),
            transcriptDocumentKeys: transcriptObject.keys.sorted(),
            transcriptSegmentKeys: try XCTUnwrap(transcriptSegments.first).keys.sorted(),
            chapterDocumentKeys: chapterObject.keys.sorted()
        ))
        let archiveMarker = plan.entries.map(\.relativePath).joined(separator: "\n")
        try Data(archiveMarker.utf8).write(to: archiveURL)
    }

    func snapshots() -> [Snapshot] { recorded }
}

private struct CancellingZIPWriter: ZIPArchiveWriting {
    func writeArchive(
        from sourceDirectory: URL,
        to archiveURL: URL,
        plan: ZIPArchivePlan,
        cancellation: any ExportCancellationChecking
    ) async throws {
        try Data("partial".utf8).write(to: archiveURL)
        throw CancellationError()
    }
}
