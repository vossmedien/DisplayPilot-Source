import Foundation

extension WindowSwitcherStore {
    func loadInitialItems(reverse: Bool = false) {
        loadAllKnownItems(reverse: reverse)
    }

    func loadAllKnownItems(reverse: Bool = false) {
        guard let worker = indexer as? any WindowSwitcherCompleteIndexWorking else {
            applyCompleteIndex(indexer.indexWindows(), reverse: reverse, startedAt: .now)
            return
        }

        itemLoadTask?.cancel()
        itemLoadTask = Task { [weak self] in
            let startedAt = ContinuousClock.now
            let indexedItems = await worker.indexWindowsOffMain()
            guard !Task.isCancelled, let self else {
                return
            }
            self.applyCompleteIndex(indexedItems, reverse: reverse, startedAt: startedAt)
        }
    }

    private func applyCompleteIndex(
        _ indexedItems: [WindowSwitcherItem],
        reverse: Bool,
        startedAt: ContinuousClock.Instant
    ) {
        let currentItems = eligibleItemsBeforeEnrichment(
            WindowSwitcherEnrichmentMerger.deduplicatingItems(indexedItems)
        )
        let selectedID = selectedItem?.id
        invalidatePreviewBindings(changingFrom: items, to: currentItems)
        items = currentItems
        warmedItems = currentItems
        warmedItemsCapturedAt = Date()
        warmedItemsAreAuthoritative = true
        isLoadingItems = false
        resolveSelectionAfterLoad(selectedID: selectedID, reverse: reverse)
        itemLoadTask = nil
        refreshPresentationState()
        capturePreviews()
        commitPendingSelectionIfNeeded()

        let elapsed = startedAt.duration(to: .now)
        if elapsed > .milliseconds(250) {
            WindowSwitcherPerformanceTracer.slowPath("Complete window refresh exceeded 250 ms: \(String(describing: elapsed))")
        }
        Self.logger.info("Complete-indexed \(self.items.count, privacy: .public) switcher items in \(String(describing: elapsed), privacy: .public)")
    }
}
