import AppKit
import Foundation

extension WindowSwitcherStore {
    func refreshPresentationState() {
        if isPresented {
            freezePresentationStabilityIfNeeded()
        }

        let filtered = filteredItems
        let presentationItems = filtered.map { item in
            let privacyDecision = privacyDecision(for: item)
            let cell = previewCell(for: item)
            return WindowSwitcherPresentationItem(
                item: item,
                previewCell: cell,
                privacyDecision: privacyDecision,
                layoutFrame: presentationStability.layoutFrame(for: item),
                previewSize: cell.preview?.size
            )
        }

        presentationStore.update(WindowSwitcherPresentationState(
            settings: settings,
            items: presentationItems,
            selectedIndex: min(selectedIndex, max(presentationItems.count - 1, 0)),
            searchQuery: searchQuery,
            loadingPhase: loadingPhase,
            layoutItemCount: max(presentationItems.count, 1),
            scopeBadges: WindowSwitcherScopeBadgeBuilder.badges(
                settings: settings,
                shortcutScope: activeShortcutScope
            ),
            hasLivePreviewPermission: hasLivePreviewPermission,
            lastError: lastError,
            exclusionNoticeMessage: exclusionNoticeMessage,
            customSnapPresets: windowLayoutStore.customSnapPresets,
            allowsWindowManagementActions: allowsWindowManagementActions
        ))
    }

    func item(withID id: String) -> WindowSwitcherItem? {
        items.first { $0.id == id }
    }

    func freezePresentationStabilityIfNeeded() {
        presentationStability.freezeIfNeeded(items: filteredItems)
    }

    func selectItem(withID id: String) {
        guard let index = filteredItems.firstIndex(where: { $0.id == id }),
              selectedIndex != index
        else { return }
        selectedIndex = index
        refreshPresentationState()
        capturePreviews()
    }

    func perform(_ action: WindowSwitcherAction, onItemID id: String) {
        perform(action, on: item(withID: id))
    }

    func performCustomSnapPreset(_ preset: WindowSnapPreset, onItemID id: String) {
        performCustomSnapPreset(preset, on: item(withID: id))
    }

    private var loadingPhase: WindowSwitcherLoadingPhase {
        if isLoadingItems {
            return .fastIndexing
        }

        return enrichmentTask == nil ? .idle : .enriching
    }

    private func previewCell(for item: WindowSwitcherItem) -> WindowSwitcherPreviewCellModel {
        if privacyDecision(for: item).protectionMode != nil {
            previewsByItemID.removeValue(forKey: item.id)
            if let key = WindowSwitcherPreviewCacheKey(item: item) {
                previewCache.remove(key)
            }
            if let cell = previewCellsByItemID[item.id] {
                cell.update(preview: nil, state: .unavailable(Self.protectedPreviewReason))
                return cell
            }
            let cell = WindowSwitcherPreviewCellModel(
                id: item.id,
                preview: nil,
                state: .unavailable(Self.protectedPreviewReason)
            )
            previewCellsByItemID[item.id] = cell
            return cell
        }

        let resolvedPreview = previewsByItemID[item.id] ?? presentationCachedPreview(for: item)
        let resolvedState: WindowSwitcherPreviewState
        if resolvedPreview != nil {
            resolvedState = .captured
        } else if item.previewState == .captured {
            resolvedState = .pending
        } else {
            resolvedState = item.previewState
        }

        if let cell = previewCellsByItemID[item.id] {
            cell.update(preview: resolvedPreview, state: resolvedState)
            return cell
        }

        let cell = WindowSwitcherPreviewCellModel(
            id: item.id,
            preview: resolvedPreview,
            state: resolvedState
        )
        previewCellsByItemID[item.id] = cell
        return cell
    }

    private func presentationCachedPreview(for item: WindowSwitcherItem) -> NSImage? {
        cachedPreviewLookup(for: item)?.image
    }
}
