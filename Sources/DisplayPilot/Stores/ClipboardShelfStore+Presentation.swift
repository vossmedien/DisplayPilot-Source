import Foundation

@MainActor
extension ClipboardShelfStore {
    func present() {
        guard !isSessionSecuritySuspended,
              runtimeAccessProvider(.clipboardShelf),
              !isPresented, presentationTask == nil else { return }
        guard onRequestTransientPresentation?() != false else { return }
        if isPasting { invalidateTrackedActions() }
        notice = nil
        previewedItemID = nil
        searchText = ""
        selectedItemID = cells.first?.id
        presentationGeneration += 1
        let generation = presentationGeneration
        if settings.canAccessHistory {
            Task { [weak self] in
                await self?.refreshShelfMetadata(selectsStack: false)
            }
        }
        if let immediateService = destinationCaptureService as? any ClipboardImmediateDestinationCapturing {
            completePresentation(
                destination: immediateService.captureBaseDestinationImmediately(),
                generation: generation
            )
            return
        }
        presentationTask = Task { [weak self] in
            guard let self else { return }
            let capturedDestination = await self.destinationCaptureService.captureBaseDestination()
            guard !Task.isCancelled, generation == self.presentationGeneration else { return }
            self.completePresentation(destination: capturedDestination, generation: generation)
        }
    }

    func openSettings() {
        hide()
        onOpenSettings?()
    }

    func hide() {
        let wasActive = isPresented || presentationTask != nil
        presentationGeneration += 1
        invalidateTrackedActions()
        presentationTask?.cancel()
        presentationTask = nil
        destinationEnrichmentTask?.cancel()
        destinationEnrichmentTask = nil
        isPresented = false
        destination = nil
        searchTask?.cancel()
        noticeTask?.cancel()
        notice = nil
        pendingSnippetPrompt = nil
        pendingItemName = nil
        pendingSnippetDraft = nil
        snippetCommitContexts.removeAll(keepingCapacity: false)
        clearSequenceSelection()
        isPasting = false
        // Closing ordinary history must not invalidate the settings view's
        // authenticated vault. Protected and session-wide dismissal still lock.
        if scope == .protected || isProtectedVaultUnlocked || openedProtectedVaultForMove { lockProtectedVault() }
        trimWarmCache()
        if wasActive { onTransientDismissed?() }
    }

    func dismissForDirectPaste() {
        let wasPresented = isPresented
        isPresented = false
        if wasPresented { onTransientDismissed?() }
    }

    func restoreAfterDirectPasteFailure() {
        guard !isSessionSecuritySuspended,
              runtimeAccessProvider(.clipboardShelf),
              onRequestTransientPresentation?() != false else { return }
        isPresented = true
    }

    func togglePresentation() {
        (isPresented || presentationTask != nil) ? hide() : present()
    }

    private func completePresentation(destination: PasteDestinationContext?, generation: Int) {
        guard generation == presentationGeneration,
              !isSessionSecuritySuspended,
              runtimeAccessProvider(.clipboardShelf)
        else {
            if generation == presentationGeneration { presentationTask = nil }
            return
        }
        DisplayPilotPerformanceTracer.event("Clipboard-Presentation-Ready")
        self.destination = destination
        if !hasExplicitScopeSelection, activeStack != nil { scope = .stack }
        if settings.canAccessHistory {
            if baseScope != scope || (baseItems.isEmpty && baseSnippets.isEmpty) || baseRevision != repositoryRevision {
                load(query: "", isWarmUp: false)
            } else if !visibleContentMatchesBaseCache {
                apply(items: baseItems, snippets: baseSnippets, updatesBaseContent: false)
            }
        } else {
            loadState = .disabled
            clearVisibleItems()
        }
        isPresented = true
        presentationTask = nil
        enrichDestination(destination, generation: generation)
    }

    private func enrichDestination(_ base: PasteDestinationContext?, generation: Int) {
        guard !isSessionSecuritySuspended, let base else { return }
        let service = destinationCaptureService
        destinationEnrichmentTask?.cancel()
        destinationEnrichmentTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(120))
            } catch {
                return
            }
            let enriched = await service.enrichDestination(base)
            guard let self,
                  !Task.isCancelled,
                  generation == self.presentationGeneration,
                  self.isPresented,
                  self.runtimeAccessProvider(.clipboardShelf),
                  self.destination?.capturedAt == base.capturedAt
            else { return }
            self.destination = enriched
            self.destinationEnrichmentTask = nil
        }
    }

    private func clearVisibleItems() {
        cells = []
        rawItemsByID = [:]
        snippetsByCellID = [:]
        protectedRecordsByCellID = [:]
        selectedItemID = nil
        previewedItemID = nil
        clearSequenceSelection()
    }

    private var visibleContentMatchesBaseCache: Bool {
        let expectedIDs = baseSnippets.map {
            ClipboardShelfEntryIdentifier.snippet($0.id)
        } + baseItems.map(\.id)
        return cells.map(\.id) == expectedIDs
            && rawItemsByID.count == baseItems.count
            && snippetsByCellID.count == baseSnippets.count
    }

    private func trimWarmCache() {
        let maximumBytes = 64 * 1_024 * 1_024
        var retained: [ClipboardItem] = []
        var retainedBytes = 0
        for item in baseItems {
            guard item.totalByteCount <= maximumBytes - retainedBytes else { break }
            retained.append(item)
            retainedBytes += item.totalByteCount
        }
        baseItems = retained
        rawItemsByID = Dictionary(uniqueKeysWithValues: retained.map { ($0.id, $0) })
        snippetsByCellID = Dictionary(uniqueKeysWithValues: baseSnippets.map {
            (ClipboardShelfEntryIdentifier.snippet($0.id), $0)
        })
        if !isPresented {
            let retainedCells = cells.filter {
                rawItemsByID[$0.id] != nil || snippetsByCellID[$0.id] != nil
            }
            if retainedCells.count != cells.count {
                cells = retainedCells
            }
        }
    }
}
