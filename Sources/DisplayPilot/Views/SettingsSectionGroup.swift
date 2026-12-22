import Foundation

enum SettingsSectionGroup: String, CaseIterable, Identifiable {
    case everyday
    case scenesAndAutomation
    case modules
    case diagnosticsAndExpert

    var id: String { rawValue }

    var title: String {
        switch self {
        case .everyday:
            L10n.string("settings.group.everyday", "Alltag")
        case .scenesAndAutomation:
            L10n.string("settings.group.scenesAutomation", "Szenen & Automationen")
        case .modules:
            L10n.string("settings.group.modules", "Module")
        case .diagnosticsAndExpert:
            L10n.string("settings.group.diagnosticsExpert", "Diagnose & Expertenoptionen")
        }
    }

    var sections: [SettingsSection] {
        switch self {
        case .everyday:
            [.controlCenter, .displays, .audio, .inputs, .permissions]
        case .scenesAndAutomation:
            [.workspaces, .automation, .windows, .shortcuts]
        case .modules:
            [.extensions, .windowSwitcher, .clipboard, .menuBar]
        case .diagnosticsAndExpert:
            [.general, .migration, .diagnostics]
        }
    }

    var isExpandedByDefault: Bool { self != .diagnosticsAndExpert }
}

enum SettingsNavigationPolicy {
    static let defaultSection = SettingsSection.controlCenter

    static var initiallyExpandedGroups: Set<SettingsSectionGroup> {
        Set(SettingsSectionGroup.allCases.filter(\.isExpandedByDefault))
    }

    static func group(containing section: SettingsSection) -> SettingsSectionGroup {
        SettingsSectionGroup.allCases.first { $0.sections.contains(section) } ?? .everyday
    }

    static func selectionAfterCollapsing(
        _ group: SettingsSectionGroup,
        activeSection: SettingsSection
    ) -> SettingsSection? {
        guard group.sections.contains(activeSection) else { return activeSection }
        guard group != self.group(containing: defaultSection) else { return nil }
        return defaultSection
    }

    static func resolveDeepLink(_ value: String) -> SettingsSection? {
        let normalized = value
            .replacingOccurrences(of: "displaypilot://settings/", with: "")
            .replacingOccurrences(of: "settings://", with: "")
        if let exact = SettingsSection(rawValue: normalized) { return exact }
        return legacyAliases[normalized]
    }

    private static let legacyAliases: [String: SettingsSection] = [
        "workspace": .workspaces,
        "workspaceProfiles": .workspaces,
        "home": .controlCenter,
        "everyday": .controlCenter,
        "hardware": .displays,
        "privacy": .permissions,
        "windowManagement": .windows,
        "support": .diagnostics,
        "license": .general
    ]
}
