import Foundation
import XCTest
@testable import RecorderCore

final class CursorZoomSuggestionEngineTests: XCTestCase {
    func testClickRulesAreBoundedDeterministicAndNeverAutoAccepted() throws {
        let projectID = UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!
        let firstID = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        let clusteredID = UUID(uuidString: "10000000-0000-0000-0000-000000000002")!
        let secondID = UUID(uuidString: "10000000-0000-0000-0000-000000000003")!
        let events = [
            CursorEvent(id: secondID, timeMs: 5_000, type: .secondaryClick, normalizedX: 0.8, normalizedY: 0.2),
            CursorEvent(id: clusteredID, timeMs: 1_400, type: .primaryClick, normalizedX: 0.3, normalizedY: 0.4),
            CursorEvent(id: firstID, timeMs: 200, type: .primaryClick, normalizedX: 0.1, normalizedY: 0.9),
            CursorEvent(timeMs: 7_000, type: .move, normalizedX: 0.5, normalizedY: 0.5),
            CursorEvent(timeMs: 8_000, type: .primaryClick, normalizedX: .nan, normalizedY: 0.5),
            CursorEvent(timeMs: 12_000, type: .primaryClick, normalizedX: 0.5, normalizedY: 0.5)
        ]
        let policy = try CursorZoomSuggestionPolicy(
            minimumSpacingMs: 2_500,
            leadInMs: 300,
            scale: 2
        )

        let first = CursorZoomSuggestionEngine.suggestions(
            cursorEvents: events,
            durationMs: 10_000,
            projectID: projectID,
            policy: policy
        )
        let second = CursorZoomSuggestionEngine.suggestions(
            cursorEvents: Array(events.reversed()),
            durationMs: 10_000,
            projectID: projectID,
            policy: policy
        )

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.map(\.timeMs), [0, 4_700])
        XCTAssertEqual(first.map(\.focusX), [0.1, 0.8])
        XCTAssertTrue(first.allSatisfy { $0.isSuggested && !$0.isAccepted && $0.scale == 2 })
    }

    func testPolicyRejectsUnboundedValues() {
        XCTAssertThrowsError(try CursorZoomSuggestionPolicy(
            minimumSpacingMs: 499,
            leadInMs: 0,
            scale: 2
        ))
        XCTAssertThrowsError(try CursorZoomSuggestionPolicy(
            minimumSpacingMs: 1_000,
            leadInMs: 5_001,
            scale: 2
        ))
        XCTAssertThrowsError(try CursorZoomSuggestionPolicy(
            minimumSpacingMs: 1_000,
            leadInMs: 0,
            scale: .infinity
        ))
    }
}
