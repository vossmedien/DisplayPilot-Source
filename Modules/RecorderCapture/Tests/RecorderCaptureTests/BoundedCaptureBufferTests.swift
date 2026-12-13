import XCTest
@testable import RecorderCapture

final class BoundedCaptureBufferTests: XCTestCase {
    func testRejectNewestNeverExceedsCountOrByteBounds() async throws {
        let buffer = try BoundedCaptureBuffer<Int>(
            maximumCount: 2,
            maximumBytes: 10,
            overflowPolicy: .rejectNewest
        )
        let firstOffer = try await buffer.offer(1, estimatedBytes: 4)
        let secondOffer = try await buffer.offer(2, estimatedBytes: 4)
        let rejectedOffer = try await buffer.offer(3, estimatedBytes: 4)
        let metrics = await buffer.metrics()

        XCTAssertEqual(firstOffer, .enqueued)
        XCTAssertEqual(secondOffer, .enqueued)
        XCTAssertEqual(rejectedOffer, .rejectedFull)
        XCTAssertEqual(metrics.count, 2)
        XCTAssertEqual(metrics.bufferedBytes, 8)
    }

    func testDropOldestPreservesFIFOForRetainedElements() async throws {
        let buffer = try BoundedCaptureBuffer<Int>(
            maximumCount: 2,
            maximumBytes: 8,
            overflowPolicy: .dropOldest
        )
        _ = try await buffer.offer(1, estimatedBytes: 4)
        _ = try await buffer.offer(2, estimatedBytes: 4)
        let overflowOffer = try await buffer.offer(3, estimatedBytes: 4)
        let firstRetained = await buffer.poll()
        let secondRetained = await buffer.poll()
        let exhausted = await buffer.poll()
        let metrics = await buffer.metrics()

        XCTAssertEqual(overflowOffer, .droppedOldest(count: 1))
        XCTAssertEqual(firstRetained, 2)
        XCTAssertEqual(secondRetained, 3)
        XCTAssertNil(exhausted)
        XCTAssertEqual(metrics.droppedCount, 1)
    }

    func testByteLimitCanDropMultipleElements() async throws {
        let buffer = try BoundedCaptureBuffer<Int>(
            maximumCount: 10,
            maximumBytes: 10,
            overflowPolicy: .dropOldest
        )
        _ = try await buffer.offer(1, estimatedBytes: 3)
        _ = try await buffer.offer(2, estimatedBytes: 3)
        _ = try await buffer.offer(3, estimatedBytes: 3)

        let overflowOffer = try await buffer.offer(4, estimatedBytes: 8)
        let metrics = await buffer.metrics()
        let retained = await buffer.poll()

        XCTAssertEqual(overflowOffer, .droppedOldest(count: 3))
        XCTAssertEqual(metrics.bufferedBytes, 8)
        XCTAssertEqual(retained, 4)
    }

    func testOversizedAndClosedOffersAreRejected() async throws {
        let buffer = try BoundedCaptureBuffer<Int>(
            maximumCount: 2,
            maximumBytes: 10,
            overflowPolicy: .rejectNewest
        )
        let oversizedOffer = try await buffer.offer(1, estimatedBytes: 11)
        await buffer.close()
        let closedOffer = try await buffer.offer(2, estimatedBytes: 1)
        let metrics = await buffer.metrics()

        XCTAssertEqual(oversizedOffer, .rejectedOversized)
        XCTAssertEqual(closedOffer, .rejectedClosed)
        XCTAssertEqual(metrics.rejectedCount, 2)
    }

    func testLongRunningOfferSequenceRemainsStrictlyBounded() async throws {
        let buffer = try BoundedCaptureBuffer<Int>(
            maximumCount: 16,
            maximumBytes: 1_024,
            overflowPolicy: .dropOldest
        )
        for value in 0..<10_000 {
            _ = try await buffer.offer(value, estimatedBytes: 64)
            let metrics = await buffer.metrics()
            XCTAssertLessThanOrEqual(metrics.count, 16)
            XCTAssertLessThanOrEqual(metrics.bufferedBytes, 1_024)
        }
        let metrics = await buffer.metrics()
        XCTAssertEqual(metrics.highWaterCount, 16)
        XCTAssertEqual(metrics.highWaterBytes, 1_024)
        XCTAssertEqual(metrics.count, 16)
    }
}
