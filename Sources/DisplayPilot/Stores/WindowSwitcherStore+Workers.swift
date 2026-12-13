import Foundation

extension WindowSwitcherStore {
    func startFastIndex(
        reverse: Bool,
        preservePresentedSnapshot: Bool = false
    ) {
        let selectedID = selectedItem?.id
        isLoadingItems = items.isEmpty
        refreshPresentationState()
        guard let worker = fastIndexer as? any WindowSwitcherFastIndexWorking else {
            let startedAt = ContinuousClock.now
            applyFastIndex(
                fastIndexer.fastIndexWindows(),
                selectedID: selectedID,
                reverse: reverse,
                preservePresentedSnapshot: preservePresentedSnapshot,
                startedAt: startedAt
            )
            return
        }

        itemLoadTask?.cancel()
        itemLoadTask = Task { [weak self] in
            let startedAt = ContinuousClock.now
            let indexedItems = await worker.fastIndexWindowsOffMain()
            guard !Task.isCancelled, let self else {
                return
            }
            self.applyFastIndex(
                indexedItems,
                selectedID: selectedID,
                reverse: reverse,
                preservePresentedSnapshot: preservePresentedSnapshot,
                startedAt: startedAt
            )
        }
    }

    func applyFastIndex(
        _ indexedItems: [WindowSwitcherItem],
        selectedID: String?,
        reverse: Bool,
        preservePresentedSnapshot: Bool,
        startedAt: ContinuousClock.Instant
    ) {
        let eligibleIndexedItems = eligibleItemsBeforeEnrichment(indexedItems)
        let currentItems = eligibleItemsBeforeEnrichment(
            WindowSwitcherEnrichmentMerger.deduplicatingItems(
                mergedWithFreshWarmCache(eligibleIndexedItems)
            )
        )
        warmedItems = currentItems
        warmedItemsCapturedAt = Date()
        warmedItemsAreAuthoritative = false
        let keepsCurrentSnapshot = preservePresentedSnapshot &&
            isPresented &&
            presentationStability.isFrozen &&
            !items.isEmpty
        if keepsCurrentSnapshot {
            retainFrozenPreviewBindings(matching: currentItems)
        } else {
            invalidatePreviewBindings(
                changingFrom: items,
                to: currentItems,
                authoritative: false
            )
            items = currentItems
            isLoadingItems = false
            resolveSelectionAfterLoad(selectedID: selectedID, reverse: reverse)
        }
        isLoadingItems = false
        itemLoadTask = nil
        refreshPresentationState()
        if !keepsCurrentSnapshot {
            capturePreviews()
        }
        scheduleEnrichment(fastItems: eligibleIndexedItems)
        commitPendingSelectionIfNeeded()

        let elapsed = startedAt.duration(to: .now)
        WindowSwitcherPerformanceTracer.event("Fast index done")
        if elapsed > .milliseconds(80) {
            WindowSwitcherPerformanceTracer.slowPath(
                "Fast index exceeded 80 ms: \(String(describing: elapsed))"
            )
        }
        Self.logger.info(
            "Fast-indexed \(self.items.count, privacy: .public) switcher items in \(String(describing: elapsed), privacy: .public)"
        )
    }

    private func mergedWithFreshWarmCache(_ indexedItems: [WindowSwitcherItem]) -> [WindowSwitcherItem] {
        guard let warmedItemsCapturedAt,
              Date().timeIntervalSince(warmedItemsCapturedAt) <= windowSwitcherWarmCacheMaxAge,
              !warmedItems.isEmpty,
              warmedItemsAreAuthoritative
        else {
            return indexedItems
        }

        return WindowSwitcherEnrichmentMerger.reusingCachedEnrichment(
            warmedItems,
            in: indexedItems
        )
    }
}
