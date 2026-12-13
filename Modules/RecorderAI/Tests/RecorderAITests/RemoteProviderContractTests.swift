import Foundation
import RecorderAI
import RecorderCore
import Testing

@Suite("Remote provider contracts")
struct RemoteProviderContractTests {
    @Test("OpenAI transcription streams multipart audio and maps timestamps")
    func openAITranscription() async throws {
        let audioURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).wav")
        try Data(repeating: 0x2a, count: 4_096).write(to: audioURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let transport = CapturingAITransport(responses: [AIHTTPResponse(
            statusCode: 200,
            body: Data(#"{"text":"Hallo Welt","segments":[{"start":0.25,"end":1.5,"text":"Hallo Welt"}]}"#.utf8)
        )])
        let provider = try OpenAITranscriptionProvider(
            configuration: try remoteConfiguration(
                kind: .openAI,
                capabilities: [.transcription, .contentAnalysis],
                baseURL: "https://api.openai.com/v1",
                model: "fixture-transcribe"
            ),
            secretProvider: FixtureSecretProvider(),
            transport: transport
        )
        let result = try await provider.transcribe(AudioChunkDescriptor(
            range: try MillisecondRange(startMs: 10_000, endMs: 20_000),
            fileURL: audioURL,
            languageCode: "de-DE",
            source: .microphone
        ))
        #expect(result.segments.count == 1)
        #expect(result.segments[0].startMs == 10_250)
        #expect(result.segments[0].endMs == 11_500)
        #expect(result.provenance.model == "fixture-transcribe")

        let requests = await transport.recordedRequests()
        #expect(requests.count == 1)
        #expect(requests[0].url.path == "/v1/audio/transcriptions")
        #expect(requests[0].description.contains("<redacted>"))
        if case .file(let bodyURL) = requests[0].body {
            #expect(!FileManager.default.fileExists(atPath: bodyURL.path))
        } else {
            Issue.record("Expected a file-backed multipart request")
        }
    }

    @Test("OpenAI transcription rejects invalid or overlapping provider timestamps")
    func openAITranscriptionRejectsMalformedTimestamps() async throws {
        let audioURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).wav")
        try Data(repeating: 0x2a, count: 4_096).write(to: audioURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let responseBodies = [
            #"{"text":"negativ","segments":[{"start":-1,"end":1,"text":"negativ"}]}"#,
            #"{"text":"verkehrt","segments":[{"start":2,"end":1,"text":"verkehrt"}]}"#,
            #"{"text":"zu lang","segments":[{"start":0,"end":12,"text":"zu lang"}]}"#,
            #"{"text":"overflow","segments":[{"start":0,"end":1e20,"text":"overflow"}]}"#,
            #"{"text":"überlappt","segments":[{"start":0,"end":2,"text":"eins"},{"start":1,"end":3,"text":"zwei"}]}"#
        ]

        for body in responseBodies {
            let transport = CapturingAITransport(responses: [AIHTTPResponse(
                statusCode: 200,
                body: Data(body.utf8)
            )])
            let provider = try OpenAITranscriptionProvider(
                configuration: try remoteConfiguration(
                    kind: .openAI,
                    capabilities: [.transcription],
                    baseURL: "https://api.openai.com/v1",
                    model: "fixture-transcribe"
                ),
                secretProvider: FixtureSecretProvider(),
                transport: transport
            )
            await #expect(throws: RecorderAIError.malformedProviderResponse) {
                _ = try await provider.transcribe(AudioChunkDescriptor(
                    range: try MillisecondRange(startMs: 10_000, endMs: 20_000),
                    fileURL: audioURL,
                    languageCode: "de-DE",
                    source: .microphone
                ))
            }
        }
    }

    @Test("OpenAI Responses requests strict structured output and no retention")
    func openAIResponses() async throws {
        let responseText = #"{"chapters":[{"startMs":0,"endMs":5000,"title":"Start","summary":"Einführung","keywords":["Test"]}]}"#
        let envelope = try JSONSerialization.data(withJSONObject: [
            "output": [["content": [["type": "output_text", "text": responseText]]]]
        ])
        let transport = CapturingAITransport(responses: [.init(statusCode: 200, body: envelope)])
        let provider = try RemoteContentAnalysisProvider(
            configuration: try remoteConfiguration(
                kind: .openAI,
                capabilities: [.contentAnalysis],
                baseURL: "https://api.openai.com/v1",
                model: "fixture-content"
            ),
            secretProvider: FixtureSecretProvider(),
            transport: transport
        )
        let result = try await provider.analyze(try analysisRequest())
        #expect(result.chapters.map(\.title) == ["Start"])

        let requests = await transport.recordedRequests()
        #expect(requests.count == 1)
        #expect(requests[0].url.path == "/v1/responses")
        let body = try #require(requestData(requests[0]))
        let root = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(root["store"] as? Bool == false)
        let text = try #require(root["text"] as? [String: Any])
        let format = try #require(text["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        #expect(format["strict"] as? Bool == true)
    }

    @Test("Anthropic receives content text only and is never used for transcription")
    func anthropicMessages() async throws {
        let content = #"{"chapters":[{"startMs":0,"endMs":5000,"title":"Start","summary":"Einführung","keywords":[]}]}"#
        let envelope = try JSONSerialization.data(withJSONObject: [
            "content": [["type": "text", "text": content]]
        ])
        let transport = CapturingAITransport(responses: [.init(statusCode: 200, body: envelope)])
        let provider = try RemoteContentAnalysisProvider(
            configuration: try remoteConfiguration(
                kind: .anthropic,
                capabilities: [.contentAnalysis],
                baseURL: "https://api.anthropic.com/v1",
                model: "fixture-claude"
            ),
            secretProvider: FixtureSecretProvider(),
            transport: transport
        )
        _ = try await provider.analyze(try analysisRequest())
        let requests = await transport.recordedRequests()
        #expect(requests.map(\.url.path) == ["/v1/messages"])
        #expect(requests[0].headers["anthropic-version"] == "2023-06-01")
        #expect(!requests[0].headers.keys.contains("Authorization"))
    }

    @Test("Provider failures are fail-closed with exactly one request and no fallback")
    func noAutomaticFallback() async throws {
        let transport = CapturingAITransport(responses: [.init(statusCode: 503, body: Data())])
        let provider = try RemoteContentAnalysisProvider(
            configuration: try remoteConfiguration(
                kind: .openAICompatible,
                capabilities: [.contentAnalysis],
                baseURL: "http://localhost:11434/v1",
                model: "fixture-local"
            ),
            secretProvider: FixtureSecretProvider(),
            transport: transport
        )
        await #expect(throws: RecorderAIError.providerFailure(statusCode: 503)) {
            _ = try await provider.analyze(try analysisRequest())
        }
        let requestCount = await transport.requestCount()
        #expect(requestCount == 1)
    }

    private func remoteConfiguration(
        kind: AIProviderKind,
        capabilities: Set<AIProviderCapability>,
        baseURL: String,
        model: String
    ) throws -> RemoteProviderConfiguration {
        try RemoteProviderConfiguration(
            identity: AIProviderIdentity(
                kind: kind,
                displayName: "Fixture",
                capabilities: capabilities,
                isLocal: false
            ),
            baseURL: URL(string: baseURL)!,
            model: model,
            secretReference: KeychainSecretReference(
                service: "de.vossmedien.displaypilot.ai.tests",
                account: kind.rawValue
            )
        )
    }

    private func analysisRequest() throws -> ContentAnalysisRequest {
        ContentAnalysisRequest(
            transcript: [TranscriptSegment(startMs: 0, endMs: 5_000, text: "Willkommen zum synthetischen Test.")],
            projectDurationMs: 5_000,
            languageCode: "de-DE",
            requestedRange: try MillisecondRange(startMs: 0, endMs: 5_000),
            promptSchemaVersion: "chapter-v1"
        )
    }

    private func requestData(_ request: AIHTTPRequest) -> Data? {
        if case .data(let data) = request.body { data } else { nil }
    }
}

private struct FixtureSecretProvider: AISecretProviding {
    func secret(for reference: KeychainSecretReference) async throws -> SensitiveString {
        try SensitiveString("synthetic-provider-token")
    }
}

private actor CapturingAITransport: AIHTTPTransport {
    private var responses: [AIHTTPResponse]
    private var requests: [AIHTTPRequest] = []

    init(responses: [AIHTTPResponse]) {
        self.responses = responses
    }

    func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse {
        requests.append(request)
        guard !responses.isEmpty else { throw RecorderAIError.malformedProviderResponse }
        return responses.removeFirst()
    }

    func recordedRequests() -> [AIHTTPRequest] { requests }
    func requestCount() -> Int { requests.count }
}
