import Foundation

@MainActor
extension ClipboardShelfStore {
    func beginDeletionSelection() {
        guard isPresented, !isSessionSecuritySuspended, !isPerformingAction else { return }
        sequenceSelectionItemIDs = []
        isSelectingForDeletion = true
    }

    func toggleDeletionSelection(itemID: String) {
        guard isPresented, !isSessionSecuritySuspended, !isPerformingAction,
              containsEntry(itemID) else { return }
        if !isSelectingForDeletion { beginDeletionSelection() }
        selectedItemID = itemID
        if let index = sequenceSelectionItemIDs.firstIndex(of: itemID) {
            sequenceSelectionItemIDs.remove(at: index)
        } else if sequenceSelectionItemIDs.count < 100 {
            sequenceSelectionItemIDs.append(itemID)
        }
    }

    func deleteSelection() {
        guard !isSelectingForDeletion, let selectedItemID,
              let selectedIndex = cells.firstIndex(where: { $0.id == selectedItemID })
        else { return }
        if let record = protectedRecordsByCellID[selectedItemID] {
            deleteProtectedRecord(record, preferredIndex: selectedIndex)
            return
        }
        deleteItems([selectedItemID])
    }

    var selectedDeletionItemIDs: [String] {
        guard isSelectingForDeletion else { return [] }
        let selected = Set(sequenceSelectionItemIDs)
        return cells.compactMap { selected.contains($0.id) ? $0.id : nil }
    }

    func deleteSelectedItems(_ requestedIDs: [String]) {
        let requested = Set(requestedIDs)
        let ids = selectedDeletionItemIDs.filter { requested.contains($0) }
        guard !ids.isEmpty else { return }
        if scope == .protected {
            let records = ids.compactMap { protectedRecordsByCellID[$0] }
            guard records.count == ids.count else { return }
            let index = cells.firstIndex { $0.id == ids[0] } ?? 0
            deleteProtectedRecords(records, preferredIndex: index)
        } else {
            deleteItems(ids)
        }
    }

    private func deleteItems(_ itemIDs: [String]) {
        guard !itemIDs.isEmpty else { return }
        guard let token = beginTrackedAction() else { return }
        let snippetIDs = snippetsByCellID.mapValues(\.id)
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            var changed = false
            defer {
                if changed {
                    NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
                }
            }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                for itemID in itemIDs {
                    guard self.isTrackedActionCurrent(token) else { return }
                    if let snippetID = snippetIDs[itemID] {
                        try await repository.deleteSnippet(id: snippetID)
                        changed = true
                        guard self.isTrackedActionCurrent(token) else { return }
                        self.snippets.removeAll { $0.id == snippetID }
                    } else {
                        try await repository.delete(id: itemID)
                        changed = true
                        guard self.isTrackedActionCurrent(token) else { return }
                        try await self.removeFromActiveStackIfNeeded(
                            itemID,
                            repository: repository,
                            token: token
                        )
                    }
                    guard self.isTrackedActionCurrent(token) else { return }
                    self.removeVisibleItem(id: itemID)
                    self.repositoryRevision += 1
                    self.baseRevision = self.repositoryRevision
                }
                self.showNotice(.deleted)
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard shelf deletion failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
    }

    private func removeFromActiveStackIfNeeded(
        _ itemID: String,
        repository: any ClipboardRepositoryAccess,
        token: ClipboardShelfActionToken
    ) async throws {
        guard isTrackedActionCurrent(token),
              var stack = activeStack,
              stack.remainingItemIDs.contains(itemID)
        else { return }
        stack.consume(itemID: itemID)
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
    }
}
