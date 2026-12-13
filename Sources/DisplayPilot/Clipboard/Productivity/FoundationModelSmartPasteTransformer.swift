import Foundation
import FoundationModels
import NaturalLanguage

actor FoundationModelSmartPasteTransformer {
    nonisolated static var isModelAvailable: Bool { SystemLanguageModel.default.isAvailable }

    private let model = SystemLanguageModel.default

    nonisolated static func detectedLanguageMismatch(source: String, output: String) -> Bool {
        guard source.count >= 24, output.count >= 24,
              let sourceLanguage = NLLanguageRecognizer.dominantLanguage(for: source),
              let outputLanguage = NLLanguageRecognizer.dominantLanguage(for: output)
        else { return false }
        return sourceLanguage != outputLanguage
    }

    func transform(_ text: String, format: SmartPasteFormat, timeout: TimeInterval) async throws -> String {
        guard model.isAvailable else { throw SmartPasteError.localModelUnavailable }
        guard format.usesLocalModel else { return text }
        let boundedText = String(text.prefix(12_000))
        guard !boundedText.isEmpty else { throw SmartPasteError.noText }

        let instruction: String
        switch format {
        case .translate:
            instruction = "Translate into the user's current system language. Preserve meaning, names, links and structure."
        case .shorten:
            instruction = "Shorten substantially while preserving every essential fact. Keep exactly the input language and never translate."
        case .summarize:
            instruction = "Produce a concise, faithful summary. Keep exactly the input language, never translate, and do not invent facts."
        case .professionalTone:
            instruction = "Rewrite in a clear, professional, friendly tone. Keep exactly the input language, never translate, and preserve facts and intent."
        default:
            return text
        }

        let model = self.model
        let sourceLanguageCode = NLLanguageRecognizer.dominantLanguage(for: boundedText)?.rawValue
        return try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask {
                let session = LanguageModelSession(
                    model: model,
                    instructions: format == .translate
                        ? "Translate only the supplied text. Return only the translation and never add commentary."
                        : "Transform only the supplied text. Detect and preserve its language exactly; never translate it. Return only the transformed text and never add commentary."
                )
                let response = try await session.respond(
                    to: "\(instruction)\n\nTEXT TO TRANSFORM:\n\(boundedText)",
                    options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 1_500)
                )
                let firstOutput = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard format != .translate,
                      Self.detectedLanguageMismatch(source: boundedText, output: firstOutput),
                      let sourceLanguageCode else { return firstOutput }

                let retrySession = LanguageModelSession(
                    model: model,
                    instructions: "Transform only the supplied text. The result must be written exclusively in language code \(sourceLanguageCode). Never translate it or use another language. Return only the transformed text."
                )
                let retry = try await retrySession.respond(
                    to: "\(instruction)\n\nThe input language is \(sourceLanguageCode). Output in \(sourceLanguageCode) only.\n\nTEXT TO TRANSFORM:\n\(boundedText)",
                    options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 1_500)
                )
                let retryOutput = retry.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !Self.detectedLanguageMismatch(source: boundedText, output: retryOutput) else {
                    throw SmartPasteError.modelChangedLanguage
                }
                return retryOutput
            }
            group.addTask {
                try await Task.sleep(for: .seconds(max(timeout, 2)))
                throw SmartPasteError.modelTimedOut
            }
            guard let first = try await group.next() else { throw SmartPasteError.localModelUnavailable }
            group.cancelAll()
            guard !first.isEmpty else { throw SmartPasteError.noText }
            guard first.utf8.count <= 20 * 1_024 * 1_024 else { throw SmartPasteError.outputTooLarge }
            return first
        }
    }
}
