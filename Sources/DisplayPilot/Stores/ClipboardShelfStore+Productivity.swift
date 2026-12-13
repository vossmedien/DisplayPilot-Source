import Foundation

@MainActor
extension ClipboardShelfStore {
    func togglePinnedSelection() {
        guard !isSessionSecuritySuspended,
              let selectedItemID, rawItemsByID[selectedItemID] != nil else { return }
        togglePinned(itemID: selectedItemID)
    }

    func togglePinned(itemID: String) {
        guard !isSessionSecuritySuspended,
              let item = rawItemsByID[itemID] else { return }
        updateOrganization(itemID: itemID, isPinned: !item.isPinned, collectionIDs: item.collectionIDs)
    }

    func toggleCollection(_ collectionID: String) {
        guard !isSessionSecuritySuspended, let selectedItemID else { return }
        if var snippet = snippetsByCellID[selectedItemID] {
            if snippet.collectionIDs.contains(collectionID) {
                snippet.collectionIDs.remove(collectionID)
            } else {
                snippet.collectionIDs.insert(collectionID)
            }
            updateSnippetOrganization(snippet, cellID: selectedItemID)
            return
        }
        guard let item = rawItemsByID[selectedItemID] else { return }
        var memberships = item.collectionIDs
        if memberships.contains(collectionID) {
            memberships.remove(collectionID)
        } else {
            memberships.insert(collectionID)
        }
        updateOrganization(itemID: selectedItemID, isPinned: item.isPinned, collectionIDs: memberships)
    }

    private func updateOrganization(itemID: String, isPinned: Bool, collectionIDs: Set<String>) {
        guard let token = beginTrackedAction() else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                guard self.isTrackedActionCurrent(token) else { return }
                let updated = try await repository.updateOrganization(
                    itemID: itemID,
                    isPinned: isPinned,
                    collectionIDs: collectionIDs
                )
                guard self.isTrackedActionCurrent(token) else { return }
                self.applyOrganizationUpdate(updated)
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
                self.showNotice(.organizationUpdated)
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard shelf organization update failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
    }

    func applyOrganizationUpdate(_ item: ClipboardItem) {
        rawItemsByID[item.id] = item
        if let index = baseItems.firstIndex(where: { $0.id == item.id }) { baseItems[index] = item }
        let collectionNamesByID = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0.name) })
        cells.first(where: { $0.id == item.id })?.update(item: presentationBuilder.makeItem(
            from: item,
            collectionNamesByID: collectionNamesByID
        ))
        switch scope {
        case .pinned where !item.isPinned:
            removeVisibleItem(id: item.id)
        case .collection(let id) where !item.collectionIDs.contains(id):
            removeVisibleItem(id: item.id)
        case .smartCollection:
            load(query: searchText, isWarmUp: false)
        default:
            break
        }
    }

    func removeVisibleItem(id: String, preferredIndex: Int? = nil) {
        let previousIndex = preferredIndex ?? cells.firstIndex(where: { $0.id == id }) ?? 0
        baseItems.removeAll { $0.id == id }
        if let snippet = snippetsByCellID[id] {
            baseSnippets.removeAll { $0.id == snippet.id }
        }
        rawItemsByID[id] = nil
        snippetsByCellID[id] = nil
        sequenceSelectionItemIDs.removeAll { $0 == id }
        cells.removeAll { $0.id == id }
        previewedItemID = nil
        selectedItemID = cells.isEmpty ? nil : cells[min(previousIndex, cells.count - 1)].id
        loadState = cells.isEmpty ? .empty : .ready
    }

}
