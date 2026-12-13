import AppKit
import Foundation

let windowSwitcherWarmCacheMaxAge: TimeInterval = 120
let windowSwitcherWarmRefreshDelay: UInt64 = 240_000_000
let windowSwitcherEnrichmentDelay: UInt64 = 180_000_000
extension WindowSwitcherStore {
    var hasFreshWarmedItems: Bool {
        guard let warmedItemsCapturedAt else {
            return false
        }
        return !warmedItems.isEmpty &&
            warmedItemsAreAuthoritative &&
            Date().timeIntervalSince(warmedItemsCapturedAt) <= windowSwitcherWarmCacheMaxAge
    }

    func scheduleItemRefresh(
        reverse: Bool = false,
        delayNanoseconds: UInt64 = windowSwitcherWarmRefreshDelay,
        preservePresentedSnapshot: Bool = true
    ) {
        itemLoadTask?.cancel()
        itemLoadTask = Task { [weak self] in
            await Task.yield()
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled else {
                return
            }

            self?.startFastIndex(
                reverse: reverse,
                preservePresentedSnapshot: preservePresentedSnapshot
            )
        }
    }

    func warmUpItems() {
        guard settings.isEnabled, !isPresented else {
            return
        }

        itemLoadTask?.cancel()
        itemLoadTask = Task { [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self else {
                return
            }

            let startedAt = ContinuousClock.now
            let indexedItems: [WindowSwitcherItem]
            if let worker = self.fastIndexer as? any WindowSwitcherFastIndexWorking {
                indexedItems = await worker.fastIndexWindowsOffMain()
            } else {
                indexedItems = self.fastIndexer.fastIndexWindows()
            }
            guard !Task.isCancelled else {
                return
            }
            let eligibleIndexedItems = self.eligibleItemsBeforeEnrichment(indexedItems)
            AppIconCache.shared.prewarm(
                bundleIdentifiers: eligibleIndexedItems.map(\.bundleIdentifier)
            )

            let stagedItems = self.hasFreshWarmedItems
                ? WindowSwitcherEnrichmentMerger.reusingCachedEnrichment(
                    self.warmedItems,
                    in: eligibleIndexedItems
                )
                : eligibleIndexedItems
            self.warmedItems = stagedItems
            self.warmedItemsCapturedAt = Date()
            self.warmedItemsAreAuthoritative = false
            self.refreshPresentationState()

            let enrichedItems: [WindowSwitcherItem]
            if let worker = self.enricher as? any WindowSwitcherEnrichmentWorking {
                enrichedItems = await worker.enrichWindowsOffMain(from: eligibleIndexedItems)
            } else {
                enrichedItems = await self.enricher.enrichWindows(from: eligibleIndexedItems)
            }
            guard !Task.isCancelled else {
                return
            }

            self.warmedItems = self.eligibleItemsBeforeEnrichment(
                WindowSwitcherEnrichmentMerger.merge(
                    enrichedItems: enrichedItems,
                    into: eligibleIndexedItems
                )
            )
            self.warmedItemsCapturedAt = Date()
            self.warmedItemsAreAuthoritative = true
            if !self.isPresented {
                self.invalidatePreviewBindings(changingFrom: self.items, to: self.warmedItems)
                self.items = self.warmedItems
                self.restoreCachedPreviews(for: self.items)
                self.refreshPresentationState()
            }
            let elapsed = startedAt.duration(to: .now)
            Self.logger.info("Warmed \(eligibleIndexedItems.count, privacy: .public) switcher items in \(String(describing: elapsed), privacy: .public)")
        }
    }

    func loadItems(reverse: Bool = false) {
        startFastIndex(reverse: reverse)
    }

    func applyWarmedItemsIfAvailable(reverse: Bool) {
        guard hasFreshWarmedItems else {
            items = []
            return
        }

        let nextItems = WindowSwitcherEnrichmentMerger.deduplicatingItems(warmedItems).map { item in
            var item = item
            if cachedPreview(for: item) != nil {
                item.previewState = .captured
            }
            return item
        }
        invalidatePreviewBindings(changingFrom: items, to: nextItems)
        items = nextItems
        restoreCachedPreviews(for: items)
        resolveSelectionAfterLoad(
            selectedID: nil,
            reverse: reverse,
            refreshPresentation: false
        )
    }

    func resolveSelectionAfterLoad(
        selectedID: String?,
        reverse: Bool,
        refreshPresentation: Bool = true
    ) {
        let filtered = filteredItems
        guard !filtered.isEmpty else {
            selectedIndex = 0
            pendingAdvanceOffset = 0
            return
        }

        let baseIndex: Int
        if let selectedID,
           let preservedIndex = filtered.firstIndex(where: { $0.id == selectedID }) {
            baseIndex = preservedIndex
        } else {
            baseIndex = initialSelectionIndex()
        }

        let resolvedIndex = positiveModulo(baseIndex + pendingAdvanceOffset, filtered.count)
        selectedIndex = resolvedIndex
        pendingAdvanceOffset = 0
        if refreshPresentation {
            refreshPresentationState()
        }
    }

    private func initialSelectionIndex() -> Int {
        0
    }

    private func positiveModulo(_ value: Int, _ divisor: Int) -> Int {
        let remainder = value % divisor
        return remainder >= 0 ? remainder : remainder + divisor
    }

    func scheduleEnrichment(fastItems requestedFastItems: [WindowSwitcherItem]? = nil) {
        enrichmentTask?.cancel()
        let fastItems = requestedFastItems ?? items
        let scheduledExclusionGeneration = exclusionGeneration
        enrichmentTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: windowSwitcherEnrichmentDelay)
            guard !Task.isCancelled, let self else {
                self?.enrichmentTask = nil
                return
            }

            let selectedID = self.selectedItem?.id
            let startedAt = ContinuousClock.now
            let enrichedItems: [WindowSwitcherItem]
            if let worker = self.enricher as? any WindowSwitcherEnrichmentWorking {
                enrichedItems = await worker.enrichWindowsOffMain(from: fastItems)
            } else {
                enrichedItems = await self.enricher.enrichWindows(from: fastItems)
            }
            let mergedItems = WindowSwitcherEnrichmentMerger.merge(
                enrichedItems: enrichedItems,
                into: fastItems
            )
            guard !Task.isCancelled,
                  self.exclusionGeneration == scheduledExclusionGeneration else {
                self.enrichmentTask = nil
                return
            }

            self.warmedItems = self.eligibleItemsBeforeEnrichment(mergedItems)
            self.warmedItemsCapturedAt = Date()
            self.warmedItemsAreAuthoritative = true
            self.enrichmentTask = nil
            if self.isPresented, !self.presentationStability.isFrozen {
                self.items = self.warmedItems
                self.resolveSelectionAfterLoad(selectedID: selectedID, reverse: false)
                self.capturePreviews()
            }
            let elapsed = startedAt.duration(to: .now)
            WindowSwitcherPerformanceTracer.event("AX enrichment done")
            if elapsed > .milliseconds(800) {
                WindowSwitcherPerformanceTracer.slowPath("AX enrichment exceeded 800 ms: \(String(describing: elapsed))")
            }
            self.refreshPresentationState()
        }
        refreshPresentationState()
    }

}
