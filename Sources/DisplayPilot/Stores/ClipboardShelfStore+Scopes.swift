import Foundation

@MainActor
extension ClipboardShelfStore {
    func selectScope(_ value: ClipboardShelfScope) {
        guard !isSessionSecuritySuspended,
              scopeOptions.contains(where: { $0.scope == value }) else { return }
        guard value != scope else { return }
        hasExplicitScopeSelection = true
        if scope == .protected, value != .protected { lockProtectedVault() }
        scope = value
        searchText = ""
        cells = []
        rawItemsByID = [:]
        snippetsByCellID = [:]
        selectedItemID = nil
        previewedItemID = nil
        clearSequenceSelection()
        protectedVaultError = nil
        if value == .protected {
            loadState = .protectedLocked
            return
        }
        load(query: "", isWarmUp: false)
    }

    func cycleScope(_ direction: ClipboardShelfNavigationDirection) {
        let options = scopeOptions
        guard options.count > 1 else { return }
        let currentIndex = options.firstIndex { $0.scope == scope } ?? 0
        let nextIndex: Int
        switch direction {
        case .previous: nextIndex = (currentIndex - 1 + options.count) % options.count
        case .next: nextIndex = (currentIndex + 1) % options.count
        }
        selectScope(options[nextIndex].scope)
    }

    func toggleStackMode() {
        guard activeStack != nil || isStackMode else { return }
        selectScope(isStackMode ? .history : .stack)
    }

    func refreshStackState(selectsStack: Bool) async {
        await refreshShelfMetadata(selectsStack: selectsStack)
    }

    func refreshShelfMetadata(selectsStack: Bool) async {
        guard !isSessionSecuritySuspended else { return }
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            async let collectionsRequest = repository.collections()
            async let smartCollectionsRequest = repository.smartCollections()
            async let snippetsRequest = repository.snippets()
            async let stackRequest = repository.activeStack()
            async let protectedRecordsRequest = sensitiveVault.hasStoredRecords()
            let metadata = try await (
                collectionsRequest,
                smartCollectionsRequest,
                snippetsRequest,
                stackRequest,
                protectedRecordsRequest
            )
            guard !Task.isCancelled,
                  !isSessionSecuritySuspended,
                  runtimeAccessProvider(.clipboardShelf)
            else { return }
            collections = metadata.0
            smartCollections = metadata.1
            snippets = metadata.2
            activeStack = metadata.3
            hasProtectedVaultRecords = metadata.4
            let previousScope = scope
            if (selectsStack || !hasExplicitScopeSelection), activeStack != nil {
                scope = .stack
            } else if !scopeOptions.contains(where: { $0.scope == scope }) {
                scope = .history
            }
            if previousScope != scope, isPresented {
                cells = []
                rawItemsByID = [:]
                snippetsByCellID = [:]
                selectedItemID = nil
                // Metadata can finish after the shelf is already visible and
                // the user has begun typing. Preserve that committed query
                // when an active stack changes the implicit scope; otherwise
                // a late unfiltered load can overwrite the search results
                // while the search field still shows the user's text.
                load(query: searchText, isWarmUp: false)
            } else if !cells.isEmpty {
                await refreshPresentationMetadata()
            }
        } catch {
            guard !Task.isCancelled,
                  !isSessionSecuritySuspended,
                  runtimeAccessProvider(.clipboardShelf)
            else { return }
            collections = []
            smartCollections = []
            snippets = []
            activeStack = nil
            if scope != .history, scope != .pinned, scope != .protected, scope != .snippets { scope = .history }
            DisplayPilotLog.clipboard.error("Clipboard shelf metadata load failed without content disclosure")
        }
    }
}
