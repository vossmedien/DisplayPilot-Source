import AppKit
import Foundation

extension WindowSwitcherStore {
    func restoreCachedPreviews(for items: [WindowSwitcherItem]) {
        for item in items {
            let protectionMode = privacyDecision(for: item).protectionMode
            let exclusionReason = exclusionContext.exclusionReason(for: item)
            guard hasLivePreviewPermission,
                  protectionMode == nil,
                  exclusionReason == nil else {
                previewsByItemID.removeValue(forKey: item.id)
                let reason: WindowSwitcherPreviewFallbackReason = protectionMode == nil && exclusionReason == nil
                    ? .permissionMissing
                    : Self.protectedPreviewReason
                setPreviewState(.unavailable(reason), itemID: item.id)
                previewCellsByItemID[item.id]?.update(
                    preview: nil,
                    state: .unavailable(reason)
                )
                continue
            }
            if let preview = cachedPreviewLookup(for: item)?.image {
                applyCachedPreview(preview, itemID: item.id)
                continue
            }
            if let preview = previewsByItemID[item.id] {
                applyCachedPreview(preview, itemID: item.id)
                continue
            }
            previewCellsByItemID[item.id]?.update(preview: nil, state: .pending)
        }
        if isPresented { refreshPresentationState() }
    }

    func cachedPreview(for item: WindowSwitcherItem) -> NSImage? {
        cachedPreviewLookup(for: item)?.image
    }

    func cachedPreviewLookup(
        for item: WindowSwitcherItem
    ) -> WindowSwitcherPreviewCacheLookup? {
        guard hasLivePreviewPermission,
              privacyDecision(for: item).protectionMode == nil,
              exclusionContext.exclusionReason(for: item) == nil,
              let key = WindowSwitcherPreviewCacheKey(item: item)
        else { return nil }
        return previewCache.lookup(for: key)
    }

    func applyPreviewBatch(
        _ batch: WindowSwitcherPreviewBatch,
        expectedKeys: [String: WindowSwitcherPreviewCacheKey]
    ) {
        previewCache.recordCaptureCompletions(batch.captured.count)
        var appliedCapture = false
        let capturedItemIDs = batch.capturedItemIDs + batch.captured.keys.filter {
            !batch.capturedItemIDs.contains($0)
        }
        for itemID in capturedItemIDs {
            guard let preview = batch.captured[itemID] else { continue }
            guard let item = item(withID: itemID),
                  privacyDecision(for: item).protectionMode == nil,
                  exclusionContext.exclusionReason(for: item) == nil,
                  let key = WindowSwitcherPreviewCacheKey(item: item),
                  expectedKeys[itemID] == key
            else {
                previewsByItemID.removeValue(forKey: itemID)
                previewCellsByItemID[itemID]?.update(
                    preview: nil,
                    state: .unavailable(Self.protectedPreviewReason)
                )
                continue
            }
            previewCache.insert(preview, for: key)
            previewRetryAttemptsByItemID.removeValue(forKey: itemID)
            setPreviewState(.captured, itemID: itemID)
            if previewsByItemID[itemID] !== preview {
                previewsByItemID[itemID] = preview
            }
            previewCellsByItemID[itemID]?.update(preview: preview, state: .captured)
            appliedCapture = true
        }

        for (itemID, reason) in batch.unavailable {
            guard let item = item(withID: itemID),
                  exclusionContext.exclusionReason(for: item) == nil,
                  let key = WindowSwitcherPreviewCacheKey(item: item),
                  expectedKeys[itemID] == key
            else { continue }
            guard privacyDecision(for: item).protectionMode == nil else {
                previewsByItemID.removeValue(forKey: itemID)
                setPreviewState(.unavailable(Self.protectedPreviewReason), itemID: itemID)
                previewCellsByItemID[itemID]?.update(
                    preview: nil,
                    state: .unavailable(Self.protectedPreviewReason)
                )
                continue
            }
            if let preview = previewsByItemID[itemID] {
                setPreviewState(.captured, itemID: itemID)
                previewCellsByItemID[itemID]?.update(preview: preview, state: .captured)
                continue
            }
            setPreviewState(.unavailable(reason), itemID: itemID)
            previewCellsByItemID[itemID]?.update(preview: nil, state: .unavailable(reason))
            scheduleBoundedPreviewRetry(itemID: itemID, reason: reason)
        }
        if appliedCapture {
            refreshPresentationState()
            recordColdPreviewVisibleIfNeeded()
        }
        prunePreviewCache()
    }

    func applyCachedPreview(_ preview: NSImage, itemID: String) {
        if previewsByItemID[itemID] !== preview {
            previewsByItemID[itemID] = preview
        }
        setPreviewState(.captured, itemID: itemID)
        previewCellsByItemID[itemID]?.update(preview: preview, state: .captured)
        recordCachedPreviewVisibleIfNeeded()
    }

    func markPreviewBudgetFallback(for items: [WindowSwitcherItem]) {
        guard !items.isEmpty else {
            return
        }

        for item in items {
            if hasLivePreviewPermission,
               privacyDecision(for: item).protectionMode == nil,
               let preview = cachedPreviewLookup(for: item)?.image ?? previewsByItemID[item.id] {
                applyCachedPreview(preview, itemID: item.id)
            } else {
                markPreviewUnavailable(itemID: item.id, reason: .captureDeferredByBudget)
            }
        }
    }

    func markPreviewUnavailable(itemID: String, reason: WindowSwitcherPreviewFallbackReason) {
        setPreviewState(.unavailable(reason), itemID: itemID)
        previewCellsByItemID[itemID]?.update(preview: nil, state: .unavailable(reason))
    }

    func markPreviewUnavailable(itemIDs: [String], reason: WindowSwitcherPreviewFallbackReason) {
        for itemID in itemIDs {
            markPreviewUnavailable(itemID: itemID, reason: reason)
        }
    }

    func scheduleBoundedPreviewRetry(
        itemID: String,
        reason: WindowSwitcherPreviewFallbackReason
    ) {
        guard reason == .identityChanged || reason == .captureFailedRetryable,
              previewRetryAttemptsByItemID[itemID, default: 0] < 1
        else { return }

        previewRetryAttemptsByItemID[itemID, default: 0] += 1
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            guard let self, self.isPresented, self.item(withID: itemID) != nil else { return }
            self.setPreviewState(.pending, itemID: itemID)
            self.previewCellsByItemID[itemID]?.update(preview: nil, state: .pending)
            if reason == .identityChanged {
                await self.refreshPreviewIdentityOnce(itemID: itemID)
            }
            self.capturePreviews()
        }
    }

    private func refreshPreviewIdentityOnce(itemID: String) async {
        guard let staleItem = item(withID: itemID) else { return }
        let refreshedItems: [WindowSwitcherItem]
        if let worker = enricher as? any WindowSwitcherEnrichmentWorking {
            refreshedItems = await worker.enrichWindowsOffMain(from: [staleItem])
        } else {
            refreshedItems = await enricher.enrichWindows(from: [staleItem])
        }
        guard isPresented,
              let refreshed = WindowSwitcherEnrichmentMerger.merge(
                  enrichedItems: refreshedItems,
                  into: [staleItem]
              ).first,
              let currentIndex = items.firstIndex(where: { $0.id == itemID })
        else { return }

        let replacement = staleItem.preservingPresentationIdentity(from: refreshed)
        let previousItems = items
        items[currentIndex] = replacement
        invalidatePreviewBindings(
            changingFrom: previousItems,
            to: items,
            authoritative: false
        )
        refreshPresentationState()
    }

    private func setPreviewState(_ state: WindowSwitcherPreviewState, itemID: String) {
        guard let index = items.firstIndex(where: { $0.id == itemID }),
              items[index].previewState != state
        else {
            return
        }

        items[index].previewState = state
    }

}
