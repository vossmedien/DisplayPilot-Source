import CryptoKit
import Foundation
import LicenseCore
import RecorderAI
import RecorderCore
@preconcurrency import Speech

extension RecorderAIStore {
    static func mergeTranscript(
        confirmed: [TranscriptSegment],
        incoming: [TranscriptSegment],
        confirmedThroughMs: Int64,
        extendingThroughMs: Int64
    ) throws -> [TranscriptSegment] {
        try TranscriptCheckpointMerger.extending(
            confirmed: confirmed,
            confirmedThroughMs: confirmedThroughMs,
            with: incoming,
            through: extendingThroughMs
        )
    }

    static func saveChapterCheckpoint(
        _ checkpoint: RecorderChapterJobCheckpoint,
        to url: URL
    ) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(checkpoint)
        guard (1 ... AnalysisCheckpointStore.maximumCheckpointBytes).contains(data.count) else {
            throw RecorderAIError.invalidCheckpoint("Chapter checkpoint exceeds the supported size")
        }
        let directoryURL = url.deletingLastPathComponent()
        try ensureCheckpointDirectory(directoryURL)
        if FileManager.default.fileExists(atPath: url.path) {
            try requireRegularCheckpointFile(url)
        }
        try data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUnlessOpen]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func loadChapterCheckpoint(from url: URL) throws -> RecorderChapterJobCheckpoint {
        do {
            let values = try url.resourceValues(forKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ])
            guard values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  let size = values.fileSize,
                  (1 ... AnalysisCheckpointStore.maximumCheckpointBytes).contains(size)
            else { throw RecorderAIError.invalidCheckpoint("Chapter checkpoint file is unsafe") }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(
                RecorderChapterJobCheckpoint.self,
                from: Data(contentsOf: url, options: .mappedIfSafe)
            )
        } catch let error as RecorderAIError {
            throw error
        } catch {
            throw RecorderAIError.invalidCheckpoint("Chapter checkpoint could not be decoded")
        }
    }

    static func removeChapterCheckpoint(from url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try requireRegularCheckpointFile(url)
        try FileManager.default.removeItem(at: url)
    }

    private static func ensureCheckpointDirectory(_ directoryURL: URL) throws {
        if FileManager.default.fileExists(atPath: directoryURL.path) {
            let values = try directoryURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw RecorderAIError.invalidCheckpoint("Checkpoint directory is unsafe")
            }
        } else {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directoryURL.path)
    }

    private static func requireRegularCheckpointFile(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw RecorderAIError.invalidCheckpoint("Checkpoint path is unsafe")
        }
    }

    static func message(for error: Error) -> String {
        let message: String
        switch error {
        case let error as RecorderAIError:
            switch error {
            case .invalidEndpoint: message = "Der Provider-Endpoint ist ungültig. Außerhalb von Loopback ist HTTPS erforderlich."
            case .undeclaredCapability(let detail): message = detail
            case .invalidConfiguration(let detail): message = detail
            case .invalidChunkPlan: message = "Die Aufnahme kann nicht in gültige Audioabschnitte aufgeteilt werden."
            case .invalidCheckpoint: message = "Der gespeicherte KI-Checkpoint ist ungültig."
            case .checkpointConfigurationMismatch: message = "Der Checkpoint gehört zu einer anderen Projekt- oder Providerkonfiguration. Verwirf ihn bewusst oder stelle die ursprüngliche Konfiguration wieder her."
            case .invalidAnalysisResult(let detail): message = detail
            case .authenticationFailed: message = "Die Provider-Authentifizierung ist fehlgeschlagen."
            case .modelUnavailable: message = "Das konfigurierte Modell ist nicht verfügbar."
            case .providerFailure(let statusCode): message = "Der Provider hat die Anfrage mit HTTP \(statusCode) abgelehnt."
            case .malformedProviderResponse: message = "Der Provider hat keine gültige, begrenzte Antwort geliefert."
            }
        default:
            message = error.localizedDescription
        }
        return PrivacyRedactor.redactSensitiveText(message)
    }
}
