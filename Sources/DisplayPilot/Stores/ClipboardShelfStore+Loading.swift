import Foundation

@MainActor
extension ClipboardShelfStore {
    func warmUp() {
        guard !isSessionSecuritySuspended,
              !isPresented, settings.canAccessHistory else { return }
        load(query: "", isWarmUp: true)
        Task { [weak self] in await self?.refreshShelfMetadata(selectsStack: false) }
    }

    func updateSearch(with character: String) {
        guard isPresented, !character.isEmpty else { return }
        replaceSearch(with: searchText + character)
    }

    func replaceSearch(with value: String) {
        guard isPresented else { return }
        let boundedValue = ClipboardShelfSearchInput.editingValue(value)
        guard boundedValue != searchText else { return }
        searchText = boundedValue
        scheduleSearch()
    }

    func deleteBackwardSearchCharacter() {
        guard isPresented, !searchText.isEmpty else { return }
        searchText.removeLast()
        scheduleSearch()
    }

    func clearSearch() {
        guard !searchText.isEmpty else { return }
        searchText = ""
        requestSearchFocus()
        scheduleSearch()
    }

    func load(query: String, isWarmUp: Bool) {
        let query = ClipboardShelfSearchInput.normalized(query)
        if scope == .protected, !isSessionSecuritySuspended {
            loadProtectedVault(query: query)
            return
        }
        guard !isSessionSecuritySuspended, settings.canAccessHistory else {
            loadState = .disabled
            return
        }
        let repository: any ClipboardRepositoryAccess
        do {
            repository = try repositoryProvider.repository()
        } catch {
            if !isWarmUp { loadState = .failed }
            return
        }
        loadGeneration += 1
        let generation = loadGeneration
        let requestedRepositoryRevision = repositoryRevision
        loadTask?.cancel()
        if !isWarmUp, cells.isEmpty { loadState = .loading }
        let limit = settings.maximumShelfItems
        let requestedScope = scope
        loadTask = Task { [weak self] in
            do {
                try await repository.prepare()
                guard let self else { return }
                let content = try await self.content(
                    for: requestedScope,
                    query: query,
                    limit: limit,
                    repository: repository
                )
                let builder = self.presentationBuilder
                let collectionNamesByID = Dictionary(
                    uniqueKeysWithValues: self.collections.map { ($0.id, $0.name) }
                )
                let preparationTask = Task.detached(priority: .userInitiated) {
                    ClipboardShelfPresentationPreparation.makeItems(
                        builder: builder,
                        items: content.items,
                        snippets: content.snippets,
                        collectionNamesByID: collectionNamesByID
                    )
                }
                let preparedPresentations = await withTaskCancellationHandler {
                    await preparationTask.value
                } onCancel: {
                    preparationTask.cancel()
                }
                guard generation == self.loadGeneration, self.scope == requestedScope, !Task.isCancelled else { return }
                self.apply(
                    items: content.items,
                    snippets: content.snippets,
                    preparedPresentations: preparedPresentations,
                    updatesBaseContent: query.isEmpty
                )
                if query.isEmpty { self.baseRevision = requestedRepositoryRevision }
            } catch {
                guard let self, generation == self.loadGeneration, !Task.isCancelled else { return }
                if !isWarmUp { self.loadState = .failed }
                DisplayPilotLog.clipboard.error("Clipboard shelf load failed without content disclosure")
            }
        }
    }

    func apply(
        items: [ClipboardItem],
        snippets: [ClipboardSnippet],
        preparedPresentations: [String: ClipboardShelfPresentationItem] = [:],
        updatesBaseContent: Bool
    ) {
        guard !isSessionSecuritySuspended else { return }
        if updatesBaseContent {
            baseItems = items
            baseSnippets = snippets
            baseScope = scope
        }
        rawItemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        snippetsByCellID = Dictionary(uniqueKeysWithValues: snippets.map {
            (ClipboardShelfEntryIdentifier.snippet($0.id), $0)
        })
        presentationItemsByID.merge(preparedPresentations) { _, prepared in prepared }
        let existing = Dictionary(uniqueKeysWithValues: cells.map { ($0.id, $0) })
        let collectionNamesByID = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0.name) })
        let snippetCells = snippets.map { snippet in
            let cellID = ClipboardShelfEntryIdentifier.snippet(snippet.id)
            let presentation = preparedPresentations[cellID]
                ?? presentationItemsByID[cellID]
                ?? presentationBuilder.makeItem(from: snippet, collectionNamesByID: collectionNamesByID)
            if let cell = existing[presentation.id] {
                cell.update(item: presentation)
                return cell
            }
            return ClipboardShelfCellModel(item: presentation)
        }
        let itemCells = items.map { item in
            let presentation = preparedPresentations[item.id]
                ?? presentationItemsByID[item.id]
                ?? presentationBuilder.makeItem(from: item, collectionNamesByID: collectionNamesByID)
            if let cell = existing[item.id] {
                cell.update(item: presentation)
                return cell
            }
            return ClipboardShelfCellModel(item: presentation)
        }
        cells = snippetCells + itemCells
        selectedItemID = cells.first?.id
        if previewedItemID != nil, previewedCell == nil { previewedItemID = nil }
        loadState = cells.isEmpty ? .empty : .ready
        schedulePreviews(for: items)
    }

    func refreshPresentationMetadata() async {
        let collectionNamesByID = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0.name) })
        let items = Array(rawItemsByID.values)
        let snippets = Array(snippetsByCellID.values)
        let builder = presentationBuilder
        let preparationTask = Task.detached(priority: .userInitiated) {
            ClipboardShelfPresentationPreparation.makeItems(
                builder: builder,
                items: items,
                snippets: snippets,
                collectionNamesByID: collectionNamesByID
            )
        }
        let prepared = await withTaskCancellationHandler {
            await preparationTask.value
        } onCancel: {
            preparationTask.cancel()
        }
        guard !Task.isCancelled, !isSessionSecuritySuspended else { return }
        presentationItemsByID.merge(prepared) { _, refreshed in refreshed }
        for cell in cells {
            if let presentation = prepared[cell.id] { cell.update(item: presentation) }
        }
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        searchTask = nil
        // A result for the previous query must not publish while the debounce
        // for the new query is still running. This also cancels a cold base
        // load when the user starts typing immediately after presentation.
        invalidatePendingRepositoryLoad()
        let input = searchText
        let query = ClipboardShelfSearchInput.normalized(input)
        if query.isEmpty {
            if baseScope == scope, baseRevision == repositoryRevision {
                apply(items: baseItems, snippets: baseSnippets, updatesBaseContent: false)
            } else {
                load(query: "", isWarmUp: false)
            }
            return
        }
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled, let self, self.searchText == input else { return }
            self.load(query: query, isWarmUp: false)
        }
    }

    /// Returning to the cached base content is a new visible state. A delayed
    /// filtered repository request must not be allowed to overwrite it after it
    /// completes, even if the underlying repository does not promptly honour
    /// task cancellation.
    private func invalidatePendingRepositoryLoad() {
        loadGeneration &+= 1
        loadTask?.cancel()
        loadTask = nil
    }

}

private enum ClipboardShelfPresentationPreparation {
    nonisolated static func makeItems(
        builder: ClipboardShelfPresentationBuilder,
        items: [ClipboardItem],
        snippets: [ClipboardSnippet],
        collectionNamesByID: [String: String]
    ) -> [String: ClipboardShelfPresentationItem] {
        var presentations: [String: ClipboardShelfPresentationItem] = [:]
        presentations.reserveCapacity(items.count + snippets.count)
        for item in items where !Task.isCancelled {
            presentations[item.id] = builder.makeItem(
                from: item,
                collectionNamesByID: collectionNamesByID
            )
        }
        for snippet in snippets where !Task.isCancelled {
            let presentation = builder.makeItem(
                from: snippet,
                collectionNamesByID: collectionNamesByID
            )
            presentations[presentation.id] = presentation
        }
        return presentations
    }
}
