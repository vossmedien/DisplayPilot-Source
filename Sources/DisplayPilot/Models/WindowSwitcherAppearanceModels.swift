import Foundation

enum WindowSwitcherAppearanceStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case thumbnails
    case appIcons
    case titleList
    case compactWindows

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thumbnails:
            L10n.string("windowSwitcher.appearance.thumbnails", "Vorschauen")
        case .appIcons:
            L10n.string("windowSwitcher.appearance.appIcons", "App-Icons")
        case .titleList:
            L10n.string("windowSwitcher.appearance.titleList", "Titelliste")
        case .compactWindows:
            L10n.string("windowSwitcher.appearance.compactWindows", "Kompakt")
        }
    }

    var detail: String {
        switch self {
        case .thumbnails:
            L10n.string("windowSwitcher.appearance.thumbnails.detail", "Große Fensterkarten mit Live-Vorschau, wenn Bildschirmaufnahme erlaubt ist.")
        case .appIcons:
            L10n.string("windowSwitcher.appearance.appIcons.detail", "Kachelansicht mit App-Icons, Titel und Status-Badges.")
        case .titleList:
            L10n.string("windowSwitcher.appearance.titleList.detail", "Klassische Liste mit Fenstertitel, App und Status.")
        case .compactWindows:
            L10n.string("windowSwitcher.appearance.compactWindows.detail", "Schlankes Overlay mit Fokus auf Fensterzeilen und minimalem Chrome.")
        }
    }
}

enum WindowSwitcherThumbnailSize: String, CaseIterable, Codable, Identifiable, Sendable {
    case automatic
    case compact
    case regular
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic:
            L10n.string("windowSwitcher.thumbnail.automatic", "Automatisch")
        case .compact:
            L10n.string("windowSwitcher.thumbnail.compact", "Kompakt")
        case .regular:
            L10n.string("windowSwitcher.thumbnail.regular", "Standard")
        case .large:
            L10n.string("windowSwitcher.thumbnail.large", "Groß")
        }
    }
}

enum WindowSwitcherActionBarMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case automatic
    case always
    case selectedWindow
    case hidden

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic:
            L10n.string("windowSwitcher.actionBar.automatic", "Automatisch")
        case .always:
            L10n.string("windowSwitcher.actionBar.always", "Immer")
        case .selectedWindow:
            L10n.string("windowSwitcher.actionBar.selectedWindow", "Am Fenster")
        case .hidden:
            L10n.string("windowSwitcher.actionBar.hidden", "Aus")
        }
    }

    var detail: String {
        switch self {
        case .automatic:
            L10n.string("windowSwitcher.actionBar.automatic.detail", "Normale Darstellungen zeigen Aktionen unten, Kompakt bleibt reine Fensterliste.")
        case .always:
            L10n.string("windowSwitcher.actionBar.always.detail", "Aktionsleiste immer unten im Overlay anzeigen.")
        case .selectedWindow:
            L10n.string("windowSwitcher.actionBar.selectedWindow.detail", "Aktionen direkt beim ausgewählten Fenster einblenden.")
        case .hidden:
            L10n.string("windowSwitcher.actionBar.hidden.detail", "Nur Fenster anzeigen; Aktionen bleiben per Tastatur verfügbar.")
        }
    }

    func showsFooterBar(for style: WindowSwitcherAppearanceStyle) -> Bool {
        switch self {
        case .automatic:
            style != .compactWindows
        case .always:
            true
        case .selectedWindow, .hidden:
            false
        }
    }

    var showsSelectedWindowBar: Bool {
        self == .selectedWindow
    }
}

enum WindowSwitcherScreenScope: String, CaseIterable, Codable, Identifiable, Sendable {
    case allDisplays
    case cursorDisplay
    case focusedDisplay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allDisplays:
            L10n.string("windowSwitcher.screen.allDisplays", "Alle Displays")
        case .cursorDisplay:
            L10n.string("windowSwitcher.screen.cursorDisplay", "Display unter Cursor")
        case .focusedDisplay:
            L10n.string("windowSwitcher.screen.focusedDisplay", "Display des aktiven Fensters")
        }
    }
}

enum WindowSwitcherSpaceScope: String, CaseIterable, Codable, Identifiable, Sendable {
    case currentSpace
    case allKnownSpaces

    var id: String { rawValue }

    var title: String {
        switch self {
        case .currentSpace:
            L10n.string("windowSwitcher.space.current", "Aktueller Space")
        case .allKnownSpaces:
            L10n.string("windowSwitcher.space.allKnown", "Bekannte Spaces")
        }
    }
}

enum WindowSwitcherOrdering: String, CaseIterable, Codable, Identifiable, Sendable {
    case recentlyFocused
    case appGrouped
    case title

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recentlyFocused:
            L10n.string("windowSwitcher.order.recentlyFocused", "Zuletzt genutzt")
        case .appGrouped:
            L10n.string("windowSwitcher.order.appGrouped", "Nach App gruppiert")
        case .title:
            L10n.string("windowSwitcher.order.title", "Alphabetisch")
        }
    }
}
