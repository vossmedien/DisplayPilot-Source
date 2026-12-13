import Foundation
enum WindowSwitcherShortcutScope: String, CaseIterable, Codable, Identifiable, Sendable {
    case allWindows
    case currentDisplay
    case currentWorkspace
    case currentApp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allWindows:
            L10n.string("windowSwitcher.shortcut.scope.allWindows", "Alle Fenster")
        case .currentDisplay:
            L10n.string("windowSwitcher.shortcut.scope.currentDisplay", "Aktuelles Display")
        case .currentWorkspace:
            L10n.string("windowSwitcher.shortcut.scope.currentWorkspace", "Aktueller Workspace")
        case .currentApp:
            L10n.string("windowSwitcher.shortcut.scope.currentApp", "Aktuelle App")
        }
    }
}
struct WindowSwitcherShortcut: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var shortcut: AppHotKey
    var scope: WindowSwitcherShortcutScope
    var isEnabled: Bool

    init(
        id: String = UUID().uuidString,
        name: String,
        shortcut: AppHotKey,
        scope: WindowSwitcherShortcutScope = .allWindows,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.shortcut = shortcut
        self.scope = scope
        self.isEnabled = isEnabled
    }

    static let primary = WindowSwitcherShortcut(
        id: "primary",
        name: L10n.string("windowSwitcher.shortcut.primary", "Fenster wechseln"),
        shortcut: .defaultWindowSwitcher,
        scope: .allWindows
    )

    func normalized(position: Int) -> WindowSwitcherShortcut {
        var next = self
        next.shortcut = shortcut.normalized()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let containsControlCharacter = name.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0)
        }
        if trimmedName.isEmpty || containsControlCharacter {
            next.name = id == Self.primary.id
                ? Self.primary.name
                : WindowSwitcherShortcutSuggestions.defaultName(for: position)
        } else {
            next.name = trimmedName
        }
        return next
    }
}
struct WindowSwitcherFilters: Codable, Equatable, Sendable {
    var includesMinimizedWindows: Bool
    var includesHiddenApps: Bool
    var includesFullscreenWindows: Bool
    var includesWindowlessApps: Bool
    var includesFocusedWindow: Bool

    init(
        includesMinimizedWindows: Bool = true,
        includesHiddenApps: Bool = true,
        includesFullscreenWindows: Bool = true,
        includesWindowlessApps: Bool = false,
        includesFocusedWindow: Bool = true
    ) {
        self.includesMinimizedWindows = includesMinimizedWindows
        self.includesHiddenApps = includesHiddenApps
        self.includesFullscreenWindows = includesFullscreenWindows
        self.includesWindowlessApps = includesWindowlessApps
        self.includesFocusedWindow = includesFocusedWindow
    }
}

struct WindowSwitcherSearchSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var searchesAppNames: Bool
    var searchesWindowTitles: Bool

    init(
        isEnabled: Bool = true,
        searchesAppNames: Bool = true,
        searchesWindowTitles: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.searchesAppNames = searchesAppNames
        self.searchesWindowTitles = searchesWindowTitles
    }
}

struct WindowSwitcherSettings: Codable, Equatable, Sendable {
    static let maximumShortcutCount = 9

    var isEnabled: Bool
    var replacesAltTab: Bool
    var terminatesAltTabAfterRegistration: Bool
    var appearanceStyle: WindowSwitcherAppearanceStyle
    var thumbnailSize: WindowSwitcherThumbnailSize
    var actionBarMode: WindowSwitcherActionBarMode
    var screenScope: WindowSwitcherScreenScope
    var spaceScope: WindowSwitcherSpaceScope
    var ordering: WindowSwitcherOrdering
    var filters: WindowSwitcherFilters
    var exclusions: WindowSwitcherExclusionSettings
    var search: WindowSwitcherSearchSettings
    var shortcuts: [WindowSwitcherShortcut]
    var enabledActions: [WindowSwitcherAction]
    var importedAltTabPreferences: AltTabPreferenceImportSummary?

    init(
        isEnabled: Bool = true,
        replacesAltTab: Bool = true,
        terminatesAltTabAfterRegistration: Bool = false,
        appearanceStyle: WindowSwitcherAppearanceStyle = .thumbnails,
        thumbnailSize: WindowSwitcherThumbnailSize = .automatic,
        actionBarMode: WindowSwitcherActionBarMode = .automatic,
        screenScope: WindowSwitcherScreenScope = .allDisplays,
        spaceScope: WindowSwitcherSpaceScope = .currentSpace,
        ordering: WindowSwitcherOrdering = .recentlyFocused,
        filters: WindowSwitcherFilters = WindowSwitcherFilters(),
        exclusions: WindowSwitcherExclusionSettings = WindowSwitcherExclusionSettings(),
        search: WindowSwitcherSearchSettings = WindowSwitcherSearchSettings(),
        shortcuts: [WindowSwitcherShortcut] = [.primary],
        enabledActions: [WindowSwitcherAction] = WindowSwitcherAction.defaultEnabledActions,
        importedAltTabPreferences: AltTabPreferenceImportSummary? = nil
    ) {
        self.isEnabled = isEnabled
        self.replacesAltTab = replacesAltTab
        self.terminatesAltTabAfterRegistration = terminatesAltTabAfterRegistration
        self.appearanceStyle = appearanceStyle
        self.thumbnailSize = thumbnailSize
        self.actionBarMode = actionBarMode
        self.screenScope = screenScope
        self.spaceScope = spaceScope
        self.ordering = ordering
        self.filters = filters
        self.exclusions = exclusions
        self.search = search
        self.shortcuts = shortcuts
        self.enabledActions = enabledActions
        self.importedAltTabPreferences = importedAltTabPreferences
    }

    var primaryShortcut: AppHotKey {
        shortcuts.first(where: { $0.id == WindowSwitcherShortcut.primary.id })?.shortcut ?? .defaultWindowSwitcher
    }

    var enabledShortcuts: [WindowSwitcherShortcut] {
        shortcuts.filter(\.isEnabled)
    }

    func isActionEnabled(_ action: WindowSwitcherAction) -> Bool {
        enabledActions.contains(action)
    }

    func hasEnabledAction(in actions: [WindowSwitcherAction]) -> Bool {
        actions.contains { isActionEnabled($0) }
    }

    func normalized() -> WindowSwitcherSettings {
        var next = self
        if next.shortcuts.isEmpty {
            next.shortcuts = [.primary]
        }
        if !next.shortcuts.contains(where: { $0.id == WindowSwitcherShortcut.primary.id }) {
            next.shortcuts.insert(.primary, at: 0)
        }
        next.shortcuts = Array(next.shortcuts.prefix(Self.maximumShortcutCount))
            .enumerated()
            .map { index, shortcut in
                shortcut.normalized(position: index + 1)
            }
        next.filters.includesHiddenApps = true
        next.exclusions = next.exclusions.normalized()
        next.enabledActions.removeAll { $0.isLegacyHiddenAction }
        return next
    }

    mutating func migrateSchema11DefaultActions() {
        let currentDefaultActions = Set(WindowSwitcherAction.defaultEnabledActions)
        let addedDefaultActions: [WindowSwitcherAction] = [
            .snapMaximize,
            .snapCycleVerticalThirds,
            .snapCycleTwoThirds,
            .snapCycleQuarters,
            .undoLastWindowChange,
            .saveWindowPosition
        ]
        let legacyDefaultActionSets = (1..<(1 << addedDefaultActions.count)).map { mask in
            currentDefaultActions.subtracting(addedDefaultActions.enumerated().compactMap { index, action in
                (mask & (1 << index)) != 0 ? action : nil
            })
        }
        if legacyDefaultActionSets.contains(Set(enabledActions)) {
            enabledActions = WindowSwitcherAction.defaultEnabledActions
        }
    }

    enum CodingKeys: String, CodingKey {
        case isEnabled
        case replacesAltTab
        case terminatesAltTabAfterRegistration
        case appearanceStyle
        case thumbnailSize
        case actionBarMode
        case screenScope
        case spaceScope
        case ordering
        case filters
        case exclusions
        case search
        case shortcuts
        case enabledActions
        case importedAltTabPreferences
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true,
            replacesAltTab: try container.decodeIfPresent(Bool.self, forKey: .replacesAltTab) ?? true,
            terminatesAltTabAfterRegistration: try container.decodeIfPresent(Bool.self, forKey: .terminatesAltTabAfterRegistration) ?? false,
            appearanceStyle: try container.decodeIfPresent(WindowSwitcherAppearanceStyle.self, forKey: .appearanceStyle) ?? .thumbnails,
            thumbnailSize: try container.decodeIfPresent(WindowSwitcherThumbnailSize.self, forKey: .thumbnailSize) ?? .automatic,
            actionBarMode: try container.decodeIfPresent(WindowSwitcherActionBarMode.self, forKey: .actionBarMode) ?? .automatic,
            screenScope: try container.decodeIfPresent(WindowSwitcherScreenScope.self, forKey: .screenScope) ?? .allDisplays,
            spaceScope: try container.decodeIfPresent(WindowSwitcherSpaceScope.self, forKey: .spaceScope) ?? .currentSpace,
            ordering: try container.decodeIfPresent(WindowSwitcherOrdering.self, forKey: .ordering) ?? .recentlyFocused,
            filters: try container.decodeIfPresent(WindowSwitcherFilters.self, forKey: .filters) ?? WindowSwitcherFilters(),
            exclusions: try container.decodeIfPresent(WindowSwitcherExclusionSettings.self, forKey: .exclusions) ?? WindowSwitcherExclusionSettings(),
            search: try container.decodeIfPresent(WindowSwitcherSearchSettings.self, forKey: .search) ?? WindowSwitcherSearchSettings(),
            shortcuts: try container.decodeIfPresent([WindowSwitcherShortcut].self, forKey: .shortcuts) ?? [.primary],
            enabledActions: try container.decodeIfPresent([WindowSwitcherAction].self, forKey: .enabledActions) ?? WindowSwitcherAction.defaultEnabledActions,
            importedAltTabPreferences: try container.decodeIfPresent(AltTabPreferenceImportSummary.self, forKey: .importedAltTabPreferences)
        )
    }
}
