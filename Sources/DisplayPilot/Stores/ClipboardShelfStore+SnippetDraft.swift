import Foundation

@MainActor
extension ClipboardShelfStore {
    func saveSnippetDraft(_ snippet: ClipboardSnippet) {
        guard pendingSnippetDraft?.id == snippet.id, let token = beginTrackedAction() else { return }
        pendingSnippetDraft = nil
        let task = Task { [weak self] in
            guard let self else { return }
            defer { finishTrackedAction(token) }
            do {
                let repository = try repositoryProvider.repository()
                try await repository.prepare()
                guard isTrackedActionCurrent(token) else { return }
                try await repository.saveSnippet(snippet)
                guard isTrackedActionCurrent(token) else { return }
                NotificationCenter.default.post(name: .displayPilotClipboardSnippetsDidChange, object: nil)
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
                showNotice(.savedSnippet)
            } catch {
                guard isTrackedActionCurrent(token) else { return }
                showNotice(.actionFailed)
            }
        }
        bindActionTask(task, to: token)
    }
}
