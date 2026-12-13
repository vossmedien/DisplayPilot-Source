import Foundation
@preconcurrency import WhisperKit

/// Pinned, on-device speech model storage. Downloads are revision-pinned so a
/// resumable checkpoint can never silently continue with different weights.
enum WhisperKitLocalModel {
    static let identifier = "large-v3-v20240930_626MB"
    static let repository = "argmaxinc/whisperkit-coreml"
    static let revision = "0f63a7800b00dd0226abd051b906c246e1907482"
    static let tokenizerRepository = "openai/whisper-large-v3"
    static let vocabularyRevision = "06f233fe06e710322aca913c1bc4249a0d71fce1"

    static let modelFilePaths = [
        "config.json",
        "generation_config.json",
        "AudioEncoder.mlmodelc/analytics/coremldata.bin",
        "AudioEncoder.mlmodelc/coremldata.bin",
        "AudioEncoder.mlmodelc/metadata.json",
        "AudioEncoder.mlmodelc/model.mil",
        "AudioEncoder.mlmodelc/weights/weight.bin",
        "MelSpectrogram.mlmodelc/analytics/coremldata.bin",
        "MelSpectrogram.mlmodelc/coremldata.bin",
        "MelSpectrogram.mlmodelc/metadata.json",
        "MelSpectrogram.mlmodelc/model.mil",
        "MelSpectrogram.mlmodelc/weights/weight.bin",
        "TextDecoder.mlmodelc/analytics/coremldata.bin",
        "TextDecoder.mlmodelc/coremldata.bin",
        "TextDecoder.mlmodelc/metadata.json",
        "TextDecoder.mlmodelc/model.mil",
        "TextDecoder.mlmodelc/weights/weight.bin"
    ]
    static let tokenizerFilePaths = [
        "config.json",
        "tokenizer.json",
        "tokenizer_config.json"
    ]

    static func availability(
        in base: URL,
        languageCode: String
    ) -> LocalProviderAvailability {
        #if arch(arm64)
        let state: LocalProviderAvailabilityState = isInstalled(in: base)
            ? .available
            : .modelDownloadRequired
        #else
        let state: LocalProviderAvailabilityState = .deviceIneligible
        #endif
        return LocalProviderAvailability(
            state: state,
            provider: .whisperKit,
            languageCode: languageCode
        )
    }

    static func isInstalled(in base: URL) -> Bool {
        do {
            try validateModel(at: modelFolder(in: base))
            try validateTokenizer(in: base)
            return true
        } catch {
            return false
        }
    }

    static func install(
        in base: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        #if !arch(arm64)
        throw RecorderAIError.modelUnavailable
        #else
        do {
            try Task.checkCancellation()
            try FileManager.default.createDirectory(
                at: base,
                withIntermediateDirectories: true
            )

            if !isModelInstalled(in: base) {
                let hub = HubApiWrapper(downloadBase: base)
                let repository = HubApiWrapper.Repo(id: repository)
                let folderName = modelFolderName
                let snapshot = try await hub.snapshot(
                    from: repository,
                    revision: revision,
                    matching: ["\(folderName)/*"]
                ) { modelProgress in
                    progress(min(max(modelProgress.fractionCompleted, 0), 1) * 0.97)
                }
                try Task.checkCancellation()
                try validateModel(at: snapshot.appending(path: folderName, directoryHint: .isDirectory))
            } else {
                progress(0.97)
            }

            if !isTokenizerInstalled(in: base) {
                let hub = HubApiWrapper(downloadBase: base)
                _ = try await hub.snapshot(
                    from: HubApiWrapper.Repo(id: tokenizerRepository),
                    revision: vocabularyRevision,
                    matching: tokenizerFilePaths
                ) { tokenizerProgress in
                    let fraction = min(max(tokenizerProgress.fractionCompleted, 0), 1)
                    progress(0.97 + fraction * 0.03)
                }
            }
            try Task.checkCancellation()
            try validateModel(at: modelFolder(in: base))
            try validateTokenizer(in: base)
            progress(1)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw RecorderAIError.modelUnavailable
        }
        #endif
    }

    static func validateInstalledModel(in base: URL) throws -> URL {
        let model = modelFolder(in: base)
        try validateModel(at: model)
        try validateTokenizer(in: base)
        return model
    }

    static func modelFolder(in base: URL) -> URL {
        base
            .appending(path: "models/argmaxinc/whisperkit-coreml", directoryHint: .isDirectory)
            .appending(path: modelFolderName, directoryHint: .isDirectory)
    }

    private static var modelFolderName: String {
        "openai_whisper-\(identifier)"
    }

    private static func isModelInstalled(in base: URL) -> Bool {
        (try? validateModel(at: modelFolder(in: base))) != nil
    }

    private static func isTokenizerInstalled(in base: URL) -> Bool {
        (try? validateTokenizer(in: base)) != nil
    }

    private static func validateModel(at modelFolder: URL) throws {
        let metadataRoot = modelFolder.deletingLastPathComponent()
            .appending(path: ".cache/huggingface/download", directoryHint: .isDirectory)
            .appending(path: modelFolder.lastPathComponent, directoryHint: .isDirectory)
        try validateMetadata(
            contentRoot: modelFolder,
            metadataRoot: metadataRoot,
            paths: modelFilePaths,
            revision: revision
        )
    }

    private static func validateTokenizer(in base: URL) throws {
        let contentRoot = base
            .appending(path: "models/openai/whisper-large-v3", directoryHint: .isDirectory)
        let metadataRoot = contentRoot
            .appending(path: ".cache/huggingface/download", directoryHint: .isDirectory)
        try validateMetadata(
            contentRoot: contentRoot,
            metadataRoot: metadataRoot,
            paths: tokenizerFilePaths,
            revision: vocabularyRevision
        )
    }

    private static func validateMetadata(
        contentRoot: URL,
        metadataRoot: URL,
        paths: [String],
        revision: String
    ) throws {
        for path in paths {
            let content = contentRoot.appending(path: path)
            let metadata = metadataRoot.appending(path: "\(path).metadata")
            guard isRegularNonSymbolicFile(content),
                  isRegularNonSymbolicFile(metadata),
                  try metadataRevision(at: metadata) == revision
            else { throw RecorderAIError.modelUnavailable }
        }
    }

    private static func metadataRevision(at url: URL) throws -> String {
        let metadata = try String(contentsOf: url, encoding: .utf8)
        return metadata.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    }

    private static func isRegularNonSymbolicFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [
            .isRegularFileKey,
            .isSymbolicLinkKey
        ]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }
}
