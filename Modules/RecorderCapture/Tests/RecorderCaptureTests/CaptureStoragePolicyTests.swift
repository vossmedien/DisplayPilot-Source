import Foundation
import XCTest
@testable import RecorderCapture

final class CaptureStoragePolicyTests: XCTestCase {
    func testThresholdMatrixIsDeterministicAtBoundaries() throws {
        let interruptionThreshold = CaptureStoragePolicy.minimumInterruptionThresholdBytes
        let warningThreshold = interruptionThreshold * 2
        let policy = try CaptureStoragePolicy(
            warningThresholdBytes: warningThreshold,
            interruptionThresholdBytes: interruptionThreshold
        )

        XCTAssertEqual(policy.level(availableCapacityBytes: warningThreshold + 1), .healthy)
        XCTAssertEqual(policy.level(availableCapacityBytes: warningThreshold), .warning)
        XCTAssertEqual(policy.level(availableCapacityBytes: interruptionThreshold + 1), .warning)
        XCTAssertEqual(policy.level(availableCapacityBytes: interruptionThreshold), .critical)
        XCTAssertEqual(policy.level(availableCapacityBytes: -1), .critical)
    }

    func testPolicyRejectsUnboundedOrInvertedThresholds() {
        XCTAssertThrowsError(
            try CaptureStoragePolicy(
                warningThresholdBytes: CaptureStoragePolicy.maximumWarningThresholdBytes + 1,
                interruptionThresholdBytes: CaptureStoragePolicy.minimumInterruptionThresholdBytes
            )
        ) { error in
            XCTAssertEqual(error as? CaptureStoragePolicyError, .warningThresholdOutOfBounds)
        }
        XCTAssertThrowsError(
            try CaptureStoragePolicy(
                warningThresholdBytes: CaptureStoragePolicy.minimumInterruptionThresholdBytes * 2,
                interruptionThresholdBytes: CaptureStoragePolicy.minimumInterruptionThresholdBytes * 2
            )
        ) { error in
            XCTAssertEqual(
                error as? CaptureStoragePolicyError,
                .warningThresholdMustExceedInterruptionThreshold
            )
        }
    }

    func testCriticalCapacityRequestsExactlyOneRecoveryPreservingInterruption() async throws {
        let policy = try CaptureStoragePolicy(
            warningThresholdBytes: CaptureStoragePolicy.minimumInterruptionThresholdBytes * 3,
            interruptionThresholdBytes: CaptureStoragePolicy.minimumInterruptionThresholdBytes * 2
        )
        let storageGuard = CaptureStorageGuard(policy: policy)

        let warning = await storageGuard.observe(
            availableCapacityBytes: policy.warningThresholdBytes
        )
        let firstCritical = await storageGuard.observe(
            availableCapacityBytes: policy.interruptionThresholdBytes
        )
        let repeatedCritical = await storageGuard.observe(availableCapacityBytes: 0)

        XCTAssertEqual(warning.level, .warning)
        XCTAssertFalse(warning.shouldInterruptAndPreserveRecovery)
        XCTAssertEqual(firstCritical.level, .critical)
        XCTAssertTrue(firstCritical.shouldInterruptAndPreserveRecovery)
        XCTAssertEqual(repeatedCritical.level, .critical)
        XCTAssertFalse(repeatedCritical.shouldInterruptAndPreserveRecovery)
        let interruptionWasRequested = await storageGuard.interruptionWasRequested()
        XCTAssertTrue(interruptionWasRequested)
    }

    func testLowDiskContractFinalizesCurrentSegmentBeforeMarkingCaptureRecoverable() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-low-disk-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let coordinator = CaptureRecoveryCoordinator(rootURL: root)
        try await coordinator.prepare(
            captureID: UUID(),
            configuration: CaptureConfiguration(source: .display(displayID: 1))
        )
        let workspace = try await coordinator.beginSegment(
            index: 0,
            timelineSegmentID: UUID()
        )
        try Data(repeating: 0xA5, count: 128).write(
            to: workspace.artifactURL(for: .screenVideo)
        )
        let storageGuard = CaptureStorageGuard()

        let decision = await storageGuard.observe(
            availableCapacityBytes: CaptureStoragePolicy.recorderDefault.interruptionThresholdBytes
        )
        XCTAssertTrue(decision.shouldInterruptAndPreserveRecovery)
        try await coordinator.finalizeSegment(
            id: workspace.segmentID,
            roles: [.screenVideo],
            projectStartMs: 0,
            durationMs: 1_000
        )
        try await coordinator.markInterrupted(code: "low-disk-space")

        let manifest = try await coordinator.snapshot()
        XCTAssertEqual(manifest.state, .interrupted)
        XCTAssertEqual(manifest.interruptionCode, "low-disk-space")
        XCTAssertEqual(manifest.segments.first?.state, .finalized)
        let artifact = try XCTUnwrap(manifest.segments.first?.artifacts.first)
        XCTAssertEqual(artifact.byteCount, 128)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: root.appendingPathComponent(artifact.relativePath).path
        ))
    }
}
