import CryptoKit
import Foundation

/// Stable, secret-free identity for work that may be resumed after a restart.
/// A remote endpoint is part of the identity so results from two compatible
/// APIs cannot be merged merely because they expose the same model name.
public enum AnalysisConfigurationFingerprint {
    public static func local(
        providerKind: AIProviderKind,
        model: String,
        capability: AIProviderCapability,
        configuration: String = ""
    ) -> String {
        digest([
            "analysis-configuration-v2",
            "local",
            providerKind.rawValue,
            model,
            capability.rawValue,
            configuration,
            ""
        ])
    }

    public static func remote(
        configuration: RemoteProviderConfiguration,
        capability: AIProviderCapability
    ) -> String {
        let style = capability == .contentAnalysis
            ? configuration.effectiveTextAPIStyle.rawValue
            : ""
        return digest([
            "analysis-configuration-v2",
            "remote",
            configuration.identity.kind.rawValue,
            configuration.model,
            capability.rawValue,
            configuration.baseURL.absoluteString,
            style
        ])
    }

    private static func digest(_ components: [String]) -> String {
        let value = components.joined(separator: "\u{001f}")
        return SHA256.hash(data: Data(value.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

public struct KeychainSecretReference: Codable, Equatable, Hashable, Sendable {
    public var service: String
    public var account: String

    public init(service: String, account: String) throws {
        let service = service.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !service.isEmpty, !account.isEmpty, service.count <= 200, account.count <= 200 else {
            throw RecorderAIError.invalidConfiguration("Invalid Keychain reference")
        }
        self.service = service
        self.account = account
    }
}

public struct RemoteProviderConfiguration: Codable, Equatable, Sendable {
    public var identity: AIProviderIdentity
    public var baseURL: URL
    public var model: String
    public var secretReference: KeychainSecretReference
    public var textAPIStyle: RemoteTextAPIStyle?

    public init(
        identity: AIProviderIdentity,
        baseURL: URL,
        model: String,
        secretReference: KeychainSecretReference,
        textAPIStyle: RemoteTextAPIStyle? = nil
    ) throws {
        guard !identity.isLocal else {
            throw RecorderAIError.invalidConfiguration("Remote provider cannot be marked local")
        }
        self.identity = identity
        self.baseURL = try AIEndpointPolicy.validatedBaseURL(baseURL)
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty, model.count <= 200 else {
            throw RecorderAIError.invalidConfiguration("Invalid model name")
        }
        self.model = model
        self.secretReference = secretReference
        self.textAPIStyle = textAPIStyle
    }

    public func require(_ capability: AIProviderCapability) throws {
        guard identity.capabilities.contains(capability) else {
            throw RecorderAIError.undeclaredCapability(capability.rawValue)
        }
    }
}

public struct CloudProcessingDisclosure: Codable, Equatable, Sendable {
    public var providerName: String
    public var endpoint: URL
    public var model: String
    public var capability: AIProviderCapability
    public var transmittedDataDescription: String

    public init(
        configuration: RemoteProviderConfiguration,
        capability: AIProviderCapability,
        transmittedDataDescription: String
    ) throws {
        try configuration.require(capability)
        self.providerName = configuration.identity.displayName
        self.endpoint = configuration.baseURL
        self.model = configuration.model
        self.capability = capability
        self.transmittedDataDescription = transmittedDataDescription
    }
}

public enum ProviderSelectionPolicy {
    public static func validate(
        identity: AIProviderIdentity,
        for capability: AIProviderCapability
    ) throws {
        guard identity.capabilities.contains(capability) else {
            throw RecorderAIError.undeclaredCapability(capability.rawValue)
        }
    }

    public static func defaultLocalProvider(for capability: AIProviderCapability) -> AIProviderKind {
        capability == .transcription ? .whisperKit : .appleFoundationModels
    }
}
