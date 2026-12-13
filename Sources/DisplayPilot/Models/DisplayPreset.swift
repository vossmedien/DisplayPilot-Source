import Foundation

struct DisplayPreset: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let symbolName: String
    let kind: DisplayPresetKind
}

enum DisplayPresetKind: Hashable, Sendable {
    case workspace(DisplayWorkspaceScope)
    case displaySet(DisplaySelection)
}

struct DisplaySelection: Hashable, Sendable {
    let activeDisplayKeys: Set<String>
}

enum DisplayWorkspaceScope: String, CaseIterable, Codable, Hashable, Sendable {
    case builtInOnly
    case builtInAndLG
    case builtInAndUltrawide
    case all

    var activeExternalDisplays: Set<ManagedExternalDisplay> {
        switch self {
        case .builtInOnly:
            []
        case .builtInAndLG:
            [.lg]
        case .builtInAndUltrawide:
            [.ultrawide]
        case .all:
            Set(ManagedExternalDisplay.allCases)
        }
    }

    static func scope(for activeExternalDisplays: Set<ManagedExternalDisplay>) -> DisplayWorkspaceScope {
        if activeExternalDisplays.isEmpty {
            return .builtInOnly
        }

        if activeExternalDisplays == [.lg] {
            return .builtInAndLG
        }

        if activeExternalDisplays == [.ultrawide] {
            return .builtInAndUltrawide
        }

        return .all
    }
}

extension DisplayWorkspaceScope {
    static let userVisibleCases: [DisplayWorkspaceScope] = [
        .builtInOnly,
        .all
    ]

    static func editorCases(including scope: DisplayWorkspaceScope) -> [DisplayWorkspaceScope] {
        if userVisibleCases.contains(scope) {
            return userVisibleCases
        }

        return userVisibleCases + [scope]
    }
}

enum ManagedExternalDisplay: String, CaseIterable, Codable, Hashable, Sendable {
    case lg
    case ultrawide

    var identity: DisplayIdentity {
        switch self {
        case .lg:
            .lg
        case .ultrawide:
            .ultrawide
        }
    }

    var symbolName: String {
        switch self {
        case .lg:
            "tv"
        case .ultrawide:
            "display"
        }
    }
}

extension DisplayPreset {
    private static let displaySetPrefix = "display-set:"
    private static let legacyMirrorToBuiltInID = "mirror-built-in"

    static let builtInOnly = DisplayPreset(
        id: "built-in-only",
        title: L10n.string("preset.builtInOnly.title", "Nur MacBook"),
        subtitle: L10n.string("preset.builtInOnly.subtitle", "Arbeitsfläche auf dem MacBook, externe Displays bleiben verbunden."),
        symbolName: "macbook",
        kind: .workspace(.builtInOnly)
    )

    static let builtInAndLG = DisplayPreset(
        id: "macbook-lg",
        title: "Mac + LG",
        subtitle: L10n.string("preset.macLg.subtitle", "Nur der LG CX ist externe Arbeitsfläche."),
        symbolName: "tv",
        kind: .workspace(.builtInAndLG)
    )

    static let builtInAndUltrawide = DisplayPreset(
        id: "macbook-ultrawide",
        title: "Mac + 34",
        subtitle: L10n.string("preset.macUltrawide.subtitle", "Nur der 34-Zoll-Monitor ist externe Arbeitsfläche."),
        symbolName: "display",
        kind: .workspace(.builtInAndUltrawide)
    )

    static let extendedWorkspace = DisplayPreset(
        id: "extended-workspace",
        title: L10n.string("layout.allDisplays", "Alle Displays"),
        subtitle: L10n.string("preset.allDisplays.subtitle", "MacBook und alle aktuell erkannten externen Displays im Arbeitslayout."),
        symbolName: "display.2",
        kind: .workspace(.all)
    )

    static let builtInOnlyVisible = builtInOnly
    static let all: [DisplayPreset] = [
        .builtInOnly,
        .builtInAndLG,
        .builtInAndUltrawide,
        .extendedWorkspace
    ]

    static func preset(withID id: String?) -> DisplayPreset? {
        guard let id else {
            return nil
        }

        if let activeDisplayKeys = activeDisplayKeys(fromDisplaySetID: id) {
            return displaySetPreset(
                activeDisplayKeys: activeDisplayKeys,
                title: L10n.string("preset.customDisplaySet.title", "Gespeichertes Display-Set"),
                subtitle: L10n.string("preset.customDisplaySet.subtitle", "Aktiviert die gespeicherte Monitorauswahl.")
            )
        }

        if id == legacyMirrorToBuiltInID {
            return builtInOnly
        }

        return all.first { $0.id == id }
    }

    static func visible(for displays: [DimmableDisplay]) -> [DisplayPreset] {
        let basePresets = [
            builtInOnly,
            extendedWorkspace
        ]

        let singleExternalDisplayPresets = displays
            .filter { display in
                !display.isBuiltIn
            }
            .map { display in
                displaySetPreset(
                    activeDisplayKeys: [DisplayConnection.key(for: display)],
                    title: display.name,
                    subtitle: L10n.string("preset.singleExternal.subtitle", "Nur dieses externe Display aktiv.")
                )
            }

        return basePresets + singleExternalDisplayPresets
    }

    static func displaySetPreset(
        activeDisplayKeys: Set<String>,
        title: String,
        subtitle: String,
        symbolName: String = "display"
    ) -> DisplayPreset {
        DisplayPreset(
            id: displaySetID(activeDisplayKeys: activeDisplayKeys),
            title: title,
            subtitle: subtitle,
            symbolName: symbolName,
            kind: .displaySet(DisplaySelection(activeDisplayKeys: activeDisplayKeys))
        )
    }

    static func displaySetID(activeDisplayKeys: Set<String>) -> String {
        displaySetPrefix + activeDisplayKeys.sorted().joined(separator: ",")
    }

    static func activeDisplayKeys(fromDisplaySetID id: String) -> Set<String>? {
        guard id.hasPrefix(displaySetPrefix) else {
            return nil
        }

        let rawValue = String(id.dropFirst(displaySetPrefix.count))
        guard !rawValue.isEmpty else {
            return []
        }

        return Set(rawValue.split(separator: ",").map(String.init))
    }
}
