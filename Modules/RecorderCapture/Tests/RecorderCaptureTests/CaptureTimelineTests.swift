import CoreMedia
import XCTest
@testable import RecorderCapture

final class CaptureTimelineTests: XCTestCase {
    func testAllStreamsUseOneCommonMonotonicTimebase() async throws {
        let mapper = CaptureTimelineMapper()
        try await mapper.start(at: timestamp(seconds: 10))

        for stream in CaptureStreamKind.allCases {
            let mapped = try await mapper.map(timestamp(seconds: 10.5), stream: stream)
            XCTAssertEqual(mapped.sourceOffsetNanoseconds, 500_000_000)
            XCTAssertEqual(mapped.sourceOffsetMilliseconds, 500)
            XCTAssertEqual(mapped.projectNanoseconds, 500_000_000)
            XCTAssertEqual(mapped.projectMilliseconds, 500)
        }
    }

    func testPauseResumeCreatesContiguousProjectSegmentsWithoutSourceGap() async throws {
        let mapper = CaptureTimelineMapper()
        try await mapper.start(at: timestamp(seconds: 10))
        _ = try await mapper.map(timestamp(seconds: 11), stream: .screen)
        try await mapper.pause(at: timestamp(seconds: 12))
        try await mapper.resume(at: timestamp(seconds: 15))

        let mapped = try await mapper.map(timestamp(seconds: 16), stream: .screen)
        try await mapper.stop(at: timestamp(seconds: 17))
        let segments = await mapper.snapshot()

        XCTAssertEqual(mapped.projectMilliseconds, 3_000)
        XCTAssertEqual(mapped.sourceOffsetMilliseconds, 1_000)
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments[0].projectStartNanoseconds, 0)
        XCTAssertEqual(segments[0].projectEndNanoseconds, 2_000_000_000)
        XCTAssertEqual(segments[1].projectStartNanoseconds, 2_000_000_000)
        XCTAssertEqual(segments[1].projectEndNanoseconds, 4_000_000_000)
        XCTAssertEqual(segments[0].projectRange?.durationMs, 2_000)
        XCTAssertEqual(segments[1].projectRange?.durationMs, 2_000)
    }

    func testSamplesAreRejectedWhilePaused() async throws {
        let mapper = CaptureTimelineMapper()
        try await mapper.start(at: timestamp(seconds: 1))
        try await mapper.pause(at: timestamp(seconds: 2))

        do {
            _ = try await mapper.map(timestamp(seconds: 3), stream: .screen)
            XCTFail("Expected paused-state rejection")
        } catch {
            XCTAssertEqual(
                error as? CaptureTimelineError,
                .invalidTransition(from: .paused, operation: "map")
            )
        }
    }

    func testFinalizedScreenDurationRemovesShutdownLatencyBeforeResume() async throws {
        let mapper = CaptureTimelineMapper()
        let firstID = UUID()
        try await mapper.start(id: firstID, at: timestamp(seconds: 10))
        _ = try await mapper.map(timestamp(seconds: 11), stream: .screen)
        try await mapper.pause(at: timestamp(seconds: 12))

        let corrected = try await mapper.commitFinalizedDuration(
            segmentID: firstID,
            durationMs: 1_050
        )
        let resumed = try await mapper.resume(at: timestamp(seconds: 20))

        XCTAssertEqual(corrected.projectRange?.durationMs, 1_050)
        XCTAssertEqual(resumed.projectStartNanoseconds, 1_050_000_000)
    }

    func testNonMonotonicSamplesFailPerStreamWithoutCrossStreamFalsePositive() async throws {
        let mapper = CaptureTimelineMapper()
        try await mapper.start(at: timestamp(seconds: 5))
        _ = try await mapper.map(timestamp(seconds: 7), stream: .screen)
        _ = try await mapper.map(timestamp(seconds: 6), stream: .microphone)

        do {
            _ = try await mapper.map(timestamp(seconds: 6.5), stream: .screen)
            XCTFail("Expected monotonicity failure")
        } catch {
            XCTAssertEqual(
                error as? CaptureTimelineError,
                .nonMonotonicSample(
                    stream: .screen,
                    previous: 7_000_000_000,
                    candidate: 6_500_000_000
                )
            )
        }
    }

    func testPauseCannotCloseBeforeLatestMappedSample() async throws {
        let mapper = CaptureTimelineMapper()
        try await mapper.start(at: timestamp(seconds: 10))
        _ = try await mapper.map(timestamp(seconds: 12), stream: .screen)

        do {
            try await mapper.pause(at: timestamp(seconds: 11))
            XCTFail("Expected boundary monotonicity failure")
        } catch {
            XCTAssertEqual(
                error as? CaptureTimelineError,
                .nonMonotonicBoundary(previous: 12_000_000_000, candidate: 11_000_000_000)
            )
        }
        let state = await mapper.currentState()
        XCTAssertEqual(state, .recording)
    }

    func testInvalidStateTransitionsFailClosed() async throws {
        let mapper = CaptureTimelineMapper()
        do {
            try await mapper.pause(at: timestamp(seconds: 1))
            XCTFail("Expected transition failure")
        } catch {
            XCTAssertEqual(
                error as? CaptureTimelineError,
                .invalidTransition(from: .idle, operation: "pause")
            )
        }
    }

    func testCMTimeConversionUsesNanosecondScaleAndRejectsInvalidTime() throws {
        let timestamp = try CaptureMonotonicTimestamp(CMTime(value: 3, timescale: 2))
        XCTAssertEqual(timestamp.nanoseconds, 1_500_000_000)
        XCTAssertThrowsError(try CaptureMonotonicTimestamp(.invalid)) { error in
            XCTAssertEqual(error as? CaptureTimelineError, .invalidMediaTime)
        }
    }

    private func timestamp(seconds: Double) throws -> CaptureMonotonicTimestamp {
        try CaptureMonotonicTimestamp(nanoseconds: Int64((seconds * 1_000_000_000).rounded()))
    }
}
