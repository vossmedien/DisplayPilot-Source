import Foundation

@MainActor
extension ClipboardShelfStore {
    func navigate(_ direction: ClipboardShelfNavigationDirection) {
        guard !cells.isEmpty else { return }
        let currentIndex = selectedItemID.flatMap { id in cells.firstIndex { $0.id == id } } ?? 0
        switch direction {
        case .previous:
            selectedItemID = cells[(currentIndex - 1 + cells.count) % cells.count].id
        case .next:
            selectedItemID = cells[(currentIndex + 1) % cells.count].id
        }
        if let selectedItemID {
            requestSelectionReveal(selectedItemID)
        }
        if previewedItemID != nil { previewedItemID = selectedItemID }
    }

    func select(_ id: String) {
        guard rawItemsByID[id] != nil
                || snippetsByCellID[id] != nil
                || protectedRecordsByCellID[id] != nil else { return }
        if selectedItemID != id { selectedItemID = id }
        if previewedItemID != nil, previewedItemID != id { previewedItemID = id }
    }

    func quickPaste(at index: Int) {
        guard cells.indices.contains(index) else { return }
        select(cells[index].id)
        commitSelection()
    }

    func togglePreview() {
        guard let selectedItemID else { return }
        previewedItemID = previewedItemID == nil ? selectedItemID : nil
    }

    func deleteBackwardOrSelection() {
        searchText.isEmpty ? deleteSelection() : deleteBackwardSearchCharacter()
    }

    func commitSelection(asPlainText: Bool = false, copyOnly: Bool = false) {
        guard !isSessionSecuritySuspended,
              !isPasting,
              let selectedItemID
        else { return }
        let appRule = settings.appRule(for: destination?.bundleIdentifier)
        let effectivePlainText = asPlainText || appRule?.pasteMode == .plainText
        let effectiveCopyOnly = copyOnly || appRule?.pasteMode == .copyOnly
        if let snippet = snippetsByCellID[selectedItemID] {
            prepareSnippetCommit(
                snippet,
                asPlainText: effectivePlainText || snippet.format == .plainText,
                copyOnly: effectiveCopyOnly
            )
            return
        }
        if let protectedRecord = protectedRecordsByCellID[selectedItemID] {
            guard scope == .protected, isProtectedVaultUnlocked else { return }
            startPaste(
                protectedClipboardItem(from: protectedRecord),
                asPlainText: true,
                copyOnly: effectiveCopyOnly,
                consumedStackItemID: nil
            )
            return
        }
        guard let item = rawItemsByID[selectedItemID] else { return }
        startPaste(
            item,
            asPlainText: effectivePlainText,
            copyOnly: effectiveCopyOnly,
            consumedStackItemID: item.id
        )
    }

    func startPaste(
        _ item: ClipboardItem,
        asPlainText: Bool,
        copyOnly: Bool,
        consumedStackItemID: String?,
        isGeneratedContent: Bool = false
    ) {
        guard !isPasting, let token = beginTrackedAction() else { return }
        isPasting = true
        notice = nil
        let destination = destination
        // A committed selection closes immediately. Keep the action token
        // alive while writing and restoring focus; failures can reopen it.
        dismissForDirectPaste()
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            await self.performPaste(
                item,
                asPlainText: asPlainText,
                copyOnly: copyOnly,
                consumedStackItemID: consumedStackItemID,
                isGeneratedContent: isGeneratedContent,
                destination: destination,
                token: token
            )
        }
        bindActionTask(task, to: token)
    }

    func performPaste(
        _ item: ClipboardItem,
        asPlainText: Bool,
        copyOnly: Bool,
        consumedStackItemID: String?,
        isGeneratedContent: Bool,
        destination: PasteDestinationContext?,
        token: ClipboardShelfActionToken
    ) async {
        guard isTrackedActionCurrent(token) else { return }
        do {
            if copyOnly || !settings.pastesOnSelection || destination == nil {
                guard isTrackedActionCurrent(token) else { return }
                if isGeneratedContent {
                    try await pasteService.copyGenerated(item, asPlainText: asPlainText)
                } else {
                    try await pasteService.copyOnly(item, asPlainText: asPlainText)
                }
                guard isTrackedActionCurrent(token) else { return }
                if let consumedStackItemID {
                    await consumeStackItemIfNeeded(consumedStackItemID, token: token)
                }
                guard isTrackedActionCurrent(token) else { return }
                showNotice(.copied)
                hide()
            } else if let destination {
                guard isTrackedActionCurrent(token) else { return }
                if isGeneratedContent {
                    try await pasteService.pasteGenerated(
                        item,
                        to: destination,
                        asPlainText: asPlainText
                    ) { [weak self] in
                        guard let self, self.isTrackedActionCurrent(token) else { return }
                        self.dismissForDirectPaste()
                    }
                } else {
                    try await pasteService.paste(
                        item,
                        to: destination,
                        asPlainText: asPlainText
                    ) { [weak self] in
                        guard let self, self.isTrackedActionCurrent(token) else { return }
                        self.dismissForDirectPaste()
                    }
                }
                guard isTrackedActionCurrent(token) else { return }
                if let consumedStackItemID {
                    await consumeStackItemIfNeeded(consumedStackItemID, token: token)
                }
                guard isTrackedActionCurrent(token) else { return }
                hide()
            }
        } catch ClipboardPasteError.copiedButAccessibilityIsMissing {
            guard isTrackedActionCurrent(token) else { return }
            if let consumedStackItemID {
                await consumeStackItemIfNeeded(consumedStackItemID, token: token)
            }
            guard isTrackedActionCurrent(token) else { return }
            isPasting = false
            restoreAfterDirectPasteFailure()
            showNotice(.copiedBecausePastePermissionIsMissing)
        } catch ClipboardPasteError.destinationFocusFailed {
            guard isTrackedActionCurrent(token) else { return }
            if let consumedStackItemID {
                await consumeStackItemIfNeeded(consumedStackItemID, token: token)
            }
            guard isTrackedActionCurrent(token) else { return }
            isPasting = false
            restoreAfterDirectPasteFailure()
            showNotice(.copiedBecauseDestinationFocusFailed)
        } catch {
            guard isTrackedActionCurrent(token) else { return }
            isPasting = false
            restoreAfterDirectPasteFailure()
            showNotice(.pasteFailed)
            DisplayPilotLog.clipboard.error("Clipboard shelf action failed without content disclosure")
        }
    }

    private func consumeStackItemIfNeeded(
        _ itemID: String,
        token: ClipboardShelfActionToken
    ) async {
        guard isTrackedActionCurrent(token), isStackMode, var stack = activeStack else { return }
        stack.consume(itemID: itemID)
        do {
            guard isTrackedActionCurrent(token) else { return }
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            guard isTrackedActionCurrent(token) else { return }
            if stack.isActive {
                try await repository.saveStack(stack)
                guard isTrackedActionCurrent(token) else { return }
                activeStack = stack
            } else {
                try await repository.deleteStack(id: stack.id)
                guard isTrackedActionCurrent(token) else { return }
                activeStack = nil
                if scope == .stack { scope = .history }
            }
            guard isTrackedActionCurrent(token) else { return }
            NotificationCenter.default.post(name: .displayPilotClipboardStackDidChange, object: nil)
        } catch {
            guard isTrackedActionCurrent(token) else { return }
            DisplayPilotLog.clipboard.error("Clipboard stack progress save failed without content disclosure")
        }
    }

    func showNotice(_ value: ClipboardShelfNotice) {
        noticeTask?.cancel()
        notice = value
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }
}
