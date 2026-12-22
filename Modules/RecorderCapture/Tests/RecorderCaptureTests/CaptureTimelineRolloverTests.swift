import XCTest
@testable import RecorderCapture

final class CaptureTimelineRolloverTests: XCTestCase {
    func testRolloverMeetsOnAWholeMillisecondWithoutPausing() async throws {
        let timeline = CaptureTimelineMapper()
        let start: Int64 = 5_000_000_000
        _ = try await timeline.start(at: CaptureMonotonicTimestamp(nanoseconds: start))

        let rolled = try await timeline.rollover(
            to: UUID(),
            at: CaptureMonotonicTimestamp(nanoseconds: start + 60_000_700_000)
        )

        XCTAssertEqual(rolled.closed.projectRange?.endMs, 60_000)
        XCTAssertEqual(rolled.opened.projectStartNanoseconds, 60_000_000_000)
        XCTAssertEqual(rolled.opened.sourceStartNanoseconds, rolled.closed.sourceEndNanoseconds)
        let state = await timeline.currentState()
        XCTAssertEqual(state, .recording)
    }
}
