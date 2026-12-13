import AppKit
import Foundation
@MainActor
extension ClipboardLibraryStore {
    func copyTransformed(
        _ operation: ClipboardTransformationOperation,
        itemIDs: [String]? = nil
    ) async {
        guard !Task.isCancelled else { return }
        guard !operation.requiresCleanURLFeature || isCleanURLFeatureEnabled else { return }
        guard operation.requiresCleanURLFeature else {
            await performCopyTransformed(operation, itemIDs: itemIDs)
            return
        }
        guard cleanURLActionTask == nil else { return }
        cleanURLActionSerial &+= 1
        let actionSerial = cleanURLActionSerial
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performCopyTransformed(operation, itemIDs: itemIDs)
        }
        cleanURLActionTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if cleanURLActionSerial == actionSerial {
            cleanURLActionTask = nil
        }
    }

    private func performCopyTransformed(
        _ operation: ClipboardTransformationOperation,
        itemIDs: [String]?
    ) async {
        guard !Task.isCancelled,
              !operation.requiresCleanURLFeature || isCleanURLFeatureEnabled
        else { return }
        let orderedIDs = itemIDs ?? items.compactMap { selectedItemIDs.contains($0.id) ? $0.id : nil }
        let sourceItems = orderedIDs.compactMap { rawItemsByID[$0] }
        guard !sourceItems.isEmpty else { return }
        guard let actionGeneration = beginProductivityAction() else { return }
        defer { finishProductivityAction(actionGeneration) }
        do {
            let transformed = try await transformationService.transform(sourceItems, using: operation)
            guard isCurrentProductivityAction(actionGeneration),
                  !operation.requiresCleanURLFeature || isCleanURLFeatureEnabled
            else { return }
            try await pasteService.copyGenerated(transformed, asPlainText: true)
            guard isCurrentProductivityAction(actionGeneration),
                  !operation.requiresCleanURLFeature || isCleanURLFeatureEnabled
            else { return }
            showNotice(.transformed)
        } catch {
            if isCurrentProductivityAction(actionGeneration) { present(error) }
        }
    }

    func runCustomScript(_ scriptID: String, itemIDs: [String]? = nil) async {
        guard let script = enabledCustomScripts.first(where: { $0.id == scriptID }) else { return }
        let orderedIDs = itemIDs ?? items.compactMap { selectedItemIDs.contains($0.id) ? $0.id : nil }
        guard let actionGeneration = beginProductivityAction() else { return }
        defer { finishProductivityAction(actionGeneration) }
        var sourceTexts: [String] = []
        for item in orderedIDs.prefix(100).compactMap({ rawItemsByID[$0] }) {
            if let text = await textExtractor.text(from: item) { sourceTexts.append(text) }
            guard isCurrentProductivityAction(actionGeneration),
                  enabledCustomScripts.contains(where: { $0.id == scriptID })
            else { return }
        }
        guard !sourceTexts.isEmpty,
              enabledCustomScripts.contains(where: { $0.id == scriptID })
        else { return }
        do {
            let output = try await customScriptService.run(script, input: sourceTexts.joined(separator: "\n"))
            guard isCurrentProductivityAction(actionGeneration),
                  enabledCustomScripts.contains(where: { $0.id == scriptID })
            else { return }
            let generatedItem = generatedTextItemFactory.make(
                text: output,
                title: script.name,
                localDevice: settingsStore.localDevice
            )
            guard enabledCustomScripts.contains(where: { $0.id == scriptID }) else { return }
            try await pasteService.copyGenerated(generatedItem, asPlainText: true)
            guard isCurrentProductivityAction(actionGeneration),
                  enabledCustomScripts.contains(where: { $0.id == scriptID })
            else { return }
            showNotice(.transformed)
        } catch {
            if isCurrentProductivityAction(actionGeneration),
               enabledCustomScripts.contains(where: { $0.id == scriptID }) {
                present(error)
                DiagnosticsEventStore.shared.recordError(
                    source: "ClipboardScript",
                    message: L10n.string(
                        "clipboard.script.diagnostics.failed",
                        "Ein manuell gestartetes Zwischenablage-Skript ist fehlgeschlagen; Inhalte wurden nicht protokolliert."
                    )
                )
            }
        }
    }

    func prepareSnippetCopy(_ snippet: ClipboardSnippet) async {
        guard let actionGeneration = beginProductivityAction() else { return }
        defer { finishProductivityAction(actionGeneration) }
        let context = await snippetContext(actionGeneration: actionGeneration)
        guard isCurrentProductivityAction(actionGeneration) else { return }
        let rendered = await snippetRenderer.render(template: snippet.template, context: context)
        guard isCurrentProductivityAction(actionGeneration) else { return }
        guard !rendered.isReady else {
            await copyRenderedSnippet(snippet, result: rendered, actionGeneration: actionGeneration)
            return
        }
        let request = ClipboardSnippetPromptRequest(snippet: snippet, promptNames: rendered.unresolvedPrompts)
        snippetContextsByRequestID[request.id] = context
        pendingSnippetPrompt = request
    }

    func completeSnippetPrompt(_ request: ClipboardSnippetPromptRequest) async {
        guard let actionGeneration = beginProductivityAction() else { return }
        defer { finishProductivityAction(actionGeneration) }
        guard let snippet = snippets.first(where: { $0.id == request.snippetID }),
              var context = snippetContextsByRequestID.removeValue(forKey: request.id)
        else {
            pendingSnippetPrompt = nil
            return
        }
        context.answers = request.answers
        pendingSnippetPrompt = nil
        let rendered = await snippetRenderer.render(template: snippet.template, context: context)
        guard isCurrentProductivityAction(actionGeneration) else { return }
        guard rendered.isReady else {
            present(ClipboardLibraryError.itemUnavailable)
            return
        }
        await copyRenderedSnippet(snippet, result: rendered, actionGeneration: actionGeneration)
    }

    func cancelSnippetPrompt(id: String) {
        snippetContextsByRequestID.removeValue(forKey: id)
        pendingSnippetPrompt = nil
    }

    private func snippetContext(
        actionGeneration: ClipboardProductivityActionToken
    ) async -> ClipboardSnippetRenderContext {
        var clipboardTexts: [String] = []
        if let repository = try? repositoryProvider.repository(),
           let recent = try? await repository.recent(limit: 10, beforeSequence: nil) {
            guard isCurrentProductivityAction(actionGeneration) else {
                return ClipboardSnippetRenderContext(clipboardTexts: [], applicationName: nil)
            }
            for item in recent {
                if let text = await textExtractor.text(from: item) { clipboardTexts.append(text) }
                guard isCurrentProductivityAction(actionGeneration) else { break }
            }
        }
        return ClipboardSnippetRenderContext(
            clipboardTexts: clipboardTexts,
            applicationName: NSWorkspace.shared.frontmostApplication?.localizedName
        )
    }

    private func copyRenderedSnippet(
        _ snippet: ClipboardSnippet,
        result: ClipboardSnippetRenderResult,
        actionGeneration: ClipboardProductivityActionToken
    ) async {
        guard isCurrentProductivityAction(actionGeneration) else { return }
        let item = snippetItemFactory.makeItem(from: snippet, text: result.text)
        do {
            try await pasteService.copyGenerated(item, asPlainText: snippet.format == .plainText)
            guard isCurrentProductivityAction(actionGeneration) else { return }
            showNotice(.copied)
        } catch {
            if isCurrentProductivityAction(actionGeneration) { present(error) }
        }
    }

    func preparedItem(id: String) async throws -> ClipboardItem {
        if let item = rawItemsByID[id] { return item }
        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        guard let item = try await repository.item(id: id) else {
            throw ClipboardLibraryError.itemUnavailable
        }
        return item
    }

    func removeUnavailableStackItems(
        actionGeneration: ClipboardProductivityActionToken
    ) async {
        guard var stack = activeStack,
              let repository = try? repositoryProvider.repository()
        else { return }
        try? await repository.prepare()
        guard isCurrentProductivityAction(actionGeneration) else { return }
        var available: Set<String> = []
        for id in stack.remainingItemIDs {
            let item = try? await repository.item(id: id)
            guard isCurrentProductivityAction(actionGeneration) else { return }
            if item != nil { available.insert(id) }
        }
        stack.removeMissingItems(available)
        if stack.isActive {
            try? await repository.saveStack(stack)
            guard isCurrentProductivityAction(actionGeneration) else { return }
            activeStack = stack
        } else {
            try? await repository.deleteStack(id: stack.id)
            guard isCurrentProductivityAction(actionGeneration) else { return }
            activeStack = nil
        }
        notifyStackChanged()
    }

    func notifyStackChanged() {
        NotificationCenter.default.post(name: .displayPilotClipboardStackDidChange, object: nil)
    }
}
