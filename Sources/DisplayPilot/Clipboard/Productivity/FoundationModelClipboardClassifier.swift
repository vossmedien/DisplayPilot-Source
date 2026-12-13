import Foundation
import FoundationModels

actor FoundationModelClipboardClassifier: ClipboardSemanticClassifying {
    nonisolated static var isModelAvailable: Bool {
        SystemLanguageModel(useCase: .contentTagging).isAvailable
    }

    private let model = SystemLanguageModel(useCase: .contentTagging)

    var isAvailable: Bool { model.isAvailable }

    func classifications(for text: String) async throws -> Set<ClipboardClassification> {
        guard model.isAvailable else { return [] }
        let boundedText = String(text.prefix(6_000))
        guard !boundedText.isEmpty else { return [] }
        let session = LanguageModelSession(
            model: model,
            instructions: "Classify clipboard text using only the supplied semantic categories. Do not repeat or summarize the text."
        )
        let response = try await session.respond(
            to: boundedText,
            generating: GeneratedClipboardCategories.self,
            includeSchemaInPrompt: false,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 48)
        )
        return Set(response.content.categories.map(\.classification))
    }
}

@Generable
private struct GeneratedClipboardCategories {
    @Guide(.maximumCount(3))
    var categories: [GeneratedClipboardCategory]
}

@Generable
private enum GeneratedClipboardCategory: String, CaseIterable {
    case task
    case finance
    case shopping
    case travel
    case event
    case address
    case reference

    var classification: ClipboardClassification {
        ClipboardClassification(rawValue: rawValue) ?? .reference
    }
}
