import Foundation
import RecorderAI
import Testing

@Suite("Provider selection and endpoint security")
struct EndpointAndProviderTests {
    @Test("HTTPS is required except for literal loopback hosts")
    func endpointSecurity() throws {
        #expect(try AIEndpointPolicy.validatedBaseURL(URL(string: "https://api.openai.com/v1/")!).absoluteString == "https://api.openai.com/v1")
        #expect(try AIEndpointPolicy.validatedBaseURL(URL(string: "http://localhost:11434/v1")!).host == "localhost")
        #expect(try AIEndpointPolicy.validatedBaseURL(URL(string: "http://127.0.0.1:1234/v1")!).host == "127.0.0.1")
        #expect(throws: RecorderAIError.self) {
            _ = try AIEndpointPolicy.validatedBaseURL(URL(string: "http://api.example.test/v1")!)
        }
        #expect(throws: RecorderAIError.self) {
            _ = try AIEndpointPolicy.validatedBaseURL(URL(string: "https://key@example.test/v1")!)
        }
    }

    @Test("Anthropic is content analysis, never speech to text")
    func anthropicCapabilities() throws {
        let identity = AIProviderIdentity(
            kind: .anthropic,
            displayName: "Anthropic",
            capabilities: [.contentAnalysis],
            isLocal: false
        )
        try ProviderSelectionPolicy.validate(identity: identity, for: .contentAnalysis)
        #expect(throws: RecorderAIError.undeclaredCapability("transcription")) {
            try ProviderSelectionPolicy.validate(identity: identity, for: .transcription)
        }
    }

    @Test("Compatible providers expose transcription only when explicitly declared")
    func compatibleCapabilityDeclaration() throws {
        let key = try KeychainSecretReference(service: "de.vossmedien.displaypilot.ai", account: "compatible-fixture")
        let configuration = try RemoteProviderConfiguration(
            identity: AIProviderIdentity(
                kind: .openAICompatible,
                displayName: "Local gateway",
                capabilities: [.contentAnalysis],
                isLocal: false
            ),
            baseURL: URL(string: "http://localhost:11434/v1")!,
            model: "local-model",
            secretReference: key
        )
        #expect(throws: RecorderAIError.undeclaredCapability("transcription")) {
            try configuration.require(.transcription)
        }
        #expect(try CloudProcessingDisclosure(
            configuration: configuration,
            capability: .contentAnalysis,
            transmittedDataDescription: "Transcript text"
        ).model == "local-model")
    }

    @Test("Serialized configuration contains references but never secret material")
    func noSecretMaterialInConfiguration() throws {
        let configuration = try RemoteProviderConfiguration(
            identity: AIProviderIdentity(
                kind: .openAI,
                displayName: "OpenAI",
                capabilities: [.transcription, .contentAnalysis],
                isLocal: false
            ),
            baseURL: URL(string: "https://api.openai.com/v1")!,
            model: "fixture-model",
            secretReference: try KeychainSecretReference(
                service: "de.vossmedien.displaypilot.ai",
                account: "openai"
            )
        )
        let serialized = String(decoding: try JSONEncoder().encode(configuration), as: UTF8.self)
        #expect(serialized.contains("de.vossmedien.displaypilot.ai"))
        #expect(!serialized.contains("sk-"))
        #expect(!serialized.lowercased().contains("apikey"))
    }
}
