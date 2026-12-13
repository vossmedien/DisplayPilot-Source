import CryptoKit
import Foundation
import LicenseCore
import RecorderAI
import RecorderCore
@preconcurrency import Speech

extension RecorderAIStore {
    func refreshLocalAvailability() async {
        let language = settings.languageCode.isEmpty ? "de-DE" : settings.languageCode
        async let speech = AppleSpeechTranscriptionProvider.availability(languageCode: language)
        let whisper = whisperModelDirectory.map {
            WhisperKitTranscriptionProvider.availability(
                modelDirectory: $0,
                languageCode: language
            )
        } ?? LocalProviderAvailability(
            state: .unavailable,
            provider: .whisperKit,
            languageCode: language
        )
        let foundation = AppleFoundationModelsContentProvider.availability(
            locale: Locale(identifier: language)
        )
        speechAvailability = await speech
        whisperAvailability = whisper
        foundationModelsAvailability = foundation
    }

    func refreshSecretAvailability() async {
        if settings.transcriptionProvider.isCloud,
           let reference = try? secretReference(for: .transcription) {
            hasTranscriptionSecret = await secretStore.contains(reference)
        } else {
            hasTranscriptionSecret = false
        }
        if settings.contentProvider.isCloud,
           let reference = try? secretReference(for: .contentAnalysis) {
            hasContentSecret = await secretStore.contains(reference)
        } else {
            hasContentSecret = false
        }
    }

    func refreshCheckpointFlags(projectURL: URL) {
        hasTranscriptionCheckpoint = FileManager.default.fileExists(atPath: checkpointURL(
            path: Self.transcriptionCheckpointPath,
            projectURL: projectURL
        ).path)
        hasChapterCheckpoint = FileManager.default.fileExists(atPath: checkpointURL(
            path: Self.chapterCheckpointPath,
            projectURL: projectURL
        ).path)
    }

    func checkpointURL(path: String, projectURL: URL) -> URL {
        projectURL.appendingPathComponent(path, isDirectory: false)
    }

    func persistSettings() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.settingsKey)
    }

    func invalidateTranscriptionProof() {
        settings.transcriptionConnectionProof = nil
        confirmsTranscriptionDisclosure = false
    }

    func invalidateContentProof() {
        settings.contentConnectionProof = nil
        confirmsContentDisclosure = false
    }

    func inputFingerprint(
        document: RecorderProjectDocument,
        source: TranscriptionInputSource,
        languageCode: String
    ) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(document.manifest)
        data.append(Data(source.rawValue.utf8))
        data.append(Data(languageCode.utf8))
        data.append(Data("seam-safe-audio-plan-v1".utf8))
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func chapterJobFingerprint(
        document: RecorderProjectDocument,
        providerConfigurationFingerprint: String,
        languageCode: String,
        range: MillisecondRange,
        promptSchemaVersion: String
    ) throws -> String {
        struct Input: Encodable {
            var timeline: RecorderTimeline
            var transcript: TranscriptDocument
            var chapters: ChapterDocument
            var providerConfigurationFingerprint: String
            var languageCode: String
            var range: MillisecondRange
            var promptSchemaVersion: String
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Input(
            timeline: document.manifest.timeline,
            transcript: document.transcript,
            chapters: document.chapters,
            providerConfigurationFingerprint: providerConfigurationFingerprint,
            languageCode: languageCode,
            range: range,
            promptSchemaVersion: promptSchemaVersion
        ))
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func fingerprint(
        configuration: RemoteProviderConfiguration,
        capability: AIProviderCapability
    ) -> String {
        AnalysisConfigurationFingerprint.remote(
            configuration: configuration,
            capability: capability
        )
    }

    static func isSHA256(_ value: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "0123456789abcdef")
        return value.utf8.count == 64 && value.unicodeScalars.allSatisfy(allowed.contains)
    }

}
