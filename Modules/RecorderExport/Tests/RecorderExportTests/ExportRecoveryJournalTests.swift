import Foundation
import RecorderCore
import XCTest
@testable import RecorderExport

final class ExportRecoveryJournalTests: XCTestCase {
    func testInterruptedPortableExportCleansDerivedArtifactsAndPreservesDestination() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let destination = fixture.output.appendingPathComponent("lesson.dpvideo")
        let original = Data("existing destination".utf8)
        try original.write(to: destination)
        let record = ExportRecoveryRecord(
            transactionID: UUID(),
            projectID: UUID(),
            kind: .portablePackage,
            destinationURL: destination,
            createdAt: Date(timeIntervalSince1970: 1_900_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_900_000_000)
        )
        let journal = FileExportRecoveryJournal(
            directoryURL: fixture.journal,
            temporaryRootURL: fixture.temporary
        )
        try await journal.begin(record)
        try Data("partial archive".utf8).write(to: record.stagedOutputURL)
        let packageStaging = record.stagedOutputURL.deletingLastPathComponent().appendingPathComponent(
            ".\(record.stagedOutputURL.lastPathComponent).staging",
            isDirectory: true
        )
        let packagePartial = record.stagedOutputURL.deletingLastPathComponent().appendingPathComponent(
            ".\(record.stagedOutputURL.lastPathComponent).partial",
            isDirectory: false
        )
        try FileManager.default.createDirectory(at: packageStaging, withIntermediateDirectories: true)
        try Data("zip partial".utf8).write(to: packagePartial)
        let transactionRoot = try XCTUnwrap(record.temporaryDirectoryURL(below: fixture.temporary))
        try FileManager.default.createDirectory(at: transactionRoot, withIntermediateDirectories: true)

        let outcome = try await journal.recoverInterrupted()

        XCTAssertEqual(outcome, .interrupted(record))
        XCTAssertEqual(try Data(contentsOf: destination), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.stagedOutputURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: packageStaging.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: packagePartial.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: transactionRoot.path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.journal.appendingPathComponent("active-export.json").path
        ))
    }

    func testPromotedExportIsRecoveredAsCompletedBySizeAndSHA256() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let destination = fixture.output.appendingPathComponent("lesson.mp4")
        let record = ExportRecoveryRecord(
            transactionID: UUID(),
            projectID: UUID(),
            kind: .media,
            destinationURL: destination,
            createdAt: Date(timeIntervalSince1970: 1_900_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_900_000_000)
        )
        let journal = FileExportRecoveryJournal(
            directoryURL: fixture.journal,
            temporaryRootURL: fixture.temporary
        )
        try await journal.begin(record)
        let content = Data(repeating: 0x5a, count: 8_192)
        try content.write(to: record.stagedOutputURL)
        let artifact = ExportRecoveryArtifact(
            byteCount: Int64(content.count),
            sha256: try FileSHA256.hexadecimalDigest(of: record.stagedOutputURL),
            videoID: nil,
            revision: nil
        )
        try await journal.prepareForPromotion(
            transactionID: record.transactionID,
            artifact: artifact,
            now: Date(timeIntervalSince1970: 1_900_000_001)
        )
        try FileManager.default.moveItem(at: record.stagedOutputURL, to: destination)

        let outcome = try await journal.recoverInterrupted()

        guard case .completed(let recovered, let recoveredArtifact) = outcome else {
            return XCTFail("Expected completed recovery")
        }
        XCTAssertEqual(recovered.transactionID, record.transactionID)
        XCTAssertEqual(recoveredArtifact, artifact)
        XCTAssertEqual(try Data(contentsOf: destination), content)
    }

    func testDiscardCanonicalizesPrivateTmpAliasAfterJournalRoundTrip() async throws {
        let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(
                "displaypilot-export-recovery-alias-tests-\(UUID().uuidString.lowercased())",
                isDirectory: true
            )
        defer { try? FileManager.default.removeItem(at: root) }
        let output = root.appendingPathComponent("output", isDirectory: true)
        let journalDirectory = root.appendingPathComponent("journal", isDirectory: true)
        let temporary = root.appendingPathComponent("temporary", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)

        let destination = output.appendingPathComponent("lesson.dpvideo")
        let record = ExportRecoveryRecord(
            projectID: UUID(),
            kind: .portablePackage,
            destinationURL: destination
        )
        let journal = FileExportRecoveryJournal(
            directoryURL: journalDirectory,
            temporaryRootURL: temporary
        )
        try await journal.begin(record)

        let journalURL = journalDirectory.appendingPathComponent("active-export.json")
        let data = try Data(contentsOf: journalURL)
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        object["destinationURL"] = destination.absoluteString
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            .write(to: journalURL, options: .atomic)

        try await journal.discard(transactionID: record.transactionID)

        XCTAssertFalse(FileManager.default.fileExists(atPath: journalURL.path))
    }

    func testInvalidJournalIsQuarantinedAndDoesNotBlockNextExport() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        try FileManager.default.createDirectory(at: fixture.journal, withIntermediateDirectories: true)
        try Data("{invalid".utf8).write(
            to: fixture.journal.appendingPathComponent("active-export.json")
        )
        let journal = FileExportRecoveryJournal(
            directoryURL: fixture.journal,
            temporaryRootURL: fixture.temporary
        )

        let outcome = try await journal.recoverInterrupted()
        XCTAssertEqual(outcome, .invalidJournalQuarantined)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.journal.appendingPathComponent("active-export.json").path
        ))
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: fixture.journal.path)
                .filter { $0.hasPrefix("invalid-export-") }.count,
            1
        )

        let record = ExportRecoveryRecord(
            projectID: UUID(),
            kind: .media,
            destinationURL: fixture.output.appendingPathComponent("next.mp4")
        )
        try await journal.begin(record)
        try await journal.finish(transactionID: record.transactionID)
    }

    func testBeginRejectsAndPreservesPreexistingDerivedArtifact() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let record = ExportRecoveryRecord(
            projectID: UUID(),
            kind: .media,
            destinationURL: fixture.output.appendingPathComponent("lesson.mp4")
        )
        let existing = Data("not owned by this transaction".utf8)
        try existing.write(to: record.stagedOutputURL)
        let journal = FileExportRecoveryJournal(
            directoryURL: fixture.journal,
            temporaryRootURL: fixture.temporary
        )

        do {
            try await journal.begin(record)
            XCTFail("Expected existing artifact rejection")
        } catch {
            XCTAssertEqual(error as? ExportRecoveryJournalError, .transactionArtifactExists)
        }
        XCTAssertEqual(try Data(contentsOf: record.stagedOutputURL), existing)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.journal.appendingPathComponent("active-export.json").path
        ))
    }

    private func makeFixture() throws -> (
        root: URL,
        output: URL,
        journal: URL,
        temporary: URL
    ) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "displaypilot-export-recovery-tests-\(UUID().uuidString.lowercased())",
            isDirectory: true
        )
        let output = root.appendingPathComponent("output", isDirectory: true)
        let journal = root.appendingPathComponent("journal", isDirectory: true)
        let temporary = root.appendingPathComponent("temporary", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        return (root, output, journal, temporary)
    }
}
