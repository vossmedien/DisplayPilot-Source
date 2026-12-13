import CryptoKit
import Foundation
import LicenseCore
import RecorderAI
import RecorderCore
@preconcurrency import Speech

extension RecorderAIStore {
    func transcriptionConfiguration() throws -> (
        provider: any TranscriptionProvider,
        kind: AIProviderKind,
        model: String,
        configurationFingerprint: String
    ) {
        switch settings.transcriptionProvider {
        case .whisperKit:
            guard let whisperModelDirectory else {
                throw RecorderAIError.invalidConfiguration("Der lokale WhisperKit-Modellordner ist nicht verfügbar.")
            }
            let vocabulary = AppleSpeechTranscriptionProvider.contextualStrings(
                from: settings.resolvedTranscriptGlossary
            )
            let model = "WhisperKit.\(WhisperKitTranscriptionProvider.modelIdentifier)@\(WhisperKitTranscriptionProvider.modelRevision)"
            return (
                WhisperKitTranscriptionProvider(
                    modelDirectory: whisperModelDirectory,
                    vocabulary: vocabulary
                ),
                .whisperKit,
                model,
                AnalysisConfigurationFingerprint.local(
                    providerKind: .whisperKit,
                    model: model,
                    capability: .transcription,
                    configuration: vocabulary.joined(separator: "\u{001f}")
                )
            )
        case .appleSpeech:
            let contextualStrings = AppleSpeechTranscriptionProvider.contextualStrings(
                from: settings.resolvedTranscriptGlossary
            )
            let model = "SpeechTranscriber.contextual-v2"
            return (
                AppleSpeechTranscriptionProvider(contextualStrings: contextualStrings),
                .appleSpeech,
                model,
                AnalysisConfigurationFingerprint.local(
                    providerKind: .appleSpeech,
                    model: model,
                    capability: .transcription,
                    configuration: contextualStrings.joined(separator: "\u{001f}")
                )
            )
        case .openAI, .openAICompatible:
            let configuration = try remoteConfiguration(for: .transcription)
            return (
                try OpenAITranscriptionProvider(
                    configuration: configuration,
                    secretProvider: secretStore
                ),
                configuration.identity.kind,
                configuration.model,
                AnalysisConfigurationFingerprint.remote(
                    configuration: configuration,
                    capability: .transcription
                )
            )
        }
    }

    func contentConfiguration() throws -> (
        provider: any ContentAnalysisProvider,
        kind: AIProviderKind,
        model: String,
        configurationFingerprint: String
    ) {
        switch settings.contentProvider {
        case .appleFoundationModels:
            let model = "SystemLanguageModel.default"
            return (
                AppleFoundationModelsContentProvider(),
                .appleFoundationModels,
                model,
                AnalysisConfigurationFingerprint.local(
                    providerKind: .appleFoundationModels,
                    model: model,
                    capability: .contentAnalysis
                )
            )
        case .openAI, .anthropic, .openAICompatible:
            let configuration = try remoteConfiguration(for: .contentAnalysis)
            return (
                try RemoteContentAnalysisProvider(
                    configuration: configuration,
                    secretProvider: secretStore
                ),
                configuration.identity.kind,
                configuration.model,
                AnalysisConfigurationFingerprint.remote(
                    configuration: configuration,
                    capability: .contentAnalysis
                )
            )
        }
    }

    func remoteConfiguration(for capability: AIProviderCapability) throws -> RemoteProviderConfiguration {
        let providerKind: AIProviderKind
        let providerName: String
        let endpointString: String
        let model: String
        let textStyle: RemoteTextAPIStyle?
        if capability == .transcription {
            providerKind = settings.transcriptionProvider.providerKind
            providerName = settings.transcriptionProvider.title
            endpointString = settings.transcriptionEndpoint
            model = settings.transcriptionModel
            textStyle = nil
        } else {
            providerKind = settings.contentProvider.providerKind
            providerName = settings.contentProvider.title
            endpointString = settings.contentEndpoint
            model = settings.contentModel
            textStyle = switch settings.contentProvider {
            case .anthropic: .anthropicMessages
            case .openAICompatible: .openAIChatCompletions
            default: .openAIResponses
            }
        }
        guard providerKind != .appleSpeech, providerKind != .appleFoundationModels,
              let endpoint = URL(string: endpointString)
        else { throw RecorderAIError.invalidConfiguration("Für den Cloud-Provider fehlt ein gültiger Endpoint.") }
        let identity = AIProviderIdentity(
            kind: providerKind,
            displayName: providerName,
            capabilities: [capability],
            isLocal: false
        )
        return try RemoteProviderConfiguration(
            identity: identity,
            baseURL: endpoint,
            model: model,
            secretReference: secretReference(for: capability),
            textAPIStyle: textStyle
        )
    }

    func secretReference(for capability: AIProviderCapability) throws -> KeychainSecretReference {
        let provider = capability == .transcription
            ? settings.transcriptionProvider.providerKind.rawValue
            : settings.contentProvider.providerKind.rawValue
        return try KeychainSecretReference(
            service: Self.keychainService,
            account: "\(capability.rawValue).\(provider)"
        )
    }

}
