import Foundation
import XCTest
@testable import RecorderExport

final class ZIPArchivePlanTests: XCTestCase {
    func testPlanUsesSafeSortedPathsFixedDatesAndMediaAwareCompression() throws {
        let root = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("nested"),
            withIntermediateDirectories: true
        )
        try Data("json".utf8).write(to: root.appendingPathComponent("manifest.json"))
        try Data("video".utf8).write(to: root.appendingPathComponent("nested/video.mp4"))

        let plan = try ZIPArchivePlanner.makePlan(directory: root)

        XCTAssertEqual(plan.entries.map(\.relativePath), ["manifest.json", "nested/video.mp4"])
        XCTAssertEqual(plan.entries[0].compressionMethod, .deflated)
        XCTAssertEqual(plan.entries[1].compressionMethod, .stored)
        XCTAssertTrue(plan.entries.allSatisfy {
            $0.modificationDate == ZIPArchivePlan.deterministicModificationDate
        })
        XCTAssertEqual(plan.totalUncompressedBytes, 9)
    }

    func testSymbolicLinksAreRejected() throws {
        let root = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("zip-outside-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: outside) }
        try Data("outside".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("escape.txt"),
            withDestinationURL: outside
        )

        XCTAssertThrowsError(try ZIPArchivePlanner.makePlan(directory: root)) { error in
            XCTAssertEqual(error as? ZIPArchiveError, .symbolicLinkRejected("escape.txt"))
        }
    }

    func testEntryAndTotalSizeLimitsFailClosed() throws {
        let root = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(repeating: 1, count: 5).write(to: root.appendingPathComponent("one.bin"))
        try Data(repeating: 2, count: 5).write(to: root.appendingPathComponent("two.bin"))

        XCTAssertThrowsError(try ZIPArchivePlanner.makePlan(
            directory: root,
            limits: ZIPArchiveLimits(
                maximumEntryCount: 10,
                maximumTotalUncompressedBytes: 8,
                maximumSingleEntryBytes: 8,
                maximumArchiveBytes: 8
            )
        )) { error in
            XCTAssertEqual(error as? ZIPArchiveError, .totalSizeLimitExceeded)
        }

        XCTAssertThrowsError(try ZIPArchivePlanner.makePlan(
            directory: root,
            limits: ZIPArchiveLimits(
                maximumEntryCount: 1,
                maximumTotalUncompressedBytes: 20,
                maximumSingleEntryBytes: 10,
                maximumArchiveBytes: 20
            )
        )) { error in
            XCTAssertEqual(error as? ZIPArchiveError, .entryCountLimitExceeded)
        }
    }

    private func makeTemporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-export-zip-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
