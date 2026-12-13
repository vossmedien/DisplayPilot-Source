import Foundation
import RecorderCore
@preconcurrency import WhisperKit

public struct WhisperKitTranscriptionProvider: TranscriptionProvider, Sendable {
    public static let modelIdentifier = WhisperKitLocalModel.identifier
    public static let modelRevision = WhisperKitLocalModel.revision

    public let identity = AIProviderIdentity(
        kind: .whisperKit,
        displayName: "WhisperKit",
        capabilities: [.transcription],
        isLocal: true
    )

    private let engine: WhisperKitTranscriptionEngine
    private let vocabulary: [String]

    public init(modelDirectory: URL, vocabulary: [String] = []) {
        engine = WhisperKitTranscriptionEngine(modelDirectory: modelDirectory)
        self.vocabulary = AppleSpeechTranscriptionProvider.sanitizedContextualStrings(vocabulary)
    }

    public static func availability(
        modelDirectory: URL,
        languageCode: String
    ) -> LocalProviderAvailability {
        WhisperKitLocalModel.availability(in: modelDirectory, languageCode: languageCode)
    }

    public static func installModel(
        modelDirectory: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try await WhisperKitLocalModel.install(in: modelDirectory, progress: progress)
    }

    public func transcribe(_ chunk: AudioChunkDescriptor) async throws -> TranscriptionResult {
        guard FileManager.default.fileExists(atPath: chunk.fileURL.path) else {
            throw RecorderAIError.invalidConfiguration("Audio chunk is missing")
        }
        let output = try await engine.transcribe(
            audioURL: chunk.fileURL,
            languageCode: chunk.languageCode
        )
        let segments = try Self.validatedSegments(
            makeSegments(output, chunk: chunk),
            within: chunk.range
        )
        return TranscriptionResult(
            segments: segments,
            provenance: AnalysisProvenance(
                provider: identity.kind.rawValue,
                model: Self.modelIdentifier,
                promptVersion: "whisperkit-large-v3-word-timestamps-v3",
                schemaVersion: 1,
                language: chunk.languageCode,
                processedRange: chunk.range
            )
        )
    }

    static func validatedSegments(
        _ segments: [TranscriptSegment],
        within range: MillisecondRange
    ) throws -> [TranscriptSegment] {
        // A bounded chunk can legitimately contain only silence. Treat that as
        // an empty result so the resumable job can advance past the chunk while
        // still validating every non-empty provider result strictly.
        try AnalysisResultValidator.validateTranscript(segments, within: range.endMs)
        return segments
    }

    private func makeSegments(
        _ output: WhisperRecognitionOutput,
        chunk: AudioChunkDescriptor
    ) -> [TranscriptSegment] {
        let timedRuns = output.words.compactMap { word -> TimedSpeechRun? in
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let start = Self.absoluteMilliseconds(word.startSeconds, chunk: chunk)
            let end = Self.absoluteMilliseconds(word.endSeconds, chunk: chunk)
            guard end > start else { return nil }
            return TimedSpeechRun(
                text: text,
                startMs: start,
                endMs: end,
                confidence: Double(word.probability)
            )
        }
        let cues = AppleSpeechTranscriptionProvider.captionCues(from: timedRuns)
        let namespace = UUID(uuidString: "ff6fbdab-bf72-5880-b6c5-240f92ba3809")!
        var candidates: [(startMs: Int64, endMs: Int64, text: String, confidence: Double?)]

        if !cues.isEmpty {
            candidates = cues.map {
                (
                    $0.startMs,
                    $0.endMs,
                    LocalTranscriptVocabularyCorrector.correct($0.text, vocabulary: vocabulary),
                    $0.confidence
                )
            }
        } else {
            candidates = output.segments.compactMap { segment in
                let text = LocalTranscriptVocabularyCorrector.correct(
                    segment.text.trimmingCharacters(in: .whitespacesAndNewlines),
                    vocabulary: vocabulary
                )
                let start = Self.absoluteMilliseconds(segment.startSeconds, chunk: chunk)
                let end = Self.absoluteMilliseconds(segment.endSeconds, chunk: chunk)
                guard !text.isEmpty, end > start else { return nil }
                return (start, end, text, nil)
            }
        }

        let sorted = candidates.sorted {
            if $0.startMs != $1.startMs { return $0.startMs < $1.startMs }
            return $0.endMs < $1.endMs
        }
        var previousEnd = chunk.range.startMs
        var segments: [TranscriptSegment] = []
        for (index, candidate) in sorted.enumerated() {
            let start = max(candidate.startMs, previousEnd)
            guard candidate.endMs > start else { continue }
            previousEnd = candidate.endMs
            segments.append(TranscriptSegment(
                id: StableUUID.derived(
                    from: namespace,
                    discriminator: "\(chunk.fileURL.lastPathComponent):\(chunk.range.startMs):\(index):\(start):\(candidate.endMs)"
                ),
                startMs: start,
                endMs: candidate.endMs,
                text: candidate.text,
                confidence: candidate.confidence
            ))
        }
        return segments
    }

    private static func absoluteMilliseconds(
        _ seconds: Float,
        chunk: AudioChunkDescriptor
    ) -> Int64 {
        let relative = Int64((Double(seconds) * 1_000).rounded())
        return min(max(chunk.range.startMs + relative, chunk.range.startMs), chunk.range.endMs)
    }
}

private actor WhisperKitTranscriptionEngine {
    private let modelDirectory: URL
    private var pipeline: WhisperKit?

    init(modelDirectory: URL) {
        self.modelDirectory = modelDirectory
    }

    func transcribe(
        audioURL: URL,
        languageCode: String
    ) async throws -> WhisperRecognitionOutput {
        try Task.checkCancellation()
        let pipeline = try await loadedPipeline()
        let cancellation = WhisperCancellationProbe()
        let options = DecodingOptions(
            language: Self.languageCode(from: languageCode),
            temperatureFallbackCount: 2,
            skipSpecialTokens: true,
            wordTimestamps: true,
            concurrentWorkerCount: 2,
            chunkingStrategy: .vad
        )
        let inputOptions = AudioInputOptions(
            channelMode: .sumChannels(nil),
            audioLoadingMode: .incremental(
                chunkDurationSeconds: 120,
                maxBufferedChunks: 2
            )
        )
        let output: WhisperRecognitionOutput
        do {
            let results = try await withTaskCancellationHandler {
                try await pipeline.transcribe(
                    audioPath: audioURL.path,
                    audioInputOptions: inputOptions,
                    decodeOptions: options
                ) { _ in
                    cancellation.shouldContinue
                }
            } onCancel: {
                cancellation.cancel()
            }
            let recognizedSegments = results.flatMap { result in
                result.segments.map { segment in
                    WhisperRecognizedSegment(
                        text: segment.text,
                        startSeconds: segment.start,
                        endSeconds: segment.end
                    )
                }
            }
            let recognizedWords = results.flatMap { result in
                result.segments.flatMap { segment in
                    (segment.words ?? []).map { word in
                        WhisperRecognizedWord(
                            text: word.word,
                            startSeconds: word.start,
                            endSeconds: word.end,
                            probability: word.probability
                        )
                    }
                }
            }
            output = WhisperRecognitionOutput(
                words: recognizedWords,
                segments: recognizedSegments
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw RecorderAIError.malformedProviderResponse
        }
        try Task.checkCancellation()
        return output
    }

    private func loadedPipeline() async throws -> WhisperKit {
        if let pipeline { return pipeline }
        let modelFolder = try WhisperKitLocalModel.validateInstalledModel(in: modelDirectory)
        let config = WhisperKitConfig(
            downloadBase: modelDirectory,
            modelRepo: WhisperKitLocalModel.repository,
            modelFolder: modelFolder.path,
            tokenizerFolder: modelDirectory,
            verbose: false,
            prewarm: true,
            load: true,
            download: false
        )
        do {
            let pipeline = try await WhisperKit(config)
            self.pipeline = pipeline
            return pipeline
        } catch {
            throw RecorderAIError.modelUnavailable
        }
    }

    private static func languageCode(from identifier: String) -> String {
        identifier
            .split(whereSeparator: { $0 == "-" || $0 == "_" })
            .first
            .map(String.init)?
            .lowercased() ?? "de"
    }
}

private struct WhisperRecognitionOutput: Sendable {
    var words: [WhisperRecognizedWord]
    var segments: [WhisperRecognizedSegment]
}

private struct WhisperRecognizedWord: Sendable {
    var text: String
    var startSeconds: Float
    var endSeconds: Float
    var probability: Float
}

private struct WhisperRecognizedSegment: Sendable {
    var text: String
    var startSeconds: Float
    var endSeconds: Float
}

private final class WhisperCancellationProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var isCancelled = false

    var shouldContinue: Bool {
        lock.withLock { !isCancelled }
    }

    func cancel() {
        lock.withLock { isCancelled = true }
    }
}
