import AppKit
import Foundation

@MainActor
extension ClipboardShelfStore {
    func snippetRenderContext(
        token: ClipboardShelfActionToken
    ) async -> ClipboardSnippetRenderContext? {
        guard isTrackedActionCurrent(token) else { return nil }
        var clipboardTexts: [String] = []
        if let repository = try? repositoryProvider.repository(),
           let recent = try? await repository.recent(limit: 10, beforeSequence: nil) {
            guard isTrackedActionCurrent(token) else { return nil }
            for item in recent {
                if let text = await textExtractor.text(from: item) {
                    clipboardTexts.append(text)
                }
                guard isTrackedActionCurrent(token) else { return nil }
            }
        }
        let applicationName = destination.flatMap {
            NSRunningApplication(processIdentifier: $0.processIdentifier)?.localizedName
        }
        let settings = settingsStore.settings
        let workspaceName = settings.activeWorkspaceProfileID.flatMap { activeID in
            settings.workspaceProfiles.first { $0.id == activeID }?.name
        }
        return ClipboardSnippetRenderContext(
            clipboardTexts: clipboardTexts,
            applicationName: applicationName,
            workspaceName: workspaceName
        )
    }

    func pasteRenderedSnippet(
        _ snippet: ClipboardSnippet,
        result: ClipboardSnippetRenderResult,
        asPlainText: Bool,
        copyOnly: Bool,
        token: ClipboardShelfActionToken
    ) async {
        guard isTrackedActionCurrent(token) else { return }
        let item = snippetItemFactory.makeItem(from: snippet, text: result.text)
        await performPaste(
            item,
            asPlainText: asPlainText,
            copyOnly: copyOnly,
            consumedStackItemID: nil,
            isGeneratedContent: true,
            destination: destination,
            token: token
        )
    }
}
