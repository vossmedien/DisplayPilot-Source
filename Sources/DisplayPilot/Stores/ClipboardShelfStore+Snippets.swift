import AppKit
import Foundation

@MainActor
extension ClipboardShelfStore {
    func prepareSnippetCommit(
        _ snippet: ClipboardSnippet,
        asPlainText: Bool,
        copyOnly: Bool
    ) {
        guard !isPasting, let token = beginTrackedAction() else { return }
        isPasting = true
        notice = nil
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            guard let context = await self.snippetRenderContext(token: token),
                  self.isTrackedActionCurrent(token)
            else { return }
            let rendered = await self.snippetRenderer.render(template: snippet.template, context: context)
            guard self.isTrackedActionCurrent(token) else { return }
            if rendered.isReady {
                await self.pasteRenderedSnippet(
                    snippet,
                    result: rendered,
                    asPlainText: asPlainText,
                    copyOnly: copyOnly,
                    token: token
                )
                return
            }
            let request = ClipboardSnippetPromptRequest(
                snippet: snippet,
                promptNames: rendered.unresolvedPrompts
            )
            self.snippetCommitContexts[request.id] = ClipboardShelfSnippetCommitContext(
                renderContext: context,
                asPlainText: asPlainText,
                copyOnly: copyOnly
            )
            self.pendingSnippetPrompt = request
            self.isPasting = false
        }
        bindActionTask(task, to: token)
    }

    func completeSnippetPrompt(_ request: ClipboardSnippetPromptRequest) {
        guard !isSessionSecuritySuspended,
              let snippet = snippets.first(where: { $0.id == request.snippetID }),
              var commitContext = snippetCommitContexts[request.id],
              let token = beginTrackedAction()
        else {
            snippetCommitContexts.removeValue(forKey: request.id)
            pendingSnippetPrompt = nil
            isPasting = false
            return
        }
        snippetCommitContexts.removeValue(forKey: request.id)
        pendingSnippetPrompt = nil
        isPasting = true
        commitContext.renderContext.answers = request.answers
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            guard self.isTrackedActionCurrent(token) else { return }
            let rendered = await self.snippetRenderer.render(
                template: snippet.template,
                context: commitContext.renderContext
            )
            guard self.isTrackedActionCurrent(token) else { return }
            guard rendered.isReady else {
                self.isPasting = false
                self.showNotice(.actionFailed)
                return
            }
            await self.pasteRenderedSnippet(
                snippet,
                result: rendered,
                asPlainText: commitContext.asPlainText,
                copyOnly: commitContext.copyOnly,
                token: token
            )
        }
        bindActionTask(task, to: token)
    }

    func cancelSnippetPrompt(id: String) {
        snippetCommitContexts.removeValue(forKey: id)
        pendingSnippetPrompt = nil
        isPasting = false
    }

    func saveSelectionAsSnippet() {
        guard let selectedItemID,
              let item = rawItemsByID[selectedItemID],
              let token = beginTrackedAction()
        else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            guard self.isTrackedActionCurrent(token) else { return }
            guard let text = await self.textExtractor.text(from: item),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.snippetUnavailable)
                return
            }
            guard self.isTrackedActionCurrent(token) else { return }
            if item.customName?.value != nil {
                self.pendingSnippetDraft = ClipboardSnippet(
                    name: self.snippetName(for: item, text: text), template: text, collectionIDs: item.collectionIDs
                )
                return
            }
            do {
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                guard self.isTrackedActionCurrent(token) else { return }
                try await repository.saveSnippet(ClipboardSnippet(
                    name: self.snippetName(for: item, text: text),
                    template: text,
                    collectionIDs: item.collectionIDs
                ))
                guard self.isTrackedActionCurrent(token) else { return }
                NotificationCenter.default.post(name: .displayPilotClipboardSnippetsDidChange, object: nil)
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
                self.showNotice(.savedSnippet)
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard shelf snippet save failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
    }

    func updateSnippetOrganization(_ snippet: ClipboardSnippet, cellID: String) {
        guard let token = beginTrackedAction() else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                guard self.isTrackedActionCurrent(token) else { return }
                try await repository.saveSnippet(snippet)
                guard self.isTrackedActionCurrent(token) else { return }
                let persistedSnippets = try await repository.snippets()
                guard self.isTrackedActionCurrent(token) else { return }
                guard let persisted = persistedSnippets.first(where: { $0.id == snippet.id }) else {
                    throw ClipboardLibraryError.itemUnavailable
                }
                self.snippets = persistedSnippets
                self.applySnippetOrganizationUpdate(persisted, cellID: cellID)
                if case .collection(let id) = self.scope,
                   !persisted.collectionIDs.contains(id) {
                    self.removeVisibleItem(id: cellID)
                }
                NotificationCenter.default.post(name: .displayPilotClipboardSnippetsDidChange, object: nil)
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
                self.showNotice(.organizationUpdated)
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard shelf snippet organization update failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
    }

    func applySnippetOrganizationUpdate(_ snippet: ClipboardSnippet, cellID: String) {
        snippetsByCellID[cellID] = snippet
        if let index = snippets.firstIndex(where: { $0.id == snippet.id }) {
            snippets[index] = snippet
        }
        if let index = baseSnippets.firstIndex(where: { $0.id == snippet.id }) {
            baseSnippets[index] = snippet
        }
        let collectionNamesByID = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0.name) })
        cells.first(where: { $0.id == cellID })?.update(item: presentationBuilder.makeItem(
            from: snippet,
            collectionNamesByID: collectionNamesByID
        ))
    }

    private func snippetName(for item: ClipboardItem, text: String) -> String {
        if let name = item.customName?.value { return name }
        let collapsed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let base = collapsed.isEmpty
            ? L10n.string("clipboard.snippet.untitled", "Unbenanntes Snippet")
            : String(collapsed.prefix(54))
        return String("\(base) · \(item.id.prefix(8))".prefix(80))
    }
}
