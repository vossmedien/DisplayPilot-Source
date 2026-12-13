import Foundation
import XCTest
@testable import RecorderCapture

final class CaptureRecoveryCoordinatorTests: XCTestCase {
    func testPrepareWritesLoadableVersionedManifestAtomically() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let coordinator = CaptureRecoveryCoordinator(rootURL: root)
        let captureID = UUID()

        try await coordinator.prepare(
            captureID: captureID,
            configuration: configuration,
            now: Date(timeIntervalSince1970: 100)
        )

        let reloaded = CaptureRecoveryCoordinator(rootURL: root)
        let manifest = try await reloaded.load()
        XCTAssertEqual(manifest.schemaVersion, 2)
        XCTAssertEqual(manifest.captureID, captureID)
        XCTAssertEqual(manifest.configuration, configuration)
        XCTAssertEqual(manifest.state, .recording)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: root.appendingPathComponent(CaptureRecoveryCoordinator.manifestFileName).path
        ))
    }

    func testSchemaOneManifestMigratesWithoutInventingTimelinePlacement() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let legacy = CaptureRecoveryManifest(
            schemaVersion: 1,
            captureID: UUID(),
            configuration: configuration,
            state: .interrupted,
            createdAt: Date(timeIntervalSince1970: 100),
            updatedAt: Date(timeIntervalSince1970: 101)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(legacy).write(
            to: root.appendingPathComponent(CaptureRecoveryCoordinator.manifestFileName),
            options: .atomic
        )

        let migrated = try await CaptureRecoveryCoordinator(rootURL: root).load()

        XCTAssertEqual(migrated.schemaVersion, CaptureRecoveryManifest.currentSchemaVersion)
        XCTAssertTrue(migrated.segments.isEmpty)
    }

    func testFinalizePromotesCompleteSegmentDirectoryAndRecordsSizes() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let coordinator = CaptureRecoveryCoordinator(rootURL: root)
        try await coordinator.prepare(captureID: UUID(), configuration: configuration)
        let workspace = try await coordinator.beginSegment(index: 0, timelineSegmentID: UUID())
        try Data(repeating: 0xA5, count: 128).write(to: workspace.artifactURL(for: .screenVideo))
        try Data(repeating: 0x5A, count: 32).write(to: workspace.artifactURL(for: .microphoneAudio))

        try await coordinator.finalizeSegment(
            id: workspace.segmentID,
            roles: [.screenVideo, .microphoneAudio],
            projectStartMs: 0,
            durationMs: 1_250
        )

        let manifest = try await coordinator.snapshot()
        let segment = try XCTUnwrap(manifest.segments.first)
        XCTAssertEqual(segment.state, .finalized)
        XCTAssertEqual(segment.projectStartMs, 0)
        XCTAssertEqual(segment.durationMs, 1_250)
        XCTAssertEqual(segment.artifacts.map(\.byteCount).sorted(), [32, 128])
        XCTAssertFalse(FileManager.default.fileExists(atPath: workspace.stagingDirectory.path))
        for artifact in segment.artifacts {
            XCTAssertTrue(FileManager.default.fileExists(
                atPath: root.appendingPathComponent(artifact.relativePath).path
            ))
        }
    }

    func testMissingAndEmptyArtifactsFailBeforePromotion() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let coordinator = CaptureRecoveryCoordinator(rootURL: root)
        try await coordinator.prepare(captureID: UUID(), configuration: configuration)
        let workspace = try await coordinator.beginSegment(index: 0, timelineSegmentID: UUID())

        do {
            try await coordinator.finalizeSegment(
                id: workspace.segmentID,
                roles: [.screenVideo],
                projectStartMs: 0,
                durationMs: 1_000
            )
            XCTFail("Expected missing artifact")
        } catch {
            XCTAssertEqual(error as? CaptureRecoveryError, .missingArtifact(.screenVideo))
        }
        try Data().write(to: workspace.artifactURL(for: .screenVideo))
        do {
            try await coordinator.finalizeSegment(
                id: workspace.segmentID,
                roles: [.screenVideo],
                projectStartMs: 0,
                durationMs: 1_000
            )
            XCTFail("Expected empty artifact")
        } catch {
            XCTAssertEqual(error as? CaptureRecoveryError, .emptyArtifact(.screenVideo))
        }
        let manifest = try await coordinator.snapshot()
        XCTAssertEqual(manifest.segments.first?.state, .writing)
    }

    func testInterruptedPartialSegmentIsDiscoverableWithoutLoadingMedia() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let coordinator = CaptureRecoveryCoordinator(rootURL: root)
        try await coordinator.prepare(captureID: UUID(), configuration: configuration)
        let workspace = try await coordinator.beginSegment(index: 0, timelineSegmentID: UUID())
        try Data(repeating: 1, count: 64).write(to: workspace.artifactURL(for: .screenVideo))
        try Data(repeating: 2, count: 16).write(to: workspace.artifactURL(for: .cursorEvents))

        try await coordinator.markInterrupted(code: "disk full: /private/customer/file", now: Date())
        let candidates = try await coordinator.recoverableSegments()
        let manifest = try await coordinator.snapshot()

        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates[0].index, 0)
        XCTAssertEqual(candidates[0].presentRoles, [.screenVideo, .cursorEvents])
        XCTAssertEqual(candidates[0].totalByteCount, 80)
        XCTAssertEqual(manifest.state, .interrupted)
        XCTAssertEqual(manifest.interruptionCode, "disk-full---private-customer-file")
        XCTAssertFalse(manifest.interruptionCode?.contains("/") == true)
    }

    func testCaptureCannotStopWithUnfinishedSegment() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let coordinator = CaptureRecoveryCoordinator(rootURL: root)
        try await coordinator.prepare(captureID: UUID(), configuration: configuration)
        _ = try await coordinator.beginSegment(index: 0, timelineSegmentID: UUID())

        do {
            try await coordinator.markStopped()
            XCTFail("Expected unfinished-segment gate")
        } catch {
            XCTAssertEqual(error as? CaptureRecoveryError, .unfinishedSegments)
        }
    }

    func testCrashAfterAtomicDirectoryMoveReconcilesPromotion() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let failingFileSystem = FailFinalManifestWriteFileSystem()
        let coordinator = CaptureRecoveryCoordinator(rootURL: root, fileSystem: failingFileSystem)
        try await coordinator.prepare(captureID: UUID(), configuration: configuration)
        let workspace = try await coordinator.beginSegment(index: 0, timelineSegmentID: UUID())
        try Data(repeating: 7, count: 64).write(to: workspace.artifactURL(for: .screenVideo))

        do {
            try await coordinator.finalizeSegment(
                id: workspace.segmentID,
                roles: [.screenVideo],
                projectStartMs: 0,
                durationMs: 1_000
            )
            XCTFail("Expected simulated post-move manifest failure")
        } catch {
            XCTAssertEqual(error as? CaptureRecoveryError, .fileOperationFailed("write-manifest"))
        }

        let relaunched = CaptureRecoveryCoordinator(rootURL: root)
        let loaded = try await relaunched.load()
        XCTAssertEqual(loaded.segments.first?.state, .promoting)
        let reconciled = try await relaunched.reconcilePromotions()
        XCTAssertEqual(reconciled.segments.first?.state, .finalized)
    }

    func testPauseResumeStateTransitionsArePersisted() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let coordinator = CaptureRecoveryCoordinator(rootURL: root)
        try await coordinator.prepare(captureID: UUID(), configuration: configuration)
        try await coordinator.markPaused()
        let pausedManifest = try await coordinator.snapshot()
        XCTAssertEqual(pausedManifest.state, .paused)
        try await coordinator.markRecording()
        let recordingManifest = try await coordinator.snapshot()
        XCTAssertEqual(recordingManifest.state, .recording)
    }

    private var configuration: CaptureConfiguration {
        CaptureConfiguration(
            source: .display(displayID: 1),
            capturesSystemAudio: true,
            microphone: .device(id: "mic-1")
        )
    }

    private func makeTemporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-capture-tests-\(UUID().uuidString)", isDirectory: true)
    }
}

private final class FailFinalManifestWriteFileSystem: CaptureRecoveryFileSystem, @unchecked Sendable {
    private let local = LocalCaptureRecoveryFileSystem()
    private let lock = NSLock()
    private var didMove = false
    private var didFail = false

    func createDirectory(_ url: URL) throws { try local.createDirectory(url) }
    func itemExists(_ url: URL) -> Bool { local.itemExists(url) }
    func regularFileSize(_ url: URL) throws -> Int64 { try local.regularFileSize(url) }

    func moveItem(at sourceURL: URL, to destinationURL: URL) throws {
        try local.moveItem(at: sourceURL, to: destinationURL)
        lock.withLock { didMove = true }
    }

    func readData(from url: URL) throws -> Data { try local.readData(from: url) }

    func writeDataAtomically(_ data: Data, to url: URL) throws {
        let mustFail = lock.withLock { () -> Bool in
            guard didMove, !didFail else { return false }
            didFail = true
            return true
        }
        if mustFail { throw CocoaError(.fileWriteUnknown) }
        try local.writeDataAtomically(data, to: url)
    }
}
