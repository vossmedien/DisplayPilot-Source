import Foundation
import CoreGraphics

private let windowSwitcherPreviewCaptureLimit = 24

struct WindowSwitcherPreviewCaptureSignature: Equatable {
    let requests: [WindowSwitcherPreviewRequest]
    let pixelSize: CGSize
}

extension WindowSwitcherStore {
    func capturePreviews() {
        guard isPresented, settings.appearanceStyle == .thumbnails else {
            return
        }
        synchronizePreviewPermissionState()

        let previewEligibleItems = filteredItems.filter {
            privacyDecision(for: $0).protectionMode == nil
        }
        let session = WindowSwitcherPreviewSession(
            items: previewEligibleItems,
            selectedItemID: selectedItem?.id,
            captureLimit: windowSwitcherPreviewCaptureLimit
        )
        let visibleItems = session.capturedItems
        let previewPixelSize = settings.thumbnailSize
            .layout(itemCount: filteredItems.count)
            .maxPreviewPixelSize
        markPreviewBudgetFallback(for: session.fallbackItems)

        let desiredRequests = visibleItems.compactMap(desiredPreviewRequest(for:))
        let signature = WindowSwitcherPreviewCaptureSignature(
            requests: desiredRequests,
            pixelSize: previewPixelSize
        )
        if previewTask != nil, activePreviewCaptureSignature == signature {
            WindowSwitcherPerformanceTracer.event("Preview capture already in flight")
            return
        }

        guard hasLivePreviewPermission else {
            markPreviewUnavailable(itemIDs: visibleItems.map(\.id), reason: .permissionMissing)
            return
        }

        let visibleRequests = visibleItems.compactMap(previewRequest(for:))
        refreshPresentationState()
        guard !visibleRequests.isEmpty else {
            cancelActivePreviewCapture()
            WindowSwitcherPerformanceTracer.event("Visible previews served from cache")
            Self.logger.info("Visible window switcher previews served from cache")
            return
        }

        startPreviewCapture(
            requests: visibleRequests,
            pixelSize: previewPixelSize,
            signature: signature
        )
    }

    private func desiredPreviewRequest(for item: WindowSwitcherItem) -> WindowSwitcherPreviewRequest? {
        guard privacyDecision(for: item).protectionMode == nil,
              let windowID = item.windowID
        else {
            return nil
        }
        return previewRequestIdentity(for: item, windowID: windowID)
    }

    private func previewRequest(for item: WindowSwitcherItem) -> WindowSwitcherPreviewRequest? {
        guard privacyDecision(for: item).protectionMode == nil else {
            markPreviewUnavailable(itemID: item.id, reason: Self.protectedPreviewReason)
            return nil
        }
        if case .unavailable(let reason) = item.previewState {
            switch reason {
            case .minimized, .windowReferenceMissing, .captureUnsupported:
                // A fresh index or the next switcher presentation may provide a
                // new identity. Re-running the same rejected request while this
                // presentation is unchanged only burns capture and AX budget.
                return nil
            case .identityChanged, .captureFailedRetryable:
                if previewRetryAttemptsByItemID[item.id, default: 0] >= 1 {
                    return nil
                }
            case .permissionMissing, .captureDeferredByBudget, .privacyProtected:
                break
            }
        }
        if let cachedPreview = cachedPreviewLookup(for: item) {
            applyCachedPreview(cachedPreview.image, itemID: item.id)
            if !cachedPreview.needsRefresh { return nil }
        } else if hasLivePreviewPermission,
                  let retainedPreview = previewsByItemID[item.id],
                  let key = WindowSwitcherPreviewCacheKey(item: item) {
            previewCache.insert(retainedPreview, for: key)
            applyCachedPreview(retainedPreview, itemID: item.id)
            return nil
        }
        guard let windowID = item.windowID else {
            markPreviewUnavailable(
                itemID: item.id,
                reason: item.isMinimized ? .minimized : .windowReferenceMissing
            )
            return nil
        }
        return previewRequestIdentity(for: item, windowID: windowID)
    }

    private func previewRequestIdentity(
        for item: WindowSwitcherItem,
        windowID: CGWindowID
    ) -> WindowSwitcherPreviewRequest {
        WindowSwitcherPreviewRequest(
            itemID: item.id,
            windowID: windowID,
            processIdentifier: item.processIdentifier,
            bundleIdentifier: item.bundleIdentifier,
            processGeneration: item.processGeneration,
            sourceFrame: item.frame,
            windowTitle: item.windowTitle,
            expectedTitleFingerprint: item.captureTitleFingerprint,
            isMinimized: item.isMinimized
        )
    }

    private func startPreviewCapture(
        requests: [WindowSwitcherPreviewRequest],
        pixelSize: CGSize,
        signature: WindowSwitcherPreviewCaptureSignature
    ) {
        cancelActivePreviewCapture()
        previewCache.recordCaptureAttempts(requests.count)
        let metrics = previewCache.metrics().privacySafeDescription
        Self.logger.info(
            "Preview capture starting requests=\(requests.count, privacy: .public) \(metrics, privacy: .public)"
        )
        previewCaptureGeneration += 1
        let generation = previewCaptureGeneration
        let expectedExclusionGeneration = exclusionGeneration
        let expectedKeys = Dictionary(uniqueKeysWithValues: requests.compactMap { request in
            item(withID: request.itemID).flatMap { item in
                WindowSwitcherPreviewCacheKey(item: item).map { (request.itemID, $0) }
            }
        })
        activePreviewCaptureSignature = signature
        previewTask = Task { [weak self] in
            guard let self else {
                return
            }

            defer {
                if self.previewCaptureGeneration == generation {
                    self.previewTask = nil
                    self.activePreviewCaptureSignature = nil
                }
            }

            let startedAt = ContinuousClock.now
            var didLogFirstPreview = false
            for await batch in self.previewCapture.previewBatches(for: requests, maxPixelSize: pixelSize) {
                guard !Task.isCancelled,
                      self.isPresented,
                      self.previewCaptureGeneration == generation,
                      self.exclusionGeneration == expectedExclusionGeneration
                else {
                    return
                }

                self.applyPreviewBatch(batch, expectedKeys: expectedKeys)
                if !didLogFirstPreview, !batch.captured.isEmpty {
                    self.logFirstPreview(startedAt: startedAt)
                    didLogFirstPreview = true
                }
            }
            WindowSwitcherPerformanceTracer.event("Visible previews done")
            Self.logger.info("Visible window switcher previews finished")
        }
    }

    func cancelActivePreviewCapture() {
        let hadActiveCapture = previewTask != nil
        previewCaptureGeneration += 1
        previewTask?.cancel()
        previewCapture.cancelPreviews()
        previewTask = nil
        activePreviewCaptureSignature = nil
        if hadActiveCapture { previewCache.recordCancellation() }
    }

    private func logFirstPreview(startedAt: ContinuousClock.Instant) {
        let elapsed = startedAt.duration(to: .now)
        WindowSwitcherPerformanceTracer.event("First preview ready")
        if elapsed > .seconds(1) {
            WindowSwitcherPerformanceTracer.slowPath(
                "First preview exceeded 1000 ms: \(String(describing: elapsed))"
            )
        }
        Self.logger.info("First window switcher preview ready in \(String(describing: elapsed), privacy: .public)")
    }
}
