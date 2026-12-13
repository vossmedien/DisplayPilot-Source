import Foundation

protocol ClipboardTransforming: Sendable {
    func transform(
        _ items: [ClipboardItem],
        using operation: ClipboardTransformationOperation
    ) async throws -> ClipboardItem
}

protocol ClipboardSnippetRendering: Sendable {
    func render(
        template: String,
        context: ClipboardSnippetRenderContext
    ) async -> ClipboardSnippetRenderResult
}

protocol ClipboardOCRRecognizing: Sendable {
    func recognizeText(in item: ClipboardItem) async throws -> String?
}

protocol ClipboardStackRepository: Sendable {
    func activeStack() async throws -> ClipboardStack?
    func saveStack(_ stack: ClipboardStack) async throws
    func deleteStack(id: String) async throws
}

protocol ClipboardTextExpansionSecurityChecking: Sendable {
    func allowsExpansion(in destination: ClipboardTextExpansionDestination) async -> Bool
}

protocol ClipboardTextExpansionPosting: Sendable {
    func replaceKeyword(
        _ keyword: String,
        with replacement: String,
        cursorOffsetFromEnd: Int?,
        in destination: ClipboardTextExpansionDestination
    ) async throws
}
