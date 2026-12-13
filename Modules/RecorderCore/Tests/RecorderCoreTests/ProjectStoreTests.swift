import Foundation
import Testing
@testable import RecorderCore

@Suite("Versioned project bundle persistence")
struct ProjectStoreTests {
    @Test("Metadata round-trips while the required bundle topology is created")
    func roundTrip() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-core-\(UUID().uuidString)")
        let bundle = root.appendingPathComponent("Training.displaypilotproject")
        defer { try? FileManager.default.removeItem(at: root) }
        let expected = try RecorderCoreTestFixtures.document()
        let store = RecorderProjectStore()

        try await store.save(expected, to: bundle)
        let actual = try await store.load(from: bundle)

        #expect(actual == expected)
        for path in [
            RecorderProjectLayout.manifest,
            RecorderProjectLayout.transcript,
            RecorderProjectLayout.chapters,
            RecorderProjectLayout.cursorEvents,
            RecorderProjectLayout.zoomKeyframes,
            RecorderProjectLayout.recovery
        ] {
            let url = try PackagePathPolicy.resolvedURL(for: path, below: bundle)
            #expect(FileManager.default.fileExists(atPath: url.path))
        }
        #expect(FileManager.default.fileExists(atPath: bundle.appendingPathComponent(RecorderProjectLayout.metadataCommit).path))
        #expect(FileManager.default.fileExists(atPath: try committedGenerationURL(in: bundle).path))
        #expect(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("media/screen").path))
    }

    @Test("A future schema is refused before it can mutate a project")
    func futureSchemaRejected() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-core-\(UUID().uuidString)")
        let bundle = root.appendingPathComponent("Future.displaypilotproject")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RecorderProjectStore()
        try await store.save(RecorderCoreTestFixtures.document(), to: bundle)
        let manifestURL = try committedGenerationURL(in: bundle)
            .appendingPathComponent(RecorderProjectLayout.manifest)
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        json["schemaVersion"] = 999
        try JSONSerialization.data(withJSONObject: json).write(to: manifestURL, options: .atomic)

        await #expect(throws: RecorderCoreError.unsupportedSchemaVersion(999)) {
            try await store.load(from: bundle)
        }
    }

    @Test("Committed segments cannot overwrite existing media")
    func segmentCommitIsCreateOnly() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-core-\(UUID().uuidString)")
        let bundle = root.appendingPathComponent("Capture.displaypilotproject")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RecorderProjectStore()
        try await store.save(RecorderCoreTestFixtures.document(), to: bundle)
        let staged = root.appendingPathComponent("segment.tmp")
        try Data("segment".utf8).write(to: staged)
        _ = try await store.commitStagedMedia(
            at: staged,
            relativePath: "media/screen/segment-0001.mov",
            to: bundle
        )
        let second = root.appendingPathComponent("segment-2.tmp")
        try Data("other".utf8).write(to: second)
        await #expect(throws: RecorderCoreError.self) {
            _ = try await store.commitStagedMedia(
                at: second,
                relativePath: "media/screen/segment-0001.mov",
                to: bundle
            )
        }
    }

    @Test("A torn compatibility mirror cannot mix two committed document generations")
    func committedGenerationWinsOverTornRootMirror() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-core-\(UUID().uuidString)")
        let bundle = root.appendingPathComponent("Atomic.displaypilotproject")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RecorderProjectStore()
        let first = try RecorderCoreTestFixtures.document()
        try await store.save(first, to: bundle)

        var second = first
        second.transcript.segments[0].text = "Atomar gesicherte zweite Generation"
        second.recovery.autosaveSequence = 1
        second.manifest.modifiedAt = second.manifest.modifiedAt.addingTimeInterval(1)
        try await store.save(second, to: bundle)

        try Data("{\"invalid\":true}".utf8).write(
            to: bundle.appendingPathComponent(RecorderProjectLayout.transcript),
            options: .atomic
        )
        try Data("[]".utf8).write(
            to: bundle.appendingPathComponent(RecorderProjectLayout.zoomKeyframes),
            options: .atomic
        )

        #expect(try await store.load(from: bundle) == second)
    }

    @Test("A damaged current generation falls back to the previous complete autosave")
    func previousGenerationRecovery() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-core-\(UUID().uuidString)")
        let bundle = root.appendingPathComponent("Recovery.displaypilotproject")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RecorderProjectStore()
        let first = try RecorderCoreTestFixtures.document()
        try await store.save(first, to: bundle)

        var second = first
        second.transcript.segments[0].text = "Neuere Generation"
        second.recovery.autosaveSequence = 1
        second.manifest.modifiedAt = second.manifest.modifiedAt.addingTimeInterval(1)
        try await store.save(second, to: bundle)
        try FileManager.default.removeItem(
            at: try committedGenerationURL(in: bundle)
                .appendingPathComponent(RecorderProjectLayout.transcript)
        )

        #expect(try await store.load(from: bundle) == first)
    }

    @Test("Projects from the original split-file layout remain readable")
    func legacyRootMirrorFallback() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-core-\(UUID().uuidString)")
        let bundle = root.appendingPathComponent("Legacy.displaypilotproject")
        defer { try? FileManager.default.removeItem(at: root) }
        let expected = try RecorderCoreTestFixtures.document()
        let store = RecorderProjectStore()
        try await store.save(expected, to: bundle)
        try FileManager.default.removeItem(
            at: bundle.appendingPathComponent(RecorderProjectLayout.metadataDirectory)
        )

        #expect(try await store.load(from: bundle) == expected)
    }

    @Test("An older asynchronous autosave cannot replace a newer generation")
    func staleAutosaveRejected() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-core-\(UUID().uuidString)")
        let bundle = root.appendingPathComponent("Ordered.displaypilotproject")
        defer { try? FileManager.default.removeItem(at: root) }
        let stale = try RecorderCoreTestFixtures.document()
        var current = stale
        current.transcript.segments[0].text = "Neuer Stand"
        current.recovery.autosaveSequence = 1
        current.manifest.modifiedAt = current.manifest.modifiedAt.addingTimeInterval(1)
        let store = RecorderProjectStore()
        try await store.save(stale, to: bundle)
        try await store.save(current, to: bundle)

        await #expect(throws: RecorderCoreError.invalidEdit("stale autosave generation")) {
            try await store.save(stale, to: bundle)
        }
        #expect(try await store.load(from: bundle) == current)
    }

    private func committedGenerationURL(in bundle: URL) throws -> URL {
        let commitURL = bundle.appendingPathComponent(RecorderProjectLayout.metadataCommit)
        let json = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: commitURL)) as? [String: Any]
        )
        let rawGenerationID = try #require(json["generationID"] as? String)
        let generationID = try #require(UUID(uuidString: rawGenerationID))
        return bundle
            .appendingPathComponent(RecorderProjectLayout.metadataGenerationsDirectory, isDirectory: true)
            .appendingPathComponent(generationID.uuidString.lowercased(), isDirectory: true)
    }
}
