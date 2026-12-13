import Foundation
import RecorderAI
import RecorderCore
import Testing

@Suite("Long recording analysis")
struct ChunkAndCheckpointTests {
    @Test("Chunk plan overlaps without gaps and remains duration bounded")
    func chunkPlan() throws {
        let plan = try AudioChunkPlan(
            projectDurationMs: 725_000,
            targetChunkDurationMs: 300_000,
            overlapMs: 5_000
        )
        #expect(plan.ranges.map(\.startMs) == [0, 295_000, 590_000])
        #expect(plan.ranges.map(\.endMs) == [300_000, 595_000, 725_000])
        for pair in zip(plan.ranges, plan.ranges.dropFirst()) {
            #expect(pair.0.endMs - pair.1.startMs == 5_000)
        }
    }

    @Test("Chunk plan never bridges recorder pause boundaries")
    func uninterruptedChunkPlan() throws {
        let uninterrupted = [
            try MillisecondRange(startMs: 0, endMs: 12_000),
            try MillisecondRange(startMs: 12_000, endMs: 24_000),
            try MillisecondRange(startMs: 30_000, endMs: 50_000)
        ]
        let plan = try AudioChunkPlan(
            projectDurationMs: 50_000,
            uninterruptedRanges: uninterrupted,
            targetChunkDurationMs: 10_000,
            overlapMs: 2_000
        )

        #expect(plan.ranges == [
            try MillisecondRange(startMs: 0, endMs: 10_000),
            try MillisecondRange(startMs: 8_000, endMs: 12_000),
            try MillisecondRange(startMs: 12_000, endMs: 22_000),
            try MillisecondRange(startMs: 20_000, endMs: 24_000),
            try MillisecondRange(startMs: 30_000, endMs: 40_000),
            try MillisecondRange(startMs: 38_000, endMs: 48_000),
            try MillisecondRange(startMs: 46_000, endMs: 50_000)
        ])
        #expect(plan.ranges.allSatisfy { chunk in
            uninterrupted.contains { span in
                chunk.startMs >= span.startMs && chunk.endMs <= span.endMs
            }
        })

        #expect(throws: RecorderAIError.invalidChunkPlan) {
            _ = try AudioChunkPlan(
                projectDurationMs: 50_000,
                uninterruptedRanges: [
                    MillisecondRange(startMs: 0, endMs: 20_000),
                    MillisecondRange(startMs: 19_000, endMs: 30_000)
                ]
            )
        }
    }

    @Test("Boundary deduplication removes the longest normalized overlap")
    func boundaryDeduplication() {
        let result = TranscriptBoundaryMerger.removingRepeatedPrefix(
            from: "Thema Zwei beginnt jetzt und geht weiter.",
            after: "Willkommen. Thema zwei beginnt jetzt!"
        )
        #expect(result == "und geht weiter.")
    }

    @Test("Overlap merge preserves confirmed words and appends only new project time")
    func checkpointOverlapMerge() throws {
        let confirmed = [TranscriptSegment(
            id: UUID(uuidString: "50000000-0000-0000-0000-000000000010")!,
            startMs: 290_000,
            endMs: 300_000,
            text: "Thema zwei beginnt"
        )]
        let incoming = [
            TranscriptSegment(
                id: UUID(uuidString: "50000000-0000-0000-0000-000000000011")!,
                startMs: 295_000,
                endMs: 305_000,
                text: "Thema zwei beginnt jetzt"
            ),
            TranscriptSegment(
                id: UUID(uuidString: "50000000-0000-0000-0000-000000000012")!,
                startMs: 305_000,
                endMs: 310_000,
                text: "Nächster Schritt"
            )
        ]

        let merged = try TranscriptCheckpointMerger.extending(
            confirmed: confirmed,
            confirmedThroughMs: 300_000,
            with: incoming,
            through: 595_000
        )
        try #require(merged.count == 3)
        #expect(merged[0] == confirmed[0])
        #expect(merged[1].startMs == 300_000)
        #expect(merged[1].endMs == 305_000)
        #expect(merged[1].text == "jetzt")
        #expect(merged[2].text == "Nächster Schritt")

        let overlapOnly = try TranscriptCheckpointMerger.extending(
            confirmed: confirmed,
            confirmedThroughMs: 300_000,
            with: [TranscriptSegment(
                startMs: 295_000,
                endMs: 300_000,
                text: "Thema zwei beginnt"
            )],
            through: 595_000
        )
        #expect(overlapOnly == confirmed)
    }

    @Test("Checkpoint is atomic, secret free, and resumes only matching input")
    func checkpoint() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("checkpoint.json")
        let segment = TranscriptSegment(
            id: UUID(uuidString: "50000000-0000-0000-0000-000000000001")!,
            startMs: 0,
            endMs: 1_000,
            text: "Synthetischer Testtext"
        )
        let checkpoint = AnalysisJobCheckpoint(
            jobID: UUID(uuidString: "50000000-0000-0000-0000-000000000002")!,
            projectID: UUID(uuidString: "50000000-0000-0000-0000-000000000003")!,
            provider: .appleSpeech,
            model: "on-device-de-DE",
            languageCode: "de-DE",
            inputSource: .microphone,
            inputFingerprintSHA256: String(repeating: "a", count: 64),
            configurationFingerprintSHA256: String(repeating: "b", count: 64),
            confirmedThroughMs: 1_000,
            segments: [segment],
            updatedAt: "2026-08-20T10:00:00Z"
        )
        let store = AnalysisCheckpointStore()
        try store.save(checkpoint, to: fileURL)
        #expect(try store.load(from: fileURL, expected: .init(checkpoint: checkpoint)) == checkpoint)

        let bytes = String(decoding: try Data(contentsOf: fileURL), as: UTF8.self)
        #expect(!bytes.contains("apiKey"))
        #expect(!bytes.contains("secret"))

        var mismatched = AnalysisCheckpointIdentity(checkpoint: checkpoint)
        mismatched.model = "different-model"
        #expect(throws: RecorderAIError.checkpointConfigurationMismatch) {
            _ = try store.load(from: fileURL, expected: mismatched)
        }

        mismatched = AnalysisCheckpointIdentity(checkpoint: checkpoint)
        mismatched.configurationFingerprintSHA256 = String(repeating: "c", count: 64)
        #expect(throws: RecorderAIError.checkpointConfigurationMismatch) {
            _ = try store.load(from: fileURL, expected: mismatched)
        }
    }

    @Test("Provider checkpoint identity includes endpoint and capability")
    func providerConfigurationFingerprint() throws {
        func configuration(_ endpoint: String) throws -> RemoteProviderConfiguration {
            try RemoteProviderConfiguration(
                identity: AIProviderIdentity(
                    kind: .openAICompatible,
                    displayName: "Compatible",
                    capabilities: [.transcription, .contentAnalysis],
                    isLocal: false
                ),
                baseURL: URL(string: endpoint)!,
                model: "shared-model",
                secretReference: try KeychainSecretReference(service: "test", account: "provider"),
                textAPIStyle: .openAIChatCompletions
            )
        }

        let canonical = try configuration("https://example.invalid/v1/")
        let equivalent = try configuration("HTTPS://EXAMPLE.INVALID/v1")
        let otherEndpoint = try configuration("https://other.invalid/v1")
        #expect(AnalysisConfigurationFingerprint.remote(
            configuration: canonical,
            capability: .transcription
        ) == AnalysisConfigurationFingerprint.remote(
            configuration: equivalent,
            capability: .transcription
        ))
        #expect(AnalysisConfigurationFingerprint.remote(
            configuration: canonical,
            capability: .transcription
        ) != AnalysisConfigurationFingerprint.remote(
            configuration: otherEndpoint,
            capability: .transcription
        ))
        #expect(AnalysisConfigurationFingerprint.remote(
            configuration: canonical,
            capability: .transcription
        ) != AnalysisConfigurationFingerprint.remote(
            configuration: canonical,
            capability: .contentAnalysis
        ))

        let localA = AnalysisConfigurationFingerprint.local(
            providerKind: .whisperKit,
            model: "pinned-whisper",
            capability: .transcription,
            configuration: "language=de-DE;glossary=DisplayPilot"
        )
        let localB = AnalysisConfigurationFingerprint.local(
            providerKind: .whisperKit,
            model: "pinned-whisper",
            capability: .transcription,
            configuration: "language=de-DE;glossary=WebVTT"
        )
        #expect(localA != localB)
    }

    @Test("Restart removes only the abandoned pending audio chunk")
    func abandonedAudioChunkRecovery() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let projectURL = root.appendingPathComponent("Recovery.displaypilotproject", isDirectory: true)
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let workspace = try AnalysisAudioChunkWorkspace(projectBundleURL: projectURL, jobID: UUID())
        let destination = try workspace.prepareDestination(chunkIndex: 3)
        try Data("partial".utf8).write(to: destination)
        #expect(FileManager.default.fileExists(atPath: destination.path))

        #expect(try workspace.prepareDestination(chunkIndex: 3) == destination)
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        try Data("retry".utf8).write(to: destination)
        try workspace.discardJob()
        #expect(!FileManager.default.fileExists(atPath: workspace.jobDirectoryURL.path))
    }

    @Test("Chunk recovery rejects a symlink without touching its target")
    func chunkSymlinkFailsClosed() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let projectURL = root.appendingPathComponent("Recovery.displaypilotproject", isDirectory: true)
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let workspace = try AnalysisAudioChunkWorkspace(projectBundleURL: projectURL, jobID: UUID())
        let destination = try workspace.prepareDestination(chunkIndex: 0)
        let external = root.appendingPathComponent("external.txt")
        try Data("preserve".utf8).write(to: external)
        try FileManager.default.createSymbolicLink(at: destination, withDestinationURL: external)

        #expect(throws: RecorderAIError.invalidCheckpoint("AI chunk workspace contains an unexpected entry")) {
            _ = try workspace.prepareDestination(chunkIndex: 0)
        }
        #expect(try String(contentsOf: external, encoding: .utf8) == "preserve")
    }
}
