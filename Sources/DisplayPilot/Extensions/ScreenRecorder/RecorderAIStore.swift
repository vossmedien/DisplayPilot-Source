import CryptoKit
import Foundation
import LicenseCore
import RecorderAI
import RecorderCore
@preconcurrency import Speech

enum RecorderAIJobState: Equatable, Sendable {
    case idle
    case updatingCredentials
    case checkingConnection(AIProviderCapability)
    case downloadingLocalModel(progress: Double)
    case preparing
    case transcribing(completed: Int, total: Int)
    case refining
    case analyzing(completed: Int, total: Int)
    case completed(String)
    case cancelled(String)
    case failed(String)

    var isRunning: Bool {
        switch self {
        case .updatingCredentials, .checkingConnection, .downloadingLocalModel,
             .preparing, .transcribing, .refining, .analyzing: true
        default: false
        }
    }
}

struct RecorderChapterJobCheckpoint: Codable, Sendable {
    var schemaVersion = 2
    var jobID: UUID
    var projectID: UUID
    var configurationFingerprint: String
    var languageCode: String
    var requestedRange: MillisecondRange
    var completedSectionCount: Int
    var batches: [[ChapterMarker]]
    var updatedAt: Date
}

@MainActor
final class RecorderAIStore: ObservableObject {
    @Published var settings: RecorderAISettingsSnapshot
    @Published var jobState: RecorderAIJobState = .idle
    @Published var speechAvailability = LocalProviderAvailability(
        state: .unavailable,
        provider: .appleSpeech,
        languageCode: "de-DE"
    )
    @Published var whisperAvailability = LocalProviderAvailability(
        state: .unavailable,
        provider: .whisperKit,
        languageCode: "de-DE"
    )
    @Published var foundationModelsAvailability = LocalProviderAvailability(
        state: .unavailable,
        provider: .appleFoundationModels,
        languageCode: "de-DE"
    )
    @Published var hasTranscriptionSecret = false
    @Published var hasContentSecret = false
    @Published var transcriptionSecretDraft = ""
    @Published var contentSecretDraft = ""
    @Published var confirmsTranscriptionDisclosure = false
    @Published var confirmsContentDisclosure = false
    @Published var hasTranscriptionCheckpoint = false
    @Published var hasChapterCheckpoint = false

    let defaults: UserDefaults
    let secretStore: RecorderAIKeychainSecretStore
    let connectionTester: RecorderAIConnectionTester
    let chunkExporter: RecorderAudioChunkExporter
    let whisperModelDirectory: URL?
    let productAccessProvider: @MainActor (ProductCapability) -> Bool
    let checkpointStore = AnalysisCheckpointStore()
    var activeTask: Task<Void, Never>?
    var inspectedProjectURL: URL?

    static let settingsKey = "recorder.ai.settings.v1"
    static let keychainService = "de.vossmedien.DisplayPilot.recorder.ai"
    static let transcriptionCheckpointPath = "autosave/transcription-checkpoint.json"
    static let chapterCheckpointPath = "autosave/chapter-checkpoint.json"
    static let chapterPromptSchemaVersion = "hierarchical-chapters-v2"

    init(
        defaults: UserDefaults = .standard,
        secretStore: RecorderAIKeychainSecretStore = RecorderAIKeychainSecretStore(),
        connectionTester: RecorderAIConnectionTester = RecorderAIConnectionTester(),
        chunkExporter: RecorderAudioChunkExporter = RecorderAudioChunkExporter(),
        whisperModelDirectory: URL? = RecorderAIStore.defaultWhisperModelDirectory(),
        productAccessProvider: @escaping @MainActor (ProductCapability) -> Bool = { _ in true }
    ) {
        self.defaults = defaults
        self.secretStore = secretStore
        self.connectionTester = connectionTester
        self.chunkExporter = chunkExporter
        self.whisperModelDirectory = whisperModelDirectory
        self.productAccessProvider = productAccessProvider
        if let data = defaults.data(forKey: Self.settingsKey),
           var decoded = try? JSONDecoder().decode(RecorderAISettingsSnapshot.self, from: data) {
            if (decoded.localTranscriptionUpgradeVersion ?? 0) < 1 {
                if decoded.transcriptionProvider == .appleSpeech {
                    decoded.transcriptionProvider = .whisperKit
                }
                decoded.localTranscriptionUpgradeVersion = 1
            }
            settings = decoded
            if let migrated = try? JSONEncoder().encode(decoded) {
                defaults.set(migrated, forKey: Self.settingsKey)
            }
        } else {
            settings = RecorderAISettingsSnapshot()
        }
    }

    deinit {
        activeTask?.cancel()
    }

    var inputSource: TranscriptionInputSource {
        TranscriptionInputSource(rawValue: settings.inputSourceRawValue)
    }

    private static func defaultWhisperModelDirectory(
        fileManager: FileManager = .default
    ) -> URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("DisplayPilot", isDirectory: true)
            .appendingPathComponent("Recorder", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent("WhisperKit", isDirectory: true)
    }

    var transcriptionProofIsCurrent: Bool {
        guard settings.transcriptionProvider.isCloud,
              let proof = settings.transcriptionConnectionProof,
              let configuration = try? remoteConfiguration(for: .transcription)
        else { return !settings.transcriptionProvider.isCloud }
        return proof.configurationFingerprint == Self.fingerprint(
            configuration: configuration,
            capability: .transcription
        )
    }

    var contentProofIsCurrent: Bool {
        guard settings.contentProvider.isCloud,
              let proof = settings.contentConnectionProof,
              let configuration = try? remoteConfiguration(for: .contentAnalysis)
        else { return !settings.contentProvider.isCloud }
        return proof.configurationFingerprint == Self.fingerprint(
            configuration: configuration,
            capability: .contentAnalysis
        )
    }

    var compatibleTranscriptionIsProven: Bool {
        settings.transcriptionProvider != .openAICompatible || transcriptionProofIsCurrent
    }

}
