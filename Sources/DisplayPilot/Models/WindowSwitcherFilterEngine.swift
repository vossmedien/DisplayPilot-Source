import Foundation

enum WindowSwitcherFilterEngine {
    static func filteredItems(
        _ items: [WindowSwitcherItem],
        settings: WindowSwitcherSettings,
        shortcutScope: WindowSwitcherShortcutScope = .allWindows,
        query: String,
        exclusionContext: WindowSwitcherExclusionContext? = nil,
        cursorDisplayID: String? = nil,
        focusedDisplayID: String? = nil,
        currentBundleIdentifier: String? = nil,
        currentWorkspaceBundleIdentifiers: Set<String>? = nil
    ) -> [WindowSwitcherItem] {
        let queryTokens = normalizedSearchText(query)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        let filters = settings.filters
        let exclusions = exclusionContext ?? WindowSwitcherExclusionContext(
            settings: settings.exclusions
        )
        let requiredDisplayID = requiredDisplayID(
            settings: settings,
            shortcutScope: shortcutScope,
            cursorDisplayID: cursorDisplayID,
            focusedDisplayID: focusedDisplayID
        )

        let visible = items.filter { item in
            if exclusions.exclusionReason(for: item) != nil { return false }

            if settings.spaceScope == .currentSpace, !item.isOnCurrentSpace { return false }

            if let requiredDisplayID, item.displayID != requiredDisplayID {
                return false
            }

            if let currentBundleIdentifier,
               !currentBundleIdentifier.isEmpty,
               shortcutScope == .currentApp,
               item.bundleIdentifier?.caseInsensitiveCompare(currentBundleIdentifier) != .orderedSame {
                return false
            }

            if shortcutScope == .currentWorkspace,
               let workspaceBundleIdentifiers = currentWorkspaceBundleIdentifiers,
               !workspaceBundleIdentifiers.isEmpty,
               !workspaceBundleIdentifiers.contains(item.bundleIdentifier?.lowercased() ?? "") {
                return false
            }

            if item.isMinimized, !filters.includesMinimizedWindows { return false }
            if item.isFullscreen, !filters.includesFullscreenWindows { return false }
            if item.isWindowlessApp, !filters.includesWindowlessApps { return false }
            if item.isFocusedWindow, !filters.includesFocusedWindow { return false }

            guard settings.search.isEnabled, !queryTokens.isEmpty else {
                return true
            }

            var searchableFields: [String] = []
            if settings.search.searchesAppNames {
                searchableFields.append(normalizedSearchText(item.appName))
            }
            if settings.search.searchesWindowTitles {
                searchableFields.append(normalizedSearchText(item.windowTitle))
            }
            return queryTokens.allSatisfy { token in
                searchableFields.contains { $0.contains(token) }
            }
        }

        return sortedItems(visible, ordering: settings.ordering)
    }

    static func sortedItems(
        _ items: [WindowSwitcherItem],
        ordering: WindowSwitcherOrdering
    ) -> [WindowSwitcherItem] {
        switch ordering {
        case .recentlyFocused:
            return placingFocusedWindowFirst(items)
        case .appGrouped:
            return placingFocusedWindowFirst(items.sorted {
                let lhs = "\($0.appName.localizedLowercase)|\($0.windowTitle.localizedLowercase)"
                let rhs = "\($1.appName.localizedLowercase)|\($1.windowTitle.localizedLowercase)"
                return lhs.localizedStandardCompare(rhs) == .orderedAscending
            })
        case .title:
            return placingFocusedWindowFirst(items.sorted {
                $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
            })
        }
    }

    private static func placingFocusedWindowFirst(_ items: [WindowSwitcherItem]) -> [WindowSwitcherItem] {
        guard let focusedIndex = items.firstIndex(where: \.isFocusedWindow), focusedIndex != 0 else {
            return items
        }

        var result = items
        let focusedItem = result.remove(at: focusedIndex)
        result.insert(focusedItem, at: 0)
        return result
    }

    private static func requiredDisplayID(
        settings: WindowSwitcherSettings,
        shortcutScope: WindowSwitcherShortcutScope,
        cursorDisplayID: String?,
        focusedDisplayID: String?
    ) -> String? {
        switch settings.screenScope {
        case .cursorDisplay:
            cursorDisplayID
        case .focusedDisplay:
            focusedDisplayID ?? cursorDisplayID
        case .allDisplays:
            shortcutScope == .currentDisplay ? cursorDisplayID : nil
        }
    }

    private static func normalizedSearchText(_ value: String) -> String {
        value.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: .current
        )
    }
}
