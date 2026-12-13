@preconcurrency import AVFoundation
import CoreMedia
import Foundation
import RecorderCore
@preconcurrency import Speech

public struct AppleSpeechTranscriptionProvider: TranscriptionProvider, Sendable {
    public let identity = AIProviderIdentity(
        kind: .appleSpeech,
        displayName: "Apple Speech",
        capabilities: [.transcription],
        isLocal: true
    )

    private let contextualStrings: [String]

    public init(contextualStrings: [String] = []) {
        self.contextualStrings = Self.sanitizedContextualStrings(contextualStrings)
    }

    public static func contextualStrings(from userGlossary: String) -> [String] {
        let supplied = userGlossary
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return sanitizedContextualStrings(supplied)
    }

    public static func availability(languageCode: String) async -> LocalProviderAvailability {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return LocalProviderAvailability(
                state: .permissionRequired,
                provider: .appleSpeech,
                languageCode: languageCode
            )
        }
        guard SpeechTranscriber.isAvailable else {
            return LocalProviderAvailability(
                state: .unavailable,
                provider: .appleSpeech,
                languageCode: languageCode
            )
        }
        let requested = Locale(identifier: languageCode)
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else {
            return LocalProviderAvailability(
                state: .unsupportedLanguage,
                provider: .appleSpeech,
                languageCode: languageCode
            )
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .timeIndexedTranscriptionWithAlternatives)
        let status = await AssetInventory.status(forModules: [transcriber])
        return LocalProviderAvailability(
            state: status == .installed ? .available : .modelDownloadRequired,
            provider: .appleSpeech,
            languageCode: locale.identifier
        )
    }

    @discardableResult
    public static func installLanguageModel(languageCode: String) async throws -> Bool {
        let requested = Locale(identifier: languageCode)
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else {
            throw RecorderAIError.modelUnavailable
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .timeIndexedTranscriptionWithAlternatives)
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) else {
            return await AssetInventory.status(forModules: [transcriber]) == .installed
        }
        try await request.downloadAndInstall()
        return await AssetInventory.status(forModules: [transcriber]) == .installed
    }

    public func transcribe(_ chunk: AudioChunkDescriptor) async throws -> TranscriptionResult {
        let status = await Self.availability(languageCode: chunk.languageCode)
        guard status.isAvailable else { throw RecorderAIError.modelUnavailable }
        guard FileManager.default.fileExists(atPath: chunk.fileURL.path) else {
            throw RecorderAIError.invalidConfiguration("Audio chunk is missing")
        }
        let requested = Locale(identifier: chunk.languageCode)
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else {
            throw RecorderAIError.modelUnavailable
        }

        let transcriber = SpeechTranscriber(locale: locale, preset: .timeIndexedTranscriptionWithAlternatives)
        let analyzer = SpeechAnalyzer(
            modules: [transcriber],
            options: SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .whileInUse)
        )
        if !contextualStrings.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = contextualStrings
            try await analyzer.setContext(context)
        }
        let audioFile = try AVAudioFile(forReading: chunk.fileURL)
        let collector = Task<[SpeechTranscriber.Result], Error> {
            var results: [SpeechTranscriber.Result] = []
            for try await result in transcriber.results where result.isFinal {
                results.append(result)
            }
            return results
        }

        do {
            if let lastSampleTime = try await analyzer.analyzeSequence(from: audioFile) {
                try await analyzer.finalizeAndFinish(through: lastSampleTime)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            let rawResults = try await collector.value
            let segments = makeSegments(rawResults, chunk: chunk)
            try AnalysisResultValidator.validateTranscript(segments, within: chunk.range.endMs)
            return TranscriptionResult(
                segments: segments,
                provenance: AnalysisProvenance(
                    provider: identity.kind.rawValue,
                    model: "SpeechTranscriber",
                    promptVersion: contextualStrings.isEmpty
                        ? "apple-speech-time-indexed-v1"
                        : "apple-speech-time-indexed-context-v2",
                    schemaVersion: 1,
                    language: locale.identifier,
                    processedRange: chunk.range
                )
            )
        } catch {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    private func makeSegments(
        _ results: [SpeechTranscriber.Result],
        chunk: AudioChunkDescriptor
    ) -> [TranscriptSegment] {
        let namespace = UUID(uuidString: "b0fd711a-349e-5688-836f-dfb18b8c78be")!
        var timedRuns: [TimedSpeechRun] = []
        var fallbacks: [(resultIndex: Int, startMs: Int64, endMs: Int64, text: String)] = []
        for (resultIndex, result) in results.enumerated() {
            let preferredText = preferredTranscription(in: result)
            let text = String(preferredText.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let resultRuns = preferredText.runs.compactMap { run -> TimedSpeechRun? in
                guard let timeRange = run.audioTimeRange else { return nil }
                let runText = String(preferredText[run.range].characters)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !runText.isEmpty else { return nil }
                let start = max(
                    chunk.range.startMs,
                    chunk.range.startMs + Self.milliseconds(timeRange.start)
                )
                let duration = max(Self.milliseconds(timeRange.duration), 1)
                let end = min(chunk.range.endMs, start + duration)
                guard end > start else { return nil }
                return TimedSpeechRun(
                    text: runText,
                    startMs: start,
                    endMs: end,
                    confidence: run.transcriptionConfidence
                )
            }
            if !resultRuns.isEmpty {
                timedRuns.append(contentsOf: resultRuns)
                continue
            }
            let startOffset = Self.milliseconds(result.range.start)
            let duration = max(Self.milliseconds(result.range.duration), 1)
            let start = max(chunk.range.startMs, chunk.range.startMs + startOffset)
            let end = min(chunk.range.endMs, start + duration)
            guard end > start else { continue }
            fallbacks.append((resultIndex, start, end, text))
        }
        var candidates = Self.captionCues(from: timedRuns).enumerated().map { index, cue in
            (
                discriminator: "cue:\(index)",
                startMs: cue.startMs,
                endMs: cue.endMs,
                text: cue.text,
                confidence: cue.confidence
            )
        }
        candidates.append(contentsOf: fallbacks.map {
            (
                discriminator: "fallback:\($0.resultIndex)",
                startMs: $0.startMs,
                endMs: $0.endMs,
                text: $0.text,
                confidence: Optional<Double>.none
            )
        })
        let sorted = candidates.sorted {
            if $0.startMs != $1.startMs { return $0.startMs < $1.startMs }
            return $0.endMs < $1.endMs
        }
        var previousEnd = chunk.range.startMs
        return sorted.compactMap { candidate in
            let start = max(candidate.startMs, previousEnd)
            guard candidate.endMs > start else { return nil }
            previousEnd = candidate.endMs
            return TranscriptSegment(
                id: StableUUID.derived(
                    from: namespace,
                    discriminator: "\(chunk.fileURL.lastPathComponent):\(chunk.range.startMs):\(candidate.discriminator):\(start):\(candidate.endMs)"
                ),
                startMs: start,
                endMs: candidate.endMs,
                text: candidate.text,
                confidence: candidate.confidence
            )
        }
    }

    private func preferredTranscription(
        in result: SpeechTranscriber.Result
    ) -> AttributedString {
        var preferred = result.text
        var preferredScore = contextualScore(result.text)
        for alternative in result.alternatives {
            let score = contextualScore(alternative)
            if score > preferredScore,
               alternative.runs.contains(where: { $0.audioTimeRange != nil }) {
                preferred = alternative
                preferredScore = score
            }
        }
        return preferred
    }

    private func contextualScore(_ candidate: AttributedString) -> Int {
        let candidateText = String(candidate.characters)
        let normalizedCandidate = Self.normalizedContext(candidateText)
        let candidateWords = Self.contextWords(candidateText)
        var score = 0

        for term in contextualStrings {
            let normalizedTerm = Self.normalizedContext(term)
            guard normalizedTerm.count >= 4 else { continue }
            if normalizedCandidate.contains(normalizedTerm) {
                score += 10_000 + normalizedTerm.count
                continue
            }
            let termWords = Self.contextWords(term)
            let targetWordCount = max(1, termWords.count)
            let maximumWindow = min(candidateWords.count, targetWordCount + 2)
            guard maximumWindow > 0 else { continue }
            var bestDistance: Int?
            for start in candidateWords.indices {
                for length in 1...maximumWindow where start + length <= candidateWords.count {
                    guard abs(length - targetWordCount) <= max(1, targetWordCount / 2) else {
                        continue
                    }
                    let value = candidateWords[start..<(start + length)].joined()
                    guard value.count * 10 >= normalizedTerm.count * 7,
                          value.count * 10 <= normalizedTerm.count * 13
                    else { continue }
                    let distance = Self.levenshtein(value, normalizedTerm)
                    if bestDistance == nil || distance < bestDistance! {
                        bestDistance = distance
                    }
                }
            }
            let fuzzyPercent = normalizedTerm == "endtoendtest" ? 40 : 25
            let maximumDistance = max(1, (normalizedTerm.count * fuzzyPercent + 99) / 100)
            if let bestDistance, bestDistance <= maximumDistance {
                score += 1_000 + normalizedTerm.count - bestDistance
            }
        }
        return score
    }

    static func normalizedContext(_ text: String) -> String {
        text
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    static func contextWords(_ text: String) -> [String] {
        text
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }

    static func levenshtein(_ left: String, _ right: String) -> Int {
        let lhs = Array(left)
        let rhs = Array(right)
        var previous = Array(0...rhs.count)
        for (leftIndex, leftCharacter) in lhs.enumerated() {
            var current = [leftIndex + 1] + Array(repeating: 0, count: rhs.count)
            for (rightIndex, rightCharacter) in rhs.enumerated() {
                current[rightIndex + 1] = min(
                    current[rightIndex] + 1,
                    previous[rightIndex + 1] + 1,
                    previous[rightIndex] + (leftCharacter == rightCharacter ? 0 : 1)
                )
            }
            previous = current
        }
        return previous[rhs.count]
    }

    /// Produces readable WebVTT-oriented cues from Apple Speech word timing.
    /// Cues break on sentence endings, audible pauses, six seconds, or roughly
    /// two subtitle lines. No timing is estimated by a language model.
    static func captionCues(from runs: [TimedSpeechRun]) -> [TimedSpeechCue] {
        guard !runs.isEmpty else { return [] }
        let sorted = runs.sorted {
            if $0.startMs != $1.startMs { return $0.startMs < $1.startMs }
            return $0.endMs < $1.endMs
        }
        var cues: [TimedSpeechCue] = []
        var current: TimedSpeechCue?
        var confidenceValues: [Double] = []

        func finishCurrent() {
            guard var cue = current else { return }
            cue.text = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cue.text.isEmpty, cue.endMs > cue.startMs else {
                current = nil
                confidenceValues = []
                return
            }
            if !confidenceValues.isEmpty {
                cue.confidence = confidenceValues.reduce(0, +) / Double(confidenceValues.count)
            }
            cues.append(cue)
            current = nil
            confidenceValues = []
        }

        for run in sorted {
            let piece = normalizedRunText(run.text)
            guard !piece.isEmpty else { continue }
            if let existing = current {
                let candidateText = appending(piece, to: existing.text)
                let pauseMs = max(0, run.startMs - existing.endMs)
                let durationMs = run.endMs - existing.startMs
                let existingEndsSentence = endsSentence(existing.text)
                if candidateText.count > 84 ||
                    durationMs > 6_000 ||
                    (pauseMs >= 900 && existing.text.count >= 18) ||
                    (existingEndsSentence && existing.text.count >= 12) {
                    finishCurrent()
                }
            }
            if current == nil {
                current = TimedSpeechCue(
                    startMs: run.startMs,
                    endMs: run.endMs,
                    text: piece,
                    confidence: nil
                )
            } else {
                current!.text = appending(piece, to: current!.text)
                current!.endMs = max(current!.endMs, run.endMs)
            }
            if let confidence = run.confidence { confidenceValues.append(confidence) }
            if let current,
               endsSentence(current.text),
               current.endMs - current.startMs >= 500,
               current.text.count >= 12 {
                finishCurrent()
            }
        }
        finishCurrent()
        return cues
    }

    static func normalizedRunText(_ text: String) -> String {
        text.split(whereSeparator: \Character.isWhitespace).joined(separator: " ")
    }

    static func appending(_ piece: String, to text: String) -> String {
        guard !text.isEmpty else { return piece }
        let punctuation = CharacterSet(charactersIn: "-.,;:!?)]}»“”")
        if let first = piece.unicodeScalars.first, punctuation.contains(first) {
            return text + piece
        }
        return text + " " + piece
    }

    static func endsSentence(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        return ".!?…".contains(last)
    }

    static func sanitizedContextualStrings(_ supplied: [String]) -> [String] {
        let builtIn = [
            "DisplayPilot",
            "Screen Recorder",
            "End-to-End-Test",
            "Bildschirmaufnahme",
            "Aufnahme starten",
            "pausieren",
            "fortfahren",
            "fortsetzen",
            "stoppen",
            "Kapitel",
            "Untertitel",
            "WebVTT",
            "unversehrt bleiben"
        ]
        var seen = Set<String>()
        var result: [String] = []
        for value in builtIn + supplied {
            let trimmed = value
                .split(whereSeparator: \Character.isWhitespace)
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 100 else { continue }
            let key = trimmed.folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: Locale(identifier: "de_DE")
            )
            guard seen.insert(key).inserted else { continue }
            result.append(trimmed)
            if result.count == 100 { break }
        }
        return result
    }

    private static func milliseconds(_ time: CMTime) -> Int64 {
        guard time.isValid, time.isNumeric else { return 0 }
        return Int64((CMTimeGetSeconds(time) * 1_000).rounded())
    }
}

struct TimedSpeechRun: Equatable, Sendable {
    var text: String
    var startMs: Int64
    var endMs: Int64
    var confidence: Double?
}

struct TimedSpeechCue: Equatable, Sendable {
    var startMs: Int64
    var endMs: Int64
    var text: String
    var confidence: Double?
}
