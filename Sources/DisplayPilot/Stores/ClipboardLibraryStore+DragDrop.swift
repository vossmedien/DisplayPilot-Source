import Foundation

@MainActor
extension ClipboardLibraryStore {
    func assign(
        _ payload: ClipboardLibraryDragPayload,
        to collectionID: String,
        copying: Bool = false
    ) async {
        guard !isSessionSecuritySuspended,
              !isPerformingAction,
              let collection = collections.first(where: { $0.id == collectionID })
        else { return }

        let itemIDs = orderedKnownItemIDs(payload.itemIDs)
        let snippetIDs = Array(Set(payload.snippetIDs).intersection(snippets.map(\.id)))
        guard !itemIDs.isEmpty || !snippetIDs.isEmpty else { return }
        let sourceCollectionID = copying || payload.sourceCollectionID == collectionID
            ? nil
            : payload.sourceCollectionID

        isPerformingAction = true
        errorMessage = nil
        defer { isPerformingAction = false }
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            let update = try await repository.updateCollectionMemberships(
                itemIDs: itemIDs,
                snippetIDs: snippetIDs,
                from: sourceCollectionID,
                to: collectionID
            )
            for updated in update.items {
                rawItemsByID[updated.id] = updated
                if let index = items.firstIndex(where: { $0.id == updated.id }) {
                    items[index] = presentationBuilder.makeItem(from: updated)
                }
            }
            for updated in update.snippets {
                if let index = snippets.firstIndex(where: { $0.id == updated.id }) {
                    snippets[index] = updated
                }
            }
            showNotice(.assigned(collection.name))
            notifyLibraryChangedAfterDrop(changedSnippets: !update.snippets.isEmpty)
            DisplayPilotLog.clipboard.notice(
                "Clipboard library assignment persisted items=\(update.items.count, privacy: .public) snippets=\(update.snippets.count, privacy: .public) moved=\(sourceCollectionID != nil, privacy: .public)"
            )
        } catch {
            present(error)
        }
    }

    private func orderedKnownItemIDs(_ requestedIDs: [String]) -> [String] {
        let requested = Set(requestedIDs)
        return items.map(\.id).filter { requested.contains($0) && rawItemsByID[$0] != nil }
    }

    func reorderCollection(_ payload: ClipboardCollectionDragPayload, before targetID: String?) async {
        guard !isSessionSecuritySuspended,
              !isPerformingAction,
              payload.collectionID != targetID,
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
        isPerformingAction = true
        defer { isPerformingAction = false }
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            collections = try await repository.reorderCollections(orderedIDs: ids)
            notifyLibraryChangedAfterDrop(changedSnippets: false)
            DisplayPilotLog.clipboard.notice(
                "Clipboard library collection reorder persisted count=\(self.collections.count, privacy: .public)"
            )
        } catch {
            present(error)
        }
    }

    private func notifyLibraryChangedAfterDrop(changedSnippets: Bool) {
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        if changedSnippets {
            NotificationCenter.default.post(name: .displayPilotClipboardSnippetsDidChange, object: nil)
        }
    }
}
