import Foundation

extension ClipboardShelfStore {
    /// One routing rule for every transfer drop target. The pinned scope is
    /// deliberately not a target, so a protected entry cannot become a normal
    /// history entry by accident.
    enum TransferDropDestination: Equatable {
        case protectedArea
        case history
        case rejected
    }

    nonisolated static func transferDropDestination(
        for scope: ClipboardShelfScope,
        payload: ClipboardLibraryDragPayload
    ) -> TransferDropDestination {
        switch scope {
        case .protected:
            return payload.protectedRecordIDs.isEmpty && !payload.isEmpty
                ? .protectedArea
                : .rejected
        case .history:
            return !payload.protectedRecordIDs.isEmpty ? .history : .rejected
        case .pinned, .snippets, .collection, .smartCollection, .stack:
            return .rejected
        }
    }
}

@MainActor
extension ClipboardShelfStore {
    func reorderCollection(_ payload: ClipboardCollectionDragPayload, before targetID: String?) async {
        guard payload.collectionID != targetID,
              collections.contains(where: { $0.id == payload.collectionID }),
              targetID == nil || collections.contains(where: { $0.id == targetID })
        else { return }
        var ids = collections.map(\.id)
        ids.removeAll { $0 == payload.collectionID }
        let targetIndex: Int
        if let targetID {
            guard let index = ids.firstIndex(of: targetID) else { return }
            targetIndex = index
        } else {
            targetIndex = ids.endIndex
        }
        ids.insert(payload.collectionID, at: targetIndex)
        guard let token = beginTrackedAction() else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                guard self.isTrackedActionCurrent(token) else { return }
                let reordered = try await repository.reorderCollections(orderedIDs: ids)
                guard self.isTrackedActionCurrent(token) else { return }
                self.collections = reordered
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
                self.showNotice(.organizationUpdated)
                DisplayPilotLog.clipboard.notice(
                    "Clipboard collection reorder persisted count=\(self.collections.count, privacy: .public)"
                )
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard collection reorder failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
        await task.value
    }

    func dragPayload(for cellID: String) -> ClipboardLibraryDragPayload? {
        let sourceCollectionID: String? = if case .collection(let id) = scope { id } else { nil }
        if rawItemsByID[cellID] != nil {
            let itemIDs = contextItemIDs(for: cellID).filter { rawItemsByID[$0] != nil }
            return ClipboardLibraryDragPayload(
                itemIDs: itemIDs.isEmpty ? [cellID] : itemIDs,
                sourceCollectionID: sourceCollectionID
            )
        }
        if let snippet = snippetsByCellID[cellID] {
            let snippetIDs = contextItemIDs(for: cellID).compactMap { snippetsByCellID[$0]?.id }
            return ClipboardLibraryDragPayload(
                snippetIDs: snippetIDs.isEmpty ? [snippet.id] : snippetIDs,
                sourceCollectionID: sourceCollectionID
            )
        }
        if let record = protectedRecordsByCellID[cellID], scope == .protected {
            let recordIDs = contextItemIDs(for: cellID).compactMap { protectedRecordsByCellID[$0]?.id }
            return ClipboardLibraryDragPayload(
                protectedRecordIDs: recordIDs.isEmpty ? [record.id] : recordIDs,
                sourceCollectionID: nil
            )
        }
        return nil
    }

    func assign(
        _ payload: ClipboardLibraryDragPayload,
        to collectionID: String,
        copying: Bool = false
    ) async {
        guard collections.contains(where: { $0.id == collectionID })
        else { return }

        let itemIDs = payload.itemIDs.filter { rawItemsByID[$0] != nil }
        let snippetCellIDsBySnippetID = Dictionary(uniqueKeysWithValues: snippetsByCellID.map {
            ($0.value.id, $0.key)
        })
        let snippetIDs = payload.snippetIDs.filter { snippetCellIDsBySnippetID[$0] != nil }
        guard !itemIDs.isEmpty || !snippetIDs.isEmpty else { return }
        let sourceCollectionID = copying || payload.sourceCollectionID == collectionID
            ? nil
            : payload.sourceCollectionID

        guard let token = beginTrackedAction() else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                guard self.isTrackedActionCurrent(token) else { return }
                let update = try await repository.updateCollectionMemberships(
                    itemIDs: itemIDs,
                    snippetIDs: snippetIDs,
                    from: sourceCollectionID,
                    to: collectionID
                )
                guard self.isTrackedActionCurrent(token) else { return }
                update.items.forEach(self.applyOrganizationUpdate)
                for snippet in update.snippets {
                    guard let cellID = snippetCellIDsBySnippetID[snippet.id] else { continue }
                    self.applySnippetOrganizationUpdate(snippet, cellID: cellID)
                }
                self.notifyLibraryChangedAfterDrop(changedSnippets: !update.snippets.isEmpty)
                if let sourceCollectionID, self.scope == .collection(sourceCollectionID) {
                    self.load(query: self.searchText, isWarmUp: false)
                }
                self.showNotice(.organizationUpdated)
                DisplayPilotLog.clipboard.notice(
                    "Clipboard shelf assignment persisted items=\(update.items.count, privacy: .public) snippets=\(update.snippets.count, privacy: .public) moved=\(sourceCollectionID != nil, privacy: .public)"
                )
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard shelf drop assignment failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
        await task.value
    }

    private func notifyLibraryChangedAfterDrop(changedSnippets: Bool) {
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        if changedSnippets {
            NotificationCenter.default.post(name: .displayPilotClipboardSnippetsDidChange, object: nil)
        }
    }
}
