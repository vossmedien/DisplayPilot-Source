import Foundation

extension WindowSwitcherStore {
    func excludeApplication(withItemID itemID: String) {
        guard let item = itemForExclusion(withID: itemID),
              let bundleIdentifier = WindowSwitcherExclusionSettings
                .normalizedBundleIdentifier(item.bundleIdentifier)
        else {
            excludeWindowForSession(withItemID: itemID)
            return
        }
        guard !settings.exclusions.excludedBundleIdentifierSet.contains(bundleIdentifier) else {
            return
        }

        pendingExclusionUndo = .application(bundleIdentifier: bundleIdentifier)
        exclusionNoticeMessage = L10n.format(
            "windowSwitcher.exclusion.app.hidden",
            "%@ wird im Fensterwechsler nicht mehr angezeigt.",
            item.appName
        )
        var next = settings
        next.exclusions.excludedBundleIdentifiers.append(bundleIdentifier)
        setSettings(next)
        recordExclusionChange(reason: .excludedApplication)
    }

    func excludeWindowForSession(withItemID itemID: String) {
        guard let item = itemForExclusion(withID: itemID) else { return }
        let identity = WindowSwitcherSessionWindowIdentity(item: item)
        guard excludedSessionWindows.insert(identity).inserted else { return }

        pendingExclusionUndo = .sessionWindow(identity)
        exclusionNoticeMessage = L10n.string(
            "windowSwitcher.exclusion.window.hidden",
            "Das Fenster bleibt bis zum nächsten App-Start ausgeblendet."
        )
        applyExclusionContextChange(
            WindowSwitcherExclusionContext(
                settings: settings.exclusions,
                excludedSessionWindows: excludedSessionWindows
            )
        )
        recordExclusionChange(reason: .excludedSessionWindow)
    }

    func undoLastExclusion() {
        guard let undo = pendingExclusionUndo else { return }
        pendingExclusionUndo = nil
        exclusionNoticeMessage = nil
        switch undo {
        case .application(let bundleIdentifier):
            var next = settings
            next.exclusions.excludedBundleIdentifiers.removeAll {
                WindowSwitcherExclusionSettings.normalizedBundleIdentifier($0) == bundleIdentifier
            }
            setSettings(next)
        case .sessionWindow(let identity):
            excludedSessionWindows.remove(identity)
            applyExclusionContextChange(
                WindowSwitcherExclusionContext(
                    settings: settings.exclusions,
                    excludedSessionWindows: excludedSessionWindows
                )
            )
        }
    }

    func applySettingsUpdate(_ nextSettings: WindowSwitcherSettings) {
        let normalized = nextSettings.normalized()
        let nextContext = WindowSwitcherExclusionContext(
            settings: normalized.exclusions,
            excludedSessionWindows: excludedSessionWindows
        )
        settings = normalized
        guard nextContext != exclusionContext else {
            refreshPresentationState()
            return
        }
        applyExclusionContextChange(nextContext)
    }

    func eligibleItemsBeforeEnrichment(
        _ candidateItems: [WindowSwitcherItem]
    ) -> [WindowSwitcherItem] {
        candidateItems.filter { exclusionContext.exclusionReason(for: $0) == nil }
    }

    private func applyExclusionContextChange(_ nextContext: WindowSwitcherExclusionContext) {
        let selectedID = selectedItem?.id
        let previousIndex = selectedIndex
        let newlyExcludedItems = (items + warmedItems).filter {
            exclusionContext.exclusionReason(for: $0) == nil &&
                nextContext.exclusionReason(for: $0) != nil
        }

        exclusionContext = nextContext
        exclusionGeneration &+= 1
        enrichmentTask?.cancel()
        cancelActivePreviewCapture()
        purgeTargetedPreviews(for: newlyExcludedItems)
        reconcileSelectionAfterExclusion(
            previouslySelectedID: selectedID,
            previousIndex: previousIndex
        )

        if isPresented {
            capturePreviews()
            scheduleItemRefresh(delayNanoseconds: 0)
        } else {
            warmUpItems()
        }
    }

    private func reconcileSelectionAfterExclusion(
        previouslySelectedID: String?,
        previousIndex: Int
    ) {
        let visibleItems = filteredItems
        guard !visibleItems.isEmpty else {
            selectedIndex = 0
            if isPresented { dismissOverlay(refreshPresentation: true) }
            else { refreshPresentationState() }
            return
        }

        if let previouslySelectedID,
           let preservedIndex = visibleItems.firstIndex(where: { $0.id == previouslySelectedID }) {
            selectedIndex = preservedIndex
        } else {
            selectedIndex = min(previousIndex, visibleItems.count - 1)
        }
        refreshPresentationState()
    }

    private func purgeTargetedPreviews(for excludedItems: [WindowSwitcherItem]) {
        guard !excludedItems.isEmpty else { return }
        let itemIDs = Set(excludedItems.map(\.id))
        var purgedEntries = 0
        let cacheKeys = Set(excludedItems.compactMap(WindowSwitcherPreviewCacheKey.init(item:)))
        for key in cacheKeys {
            if previewCache.remove(key) { purgedEntries += 1 }
        }
        for itemID in itemIDs {
            previewsByItemID.removeValue(forKey: itemID)
            previewCellsByItemID[itemID]?.update(preview: nil, state: .pending)
        }
        Self.logger.info(
            "Targeted exclusion preview purge items=\(itemIDs.count, privacy: .public) cacheEntries=\(purgedEntries, privacy: .public)"
        )
    }

    private func itemForExclusion(withID itemID: String) -> WindowSwitcherItem? {
        (items + warmedItems).first { $0.id == itemID }
    }

    private func recordExclusionChange(reason: WindowSwitcherExclusionReason) {
        DiagnosticsEventStore.shared.recordInfo(
            source: "WindowSwitcher",
            message: "Exclusion applied reason=\(reason.rawValue)"
        )
    }
}
