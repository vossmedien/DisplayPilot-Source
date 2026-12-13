import AppKit
import Foundation

extension WindowSwitcherStore {
    var filteredItems: [WindowSwitcherItem] {
        let filtered = WindowSwitcherFilterEngine.filteredItems(
            items,
            settings: settings,
            shortcutScope: activeShortcutScope,
            query: searchQuery,
            exclusionContext: exclusionContext,
            cursorDisplayID: cursorDisplayID(),
            focusedDisplayID: focusedDisplayID(),
            currentBundleIdentifier: currentBundleIdentifier(),
            currentWorkspaceBundleIdentifiers: currentWorkspaceBundleIdentifiers()
        )

        let privacyVisible = filtered.filter { item in
            privacyDecision(for: item).protectionMode != .hidden
        }
        return presentationStability.ordered(privacyVisible)
    }

    var selectedItem: WindowSwitcherItem? {
        let items = filteredItems
        guard items.indices.contains(selectedIndex) else {
            return items.first
        }

        return items[selectedIndex]
    }

    func begin(
        shortcut: WindowSwitcherShortcut? = nil,
        reverse: Bool = false,
        requiresInputMonitoring: Bool = true
    ) {
        guard settings.isEnabled,
              !isSessionSecuritySuspended,
              runtimeAccessProvider()
        else {
            return
        }

        WindowSwitcherPerformanceTracer.event("Hotkey received")
        lastError = nil
        if requiresInputMonitoring,
           !permissionChecker.isInputMonitoringTrusted(prompt: false) {
            lastError = WindowSwitcherServiceError.inputMonitoringPermissionRequired.localizedDescription
            DiagnosticsEventStore.shared.recordError(source: "WindowSwitcher", message: lastError)
            return
        }

        if !isPresented {
            beginPreviewVisibilityMeasurement()
            synchronizePreviewPermissionState()
            guard onRequestTransientPresentation?() != false else { return }
            DisplayPilotPerformanceTracer.beginWindowSwitcherPresentation()
            // Retry limits are scoped to one visible switcher session. Keeping
            // them for the whole app lifetime strands a temporarily moving or
            // retitled window in icon fallback on every later invocation.
            previewRetryAttemptsByItemID.removeAll(keepingCapacity: true)
            let usesWarmCache = hasFreshWarmedItems
            activeShortcutScope = shortcut?.scope ?? settings.enabledShortcuts.first?.scope ?? .allWindows
            searchQuery = ""
            selectedIndex = 0
            pendingAdvanceOffset = 0
            commitsSelectionWhenReady = false
            presentationStability.clear()
            applyWarmedItemsIfAvailable(reverse: reverse)
            isLoadingItems = items.isEmpty
            freezePresentationStabilityIfNeeded()
            refreshPresentationState()
            isPresented = true
            startPresentedWindowLivenessMonitoring()
            recordCachedPreviewVisibleIfNeeded()
            if usesWarmCache {
                capturePreviews()
                scheduleItemRefresh(reverse: reverse)
            } else {
                loadInitialItems(reverse: reverse)
            }
        } else {
            advance(reverse: reverse)
        }
    }

    func advance(reverse: Bool = false) {
        let count = filteredItems.count
        guard count > 0 else {
            pendingAdvanceOffset += reverse ? -1 : 1
            selectedIndex = 0
            return
        }

        if reverse {
            selectedIndex = (selectedIndex - 1 + count) % count
        } else {
            selectedIndex = (selectedIndex + 1) % count
        }
        refreshPresentationState()
        capturePreviews()
    }

    func select(_ item: WindowSwitcherItem) {
        if let index = filteredItems.firstIndex(where: { $0.id == item.id }) {
            selectedIndex = index
        }
    }

    func updateSearch(with character: String) {
        guard settings.search.isEnabled else {
            return
        }

        searchQuery += character
        selectedIndex = 0
        refreshPresentationState()
        capturePreviews()
    }

    func deleteBackwardSearchCharacter() {
        guard !searchQuery.isEmpty else {
            return
        }

        searchQuery.removeLast()
        selectedIndex = 0
        refreshPresentationState()
        capturePreviews()
    }

    func cancel() {
        let wasPresented = isPresented
        isPresented = false
        isLoadingItems = false
        commitsSelectionWhenReady = false
        itemLoadTask?.cancel()
        stopPresentedWindowLivenessMonitoring()
        cancelActivePreviewCapture()
        presentationStability.clear()
        refreshPresentationState()
        DiagnosticsEventStore.shared.recordInfo(
            source: "WindowSwitcher",
            message: L10n.string("windowSwitcher.cancelled", "Fensterwechsel abgebrochen.")
        )
        if wasPresented { onTransientDismissed?() }
    }

    private func cursorDisplayID() -> String? {
        let mouseFrame = CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: 1, height: 1))
        return NSScreen.displayPilotBestScreen(for: mouseFrame)?.displayPilotPersistentID
    }

    private func focusedDisplayID() -> String? {
        items.first(where: \.isFocusedWindow)?.displayID
    }

    private func currentBundleIdentifier() -> String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    private func currentWorkspaceBundleIdentifiers() -> Set<String>? {
        guard activeShortcutScope == .currentWorkspace,
              let activeProfileID = workspaceProfileStore.activeProfileID,
              let profile = workspaceProfileStore.profile(withID: activeProfileID),
              let snapshot = windowLayoutStore.snapshot(withID: profile.windowLayoutSnapshotID)
        else {
            return nil
        }

        let bundleIdentifiers = Set(snapshot.windows.map { $0.appBundleIdentifier.lowercased() })
        return bundleIdentifiers.isEmpty ? nil : bundleIdentifiers
    }
}
