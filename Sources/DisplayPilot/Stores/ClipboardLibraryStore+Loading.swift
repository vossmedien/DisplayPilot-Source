import Foundation

@MainActor
extension ClipboardLibraryStore {
    /// Loads only the small encrypted metadata set needed by the Command Palette
    /// and Quick Panel. It deliberately does not start history queries, source
    /// faceting, pasteboard capture, timers, or observers.
    func prepareCommandMetadata() async {
        guard !isSessionSecuritySuspended, isEnabled else { return }
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            async let loadedCollections = repository.collections()
            async let loadedSnippets = repository.snippets()
            let metadata = try await (loadedCollections, loadedSnippets)
            guard !Task.isCancelled, !isSessionSecuritySuspended, isEnabled else { return }
            collections = metadata.0
            snippets = metadata.1
        } catch {
            guard !Task.isCancelled else { return }
            DisplayPilotLog.clipboard.error(
                "Command metadata loading failed without content disclosure"
            )
        }
    }

    func reload() {
        guard !isSessionSecuritySuspended else { return }
        guard isEnabled else {
            settingsDidChange()
            return
        }
        generation += 1
        let currentGeneration = generation
        loadTask?.cancel()
        loadState = .loading
        errorMessage = nil
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                async let collections = repository.collections()
                async let smartCollections = repository.smartCollections()
                async let snippets = repository.snippets()
                async let activeStack = repository.activeStack()
                let metadata = try await (collections, smartCollections, snippets, activeStack)
                guard !Task.isCancelled, currentGeneration == self.generation else { return }
                self.collections = metadata.0
                self.smartCollections = metadata.1
                self.snippets = metadata.2
                self.activeStack = metadata.3
                self.reloadSourceContexts(repository: repository)
                self.validateSelection()
                try await self.loadItems(repository: repository, generation: currentGeneration)
            } catch {
                guard !Task.isCancelled, currentGeneration == self.generation else { return }
                self.loadState = .failed
                self.present(error)
            }
        }
    }

    func reloadItems() {
        guard !isSessionSecuritySuspended else { return }
        guard isEnabled else {
            settingsDidChange()
            return
        }
        generation += 1
        let currentGeneration = generation
        loadTask?.cancel()
        if items.isEmpty { loadState = .loading }
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                try await self.loadItems(repository: repository, generation: currentGeneration)
            } catch {
                guard !Task.isCancelled, currentGeneration == self.generation else { return }
                self.loadState = .failed
                self.present(error)
            }
        }
    }

    func apply(
        _ rawItems: [ClipboardItem],
        preparedItems: [ClipboardShelfPresentationItem]? = nil
    ) {
        guard !isSessionSecuritySuspended else { return }
        rawItemsByID = Dictionary(uniqueKeysWithValues: rawItems.map { ($0.id, $0) })
        mergeSourceContexts(from: rawItems)
        items = preparedItems ?? rawItems.map { presentationBuilder.makeItem(from: $0) }
        selectedItemIDs.formIntersection(Set(rawItemsByID.keys))
        loadState = items.isEmpty ? .empty : .ready
    }

    private func loadItems(
        repository: any ClipboardRepositoryAccess,
        generation currentGeneration: Int
    ) async throws {
        if selection == .snippets {
            guard !Task.isCancelled, currentGeneration == generation else { return }
            apply([])
            loadState = snippets.isEmpty ? .empty : .ready
            return
        }
        var query = ClipboardSearchQuery(text: searchText, limit: 200)
        let loaded: [ClipboardItem]
        switch selection {
        case .history:
            loaded = try await repository.search(query)
        case .pinned:
            query.pinnedOnly = true
            loaded = try await repository.search(query)
        case .classification(let classification):
            query.classifications = [classification]
            loaded = try await repository.search(query)
        case .sourceApplication(let bundleIdentifier):
            query.sourceBundleIdentifiers = [bundleIdentifier]
            loaded = try await repository.search(query)
        case .display(let identifier):
            query.displayIdentifiers = [identifier]
            loaded = try await repository.search(query)
        case .workspace(let identifier):
            query.workspaceIdentifiers = [identifier]
            loaded = try await repository.search(query)
        case .project(let identifier):
            query.projectIdentifiers = [identifier]
            loaded = try await repository.search(query)
        case .collection(let id):
            loaded = try await repository.items(inCollection: id, matching: query, beforeSequence: nil)
        case .smartCollection(let id):
            guard let rule = smartCollections.first(where: { $0.id == id }) else {
                throw ClipboardLibraryError.collectionUnavailable
            }
            loaded = try await repository.items(matching: rule, query: query)
        case .stack:
            loaded = try await loadStackItems(repository: repository)
        case .snippets:
            loaded = []
        }
        guard !Task.isCancelled, currentGeneration == generation else { return }
        let builder = presentationBuilder
        let preparationTask = Task.detached(priority: .userInitiated) {
            loaded.compactMap { item in
                Task.isCancelled ? nil : builder.makeItem(from: item)
            }
        }
        let preparedItems = await withTaskCancellationHandler {
            await preparationTask.value
        } onCancel: {
            preparationTask.cancel()
        }
        guard !Task.isCancelled, currentGeneration == generation else { return }
        apply(loaded, preparedItems: preparedItems)
    }

    private func validateSelection() {
        switch selection {
        case .collection(let id) where !collections.contains(where: { $0.id == id }):
            selection = .history
        case .smartCollection(let id) where !smartCollections.contains(where: { $0.id == id }):
            selection = .history
        case .stack where activeStack == nil:
            selection = .history
        default:
            break
        }
    }

    private func loadStackItems(repository: any ClipboardRepositoryAccess) async throws -> [ClipboardItem] {
        guard var stack = activeStack else { return [] }
        var loaded: [ClipboardItem] = []
        for id in stack.remainingItemIDs {
            if let item = try await repository.item(id: id) { loaded.append(item) }
        }
        let availableIDs = Set(loaded.map(\.id))
        if availableIDs.count != stack.remainingCount {
            stack.removeMissingItems(availableIDs)
            if stack.isActive {
                try await repository.saveStack(stack)
                activeStack = stack
            } else {
                try await repository.deleteStack(id: stack.id)
                activeStack = nil
            }
        }
        return loaded
    }

}
