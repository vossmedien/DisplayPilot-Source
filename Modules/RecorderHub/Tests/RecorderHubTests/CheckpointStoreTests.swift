import Foundation
import XCTest
@testable import RecorderHub

final class CheckpointStoreTests: XCTestCase {
    func testFileStoreRoundTripsAtomicallyWithOwnerOnlyPermissionsAndNoSecret() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileTusCheckpointStore(directoryURL: root)
        let transferID = UUID()
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))
        let checkpoint = fixtureCheckpoint(transferID: transferID, endpoint: endpoint)

        try await store.save(checkpoint)
        let loaded = try await store.load(transferID: transferID)

        XCTAssertEqual(loaded, checkpoint)
        let file = root.appendingPathComponent("\(transferID.uuidString.lowercased()).json")
        let data = try Data(contentsOf: file)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(text.contains("dph_"))
        XCTAssertFalse(text.contains("Authorization"))
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o600)

        try await store.remove(transferID: transferID)
        let removed = try await store.load(transferID: transferID)
        XCTAssertNil(removed)
    }

    func testCorruptOrMismatchedCheckpointFailsClosed() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileTusCheckpointStore(directoryURL: root)
        let transferID = UUID()
        let file = root.appendingPathComponent("\(transferID.uuidString.lowercased()).json")
        try Data("{not-json".utf8).write(to: file)

        do {
            _ = try await store.load(transferID: transferID)
            XCTFail("Expected corrupt checkpoint rejection")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .checkpointCorrupt)
        }
    }

    func testSaveRejectsSymbolicLinkDirectoryWithoutWritingThroughIt() async throws {
        let container = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: container) }
        let externalDirectory = container.appendingPathComponent("external", isDirectory: true)
        let redirectedDirectory = container.appendingPathComponent("redirected", isDirectory: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(
            at: redirectedDirectory,
            withDestinationURL: externalDirectory
        )
        let store = FileTusCheckpointStore(directoryURL: redirectedDirectory)
        let transferID = UUID()
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))

        do {
            try await store.save(fixtureCheckpoint(transferID: transferID, endpoint: endpoint))
            XCTFail("Expected symbolic-link directory rejection")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .checkpointCorrupt)
        }

        let externalCheckpoint = externalDirectory
            .appendingPathComponent("\(transferID.uuidString.lowercased()).json")
        XCTAssertFalse(FileManager.default.fileExists(atPath: externalCheckpoint.path))
    }

    func testSaveAndRemoveRejectSymbolicLinkCheckpointWithoutTouchingTarget() async throws {
        let container = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: container) }
        let root = container.appendingPathComponent("checkpoints", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let externalFile = container.appendingPathComponent("preserve.txt")
        let original = Data("preserve".utf8)
        try original.write(to: externalFile)
        let transferID = UUID()
        let checkpointURL = root.appendingPathComponent("\(transferID.uuidString.lowercased()).json")
        try FileManager.default.createSymbolicLink(at: checkpointURL, withDestinationURL: externalFile)
        let store = FileTusCheckpointStore(directoryURL: root)
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))

        do {
            try await store.save(fixtureCheckpoint(transferID: transferID, endpoint: endpoint))
            XCTFail("Expected symbolic-link checkpoint rejection while saving")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .checkpointCorrupt)
        }
        XCTAssertEqual(try Data(contentsOf: externalFile), original)

        do {
            try await store.remove(transferID: transferID)
            XCTFail("Expected symbolic-link checkpoint rejection while removing")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .checkpointCorrupt)
        }
        XCTAssertEqual(try Data(contentsOf: externalFile), original)
        XCTAssertNotNil(try? FileManager.default.destinationOfSymbolicLink(atPath: checkpointURL.path))
    }

    func testInventoryReturnsNewestValidCheckpointAndCountsInvalidEntries() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileTusCheckpointStore(directoryURL: root)
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))
        let olderID = UUID()
        let newerID = UUID()
        var older = fixtureCheckpoint(transferID: olderID, endpoint: endpoint)
        older.updatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        var newer = fixtureCheckpoint(transferID: newerID, endpoint: endpoint)
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        try await store.save(older)
        try await store.save(newer)

        let corruptID = UUID()
        let corruptURL = root.appendingPathComponent("\(corruptID.uuidString.lowercased()).json")
        try Data("{not-json".utf8).write(to: corruptURL)

        let inventory = try await store.inventory(for: endpoint)

        XCTAssertEqual(inventory.checkpoints.map(\.transferID), [newerID, olderID])
        XCTAssertEqual(inventory.invalidEntryCount, 1)
    }

    func testCheckpointValidationRejectsForeignOriginAndImpossibleOffset() throws {
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))
        let transferID = UUID()
        var invalid = fixtureCheckpoint(transferID: transferID, endpoint: endpoint)
        invalid.uploadOffset = invalid.uploadLength + 1
        XCTAssertThrowsError(try invalid.validated(for: endpoint, transferID: transferID)) { error in
            XCTAssertEqual(error as? TusUploadError, .checkpointCorrupt)
        }
    }

    private func fixtureCheckpoint(transferID: UUID, endpoint: HubEndpoint) -> TusUploadCheckpoint {
        let source = TusUploadSourceIdentity(
            standardizedFileURL: URL(fileURLWithPath: "/tmp/synthetic.dpvideo").standardizedFileURL,
            size: 100,
            modificationTimeNanoseconds: 123,
            fileNumber: 99
        )
        return TusUploadCheckpoint(
            transferID: transferID,
            endpointID: endpoint.identifier,
            source: source,
            uploadURL: URL(string: "https://hub.example/api/v1/uploads/00000000-0000-0000-0000-000000000001")!,
            idempotencyKey: "dp_\(transferID.uuidString.lowercased())",
            uploadOffset: 40,
            uploadLength: 100,
            expiresAt: Date(timeIntervalSince1970: 2_000_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_900_000_000)
        )
    }
}
