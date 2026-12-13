import Foundation

struct ClipboardSnippetItemFactory: Sendable {
    func makeItem(from snippet: ClipboardSnippet, text: String) -> ClipboardItem {
        ClipboardItem(
            id: snippet.id,
            kind: snippet.format == .richText ? .richText : .text,
            representations: [ClipboardRepresentation(
                typeIdentifier: "public.utf8-plain-text",
                kind: .plainText,
                data: Data(text.utf8)
            )],
            source: ClipboardSource(
                bundleIdentifier: Bundle.main.bundleIdentifier,
                applicationName: "DisplayPilot",
                deviceIdentifier: "local",
                workspaceIdentifier: nil,
                projectIdentifier: nil,
                confidence: .exact
            ),
            occurredAt: snippet.updatedAt,
            observedAt: snippet.updatedAt,
            sequence: 0,
            title: snippet.name,
            classifications: [.text]
        )
    }
}
