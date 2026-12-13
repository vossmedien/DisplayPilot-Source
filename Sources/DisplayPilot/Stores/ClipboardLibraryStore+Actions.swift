import Foundation

@MainActor
extension ClipboardLibraryStore {
    func saveCollection(_ collection: ClipboardCollection) async {
        let succeeded = await performAction(success: .saved) { repository in
            try await repository.saveCollection(collection)
        }
        if succeeded { notifyLibraryChanged() }
    }

    func deleteCollection(_ collection: ClipboardCollection) async {
        let succeeded = await performAction(success: .deleted) { repository in
            try await repository.deleteCollection(id: collection.id)
        }
        if succeeded { notifyLibraryChanged() }
        if selection == .collection(collection.id) { selection = .history }
    }

    func saveSmartCollection(_ collection: SmartCollectionRule) async {
        let succeeded = await performAction(success: .saved) { repository in
            try await repository.saveSmartCollection(collection)
        }
        if succeeded { notifyLibraryChanged() }
    }

    func deleteSmartCollection(_ collection: SmartCollectionRule) async {
        let succeeded = await performAction(success: .deleted) { repository in
            try await repository.deleteSmartCollection(id: collection.id)
        }
        if succeeded { notifyLibraryChanged() }
        if selection == .smartCollection(collection.id) { selection = .history }
    }

    func saveSnippet(_ snippet: ClipboardSnippet) async {
        let succeeded = await performAction(success: .saved) { repository in
            try await repository.saveSnippet(snippet)
        }
        if succeeded {
            NotificationCenter.default.post(name: .displayPilotClipboardSnippetsDidChange, object: nil)
            notifyLibraryChanged()
        }
    }

    func deleteSnippet(_ snippet: ClipboardSnippet) async {
        let succeeded = await performAction(success: .deleted) { repository in
            try await repository.deleteSnippet(id: snippet.id)
        }
        if succeeded {
            NotificationCenter.default.post(name: .displayPilotClipboardSnippetsDidChange, object: nil)
            notifyLibraryChanged()
        }
    }

    func togglePinned(itemID: String) async {
        guard let item = rawItemsByID[itemID] else { return }
        await updateOrganization(
            itemID: itemID,
            isPinned: !item.isPinned,
            collectionIDs: item.collectionIDs
        )
    }

    func toggleCollection(_ collectionID: String, for itemID: String) async {
        guard let item = rawItemsByID[itemID] else { return }
        var memberships = item.collectionIDs
        if memberships.contains(collectionID) {
            memberships.remove(collectionID)
        } else {
            memberships.insert(collectionID)
        }
        await updateOrganization(itemID: itemID, isPinned: item.isPinned, collectionIDs: memberships)
    }

    func deleteSelectedItems() async {
        guard !isSessionSecuritySuspended else { return }
        let itemIDs = selectedItemIDs
        guard !itemIDs.isEmpty else { return }
        isPerformingAction = true
        errorMessage = nil
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            for itemID in itemIDs.sorted() { try await repository.delete(id: itemID) }
            selectedItemIDs.removeAll()
            showNotice(.deleted)
            reloadItems()
        } catch {
            present(error)
        }
        isPerformingAction = false
    }

    func deleteHistory(copiedAfter date: Date) async throws -> ClipboardRepositoryCleanupResult {
        guard !isSessionSecuritySuspended, !isPerformingAction else {
            return ClipboardRepositoryCleanupResult(removedItemCount: 0, removedBlobCount: 0, reclaimedBytes: 0)
        }
        isPerformingAction = true
        defer { isPerformingAction = false }
        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        let result = try await repository.deleteHistory(copiedAfter: date)
        selectedItemIDs.removeAll()
        reloadItems()
        notifyLibraryChanged()
        return result
    }

    func scanHistoryForSensitiveContent() async throws -> ClipboardSensitiveHistoryScanResult {
        guard !isSessionSecuritySuspended, !isPerformingAction else {
            return ClipboardSensitiveHistoryScanResult(scannedItemCount: 0, matchedItemIDs: [])
        }
        isPerformingAction = true
        defer { isPerformingAction = false }
        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        return try await sensitiveHistoryScanner.scan(repository: repository)
    }

    func deleteSensitiveHistory(
        _ result: ClipboardSensitiveHistoryScanResult
    ) async throws -> ClipboardRepositoryCleanupResult {
        guard !isSessionSecuritySuspended, !isPerformingAction else {
            return ClipboardRepositoryCleanupResult(removedItemCount: 0, removedBlobCount: 0, reclaimedBytes: 0)
        }
        isPerformingAction = true
        defer { isPerformingAction = false }
        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        let cleanup = try await repository.deleteItems(ids: result.matchedItemIDs)
        selectedItemIDs.subtract(result.matchedItemIDs)
        reloadItems()
        notifyLibraryChanged()
        return cleanup
    }

    func copyItem(id: String, asPlainText: Bool = false) async {
        guard !isSessionSecuritySuspended, let item = rawItemsByID[id] else {
            present(ClipboardLibraryError.itemUnavailable)
            return
        }
        isPerformingAction = true
        do {
            try await pasteService.copyOnly(item, asPlainText: asPlainText)
            showNotice(.copied)
        } catch {
            present(error)
        }
        isPerformingAction = false
    }

    func sendItem(id: String, to device: ClipboardSyncDevice, using syncStore: ClipboardSyncStore) async {
        guard !isSessionSecuritySuspended, let item = rawItemsByID[id] else {
            present(ClipboardLibraryError.itemUnavailable)
            return
        }
        isPerformingAction = true
        do {
            try await syncStore.send(item, to: device)
            showNotice(.sent(device.alias))
        } catch {
            present(error)
        }
        isPerformingAction = false
    }

    func copySnippet(_ snippet: ClipboardSnippet) async {
        await prepareSnippetCopy(snippet)
    }

    private func updateOrganization(
        itemID: String,
        isPinned: Bool,
        collectionIDs: Set<String>
    ) async {
        isPerformingAction = true
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            let updated = try await repository.updateOrganization(
                itemID: itemID,
                isPinned: isPinned,
                collectionIDs: collectionIDs
            )
            rawItemsByID[itemID] = updated
            if let index = items.firstIndex(where: { $0.id == itemID }) {
                items[index] = presentationBuilder.makeItem(from: updated)
            }
            notifyLibraryChanged()
        } catch {
            present(error)
        }
        isPerformingAction = false
    }

    @discardableResult
    private func performAction(
        success: ClipboardLibraryNotice,
        operation: (any ClipboardRepositoryAccess) async throws -> Void
    ) async -> Bool {
        guard !isSessionSecuritySuspended else { return false }
        isPerformingAction = true
        errorMessage = nil
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            try await operation(repository)
            showNotice(success)
            reload()
            isPerformingAction = false
            return true
        } catch {
            present(error)
        }
        isPerformingAction = false
        return false
    }

    private func notifyLibraryChanged() {
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
    }
}
