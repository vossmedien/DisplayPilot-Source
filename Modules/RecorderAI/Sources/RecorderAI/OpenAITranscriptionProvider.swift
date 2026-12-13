import Foundation
import RecorderCore

public struct OpenAITranscriptionProvider: TranscriptionProvider, Sendable {
    public let configuration: RemoteProviderConfiguration
    private let secretProvider: any AISecretProviding
    private let transport: any AIHTTPTransport

    public init(
        configuration: RemoteProviderConfiguration,
        secretProvider: any AISecretProviding,
        transport: any AIHTTPTransport = URLSessionAIHTTPTransport()
    ) throws {
        guard configuration.identity.kind == .openAI || configuration.identity.kind == .openAICompatible else {
            throw RecorderAIError.invalidConfiguration("OpenAI transcription provider kind is invalid")
        }
        try configuration.require(.transcription)
        self.configuration = configuration
        self.secretProvider = secretProvider
        self.transport = transport
    }

    public var identity: AIProviderIdentity { configuration.identity }

    public func transcribe(_ chunk: AudioChunkDescriptor) async throws -> TranscriptionResult {
        guard FileManager.default.fileExists(atPath: chunk.fileURL.path) else {
            throw RecorderAIError.invalidConfiguration("Audio chunk is missing")
        }
        let multipart = try MultipartFileBuilder()
        defer { try? FileManager.default.removeItem(at: multipart.fileURL) }
        try multipart.write(
            fields: [
                ("model", configuration.model),
                ("response_format", "verbose_json"),
                ("timestamp_granularities[]", "segment"),
                ("language", normalizedLanguage(chunk.languageCode))
            ],
            fileField: "file",
            sourceURL: chunk.fileURL,
            fileName: chunk.fileURL.lastPathComponent,
            mimeType: mimeType(for: chunk.fileURL.pathExtension)
        )
        let secret = try await secretProvider.secret(for: configuration.secretReference)
        return try await secret.withValue { value in
            try await executeRequest(secret: value, chunk: chunk, multipart: multipart)
        }
    }

    private func executeRequest(
        secret: String,
        chunk: AudioChunkDescriptor,
        multipart: MultipartFileBuilder
    ) async throws -> TranscriptionResult {
        let endpoint = try AIEndpointPolicy.endpoint(baseURL: configuration.baseURL, path: "audio/transcriptions")
        let response = try await transport.send(AIHTTPRequest(
            url: endpoint,
            method: "POST",
            headers: [
                "Accept": "application/json",
                "Authorization": "Bearer \(secret)",
                "Content-Type": multipart.contentType
            ],
            body: .file(multipart.fileURL)
        ))
        try AIHTTPResponsePolicy.requireSuccess(response)
        let decoded = try JSONDecoder().decode(OpenAITranscriptionResponse.self, from: response.body)
        let segments = try makeSegments(decoded, chunk: chunk)
        return TranscriptionResult(
            segments: segments,
            provenance: AnalysisProvenance(
                provider: configuration.identity.kind.rawValue,
                model: configuration.model,
                promptVersion: "audio-transcription-v1",
                schemaVersion: 1,
                language: chunk.languageCode,
                processedRange: chunk.range
            )
        )
    }

    private func makeSegments(
        _ response: OpenAITranscriptionResponse,
        chunk: AudioChunkDescriptor
    ) throws -> [TranscriptSegment] {
        let rawSegments: [OpenAITranscriptionResponse.Segment]
        if let provided = response.segments, !provided.isEmpty {
            rawSegments = provided
        } else {
            rawSegments = [.init(start: 0, end: Double(chunk.range.durationMs) / 1_000, text: response.text)]
        }
        let namespace = UUID(uuidString: "665f73e3-5a85-56d4-91f8-d1ffc85be4e1")!
        do {
            let segments = try rawSegments.enumerated().map { index, item in
                let relativeRange = try Self.validatedRelativeRange(
                    startSeconds: item.start,
                    endSeconds: item.end,
                    chunkDurationMs: chunk.range.durationMs
                )
                let start = chunk.range.startMs + relativeRange.startMs
                let end = chunk.range.startMs + relativeRange.endMs
                let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { throw RecorderAIError.malformedProviderResponse }
                return TranscriptSegment(
                    id: StableUUID.derived(
                        from: namespace,
                        discriminator: "\(chunk.fileURL.lastPathComponent):\(chunk.range.startMs):\(index):\(start):\(end)"
                    ),
                    startMs: start,
                    endMs: end,
                    text: text
                )
            }
            try AnalysisResultValidator.validateTranscript(segments, within: chunk.range.endMs)
            return segments
        } catch {
            throw RecorderAIError.malformedProviderResponse
        }
    }

    private static func validatedRelativeRange(
        startSeconds: Double,
        endSeconds: Double,
        chunkDurationMs: Int64
    ) throws -> MillisecondRange {
        let startMs = try milliseconds(startSeconds)
        let endMs = try milliseconds(endSeconds)
        let toleranceMs: Int64 = 100
        let (maximumEndMs, overflow) = chunkDurationMs.addingReportingOverflow(toleranceMs)
        guard startMs >= -toleranceMs,
              !overflow,
              endMs <= maximumEndMs,
              endMs > startMs
        else { throw RecorderAIError.malformedProviderResponse }
        let boundedStart = max(0, startMs)
        let boundedEnd = min(chunkDurationMs, endMs)
        guard boundedEnd > boundedStart else { throw RecorderAIError.malformedProviderResponse }
        return try MillisecondRange(startMs: boundedStart, endMs: boundedEnd)
    }

    private static func milliseconds(_ seconds: Double) throws -> Int64 {
        let milliseconds = seconds * 1_000
        guard seconds.isFinite,
              milliseconds > Double(Int64.min),
              milliseconds < Double(Int64.max)
        else { throw RecorderAIError.malformedProviderResponse }
        return Int64(milliseconds.rounded())
    }

    private func normalizedLanguage(_ value: String) -> String {
        String(value.split(separator: "-").first ?? Substring(value)).lowercased()
    }

    private func mimeType(for pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "wav": "audio/wav"
        case "mp3": "audio/mpeg"
        case "mp4", "m4a": "audio/mp4"
        case "ogg": "audio/ogg"
        case "webm": "audio/webm"
        case "flac": "audio/flac"
        default: "application/octet-stream"
        }
    }
}

private struct OpenAITranscriptionResponse: Decodable {
    struct Segment: Decodable {
        var start: Double
        var end: Double
        var text: String
    }

    var text: String
    var segments: [Segment]?
}
