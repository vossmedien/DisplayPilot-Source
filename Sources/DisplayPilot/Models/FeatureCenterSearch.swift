import Foundation

enum FeatureCenterSearch {
    static func score(
        _ descriptor: DisplayPilotFeatureDescriptor,
        query: String,
        runtime: DisplayPilotFeatureRuntimeDisplayState
    ) -> Int? {
        let query = normalized(query)
        guard !query.isEmpty else { return 0 }
        let names = [descriptor.title] + descriptor.searchAliases
        if names.contains(where: { normalized($0) == query }) { return 1_000 }
        if names.contains(where: { normalized($0).hasPrefix(query) }) { return 900 }
        if names.contains(where: { normalized($0).contains(query) }) { return 800 }
        let terms = query.split(separator: " ").map(String.init)
        if names.contains(where: { name in terms.allSatisfy { normalized(name).contains($0) } }) { return 700 }
        if normalized(descriptor.summary).contains(query) { return 400 }
        let metadata = [
            descriptor.category.title,
            descriptor.settingsSection.title,
            runtime.title,
            descriptor.permissions.map { $0.kind.title }.joined(separator: " "),
            descriptor.shortcutIDs.joined(separator: " ")
        ].joined(separator: " ")
        return terms.allSatisfy { normalized(metadata).contains($0) } ? 100 : nil
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}

extension DisplayPilotFeatureDescriptor {
    var searchAliases: [String] {
        let terms: String
        switch id {
        case .alwaysAwake:
            terms = L10n.string(
                "feature.search.aliases.alwaysAwake",
                "Wachhalten;wach halten;Mac wach;Always Awake;Keep Mac Awake"
            )
        case .windowSwitcher:
            terms = L10n.string("feature.search.aliases.windowSwitcher", "Fensterwechsler;Alt Tab;Option Tab;Window Switcher")
        case .windowDragSnap:
            terms = L10n.string("feature.search.aliases.dragSnap", "Einrasten;Rand-Snapping;Fenster anordnen;Snap")
        case .clipboardHistory:
            terms = L10n.string("feature.search.aliases.clipboard", "Zwischenablageverlauf;Clipboard;Kopierverlauf")
        case .windowTabGroups:
            terms = L10n.string("feature.search.aliases.windowTabs", "Fensterstapel;Tabs;Fenster zusammenführen;Window Groups")
        default:
            return []
        }
        return terms.split(separator: ";").map(String.init)
    }
}
