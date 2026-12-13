import AppKit
import Foundation
import OSLog

struct AltTabPreferenceImportResult: Equatable, Sendable {
    var settings: WindowSwitcherSettings
    var summary: AltTabPreferenceImportSummary
}

struct AltTabRuntimeStatus: Equatable, Sendable {
    var isInstalled: Bool
    var installedVersion: String?
    var hasImportablePreferences: Bool
    var runningInstanceCount: Int

    var isRunning: Bool {
        runningInstanceCount > 0
    }
}

struct AltTabPreferenceImporter: Sendable {
    static let bundleIdentifier = "com.lwouis.alt-tab-macos"
    private static let logger = Logger(subsystem: "de.vossmedien.DisplayPilot", category: "AltTabMigration")

    private let allowedKeys: Set<String> = [
        "appearanceSize",
        "appearanceStyle",
        "hideWindowlessApps",
        "previewFocusedWindow",
        "shortcutCount",
        "showOnScreen",
        "windowMaxWidthInRow",
        "windowOrder"
    ]

    func importFromInstalledPreferences(
        baseSettings: WindowSwitcherSettings = WindowSwitcherSettings()
    ) -> AltTabPreferenceImportResult? {
        guard let domain = UserDefaults.standard.persistentDomain(forName: Self.bundleIdentifier) else {
            return nil
        }

        return importFromDomain(domain, baseSettings: baseSettings)
    }

    @MainActor
    func runtimeStatus() -> AltTabRuntimeStatus {
        let domain = UserDefaults.standard.persistentDomain(forName: Self.bundleIdentifier) ?? [:]
        let version = Self.installedVersion()

        return AltTabRuntimeStatus(
            isInstalled: version != nil,
            installedVersion: version,
            hasImportablePreferences: Self.hasImportablePreferences(in: domain),
            runningInstanceCount: runningAltTabApplications().count
        )
    }

    func importFromDomain(
        _ domain: [String: Any],
        sourceVersion: String? = installedVersion(),
        baseSettings: WindowSwitcherSettings = WindowSwitcherSettings()
    ) -> AltTabPreferenceImportResult? {
        let imported = domain.filter { allowedKeys.contains($0.key) }
        guard !imported.isEmpty else {
            return nil
        }

        var next = baseSettings
        var importedKeys: [String] = []

        if let rawStyle = Self.intValue(imported["appearanceStyle"]) {
            next.appearanceStyle = Self.appearanceStyle(forAltTabValue: rawStyle)
            importedKeys.append("appearanceStyle")
        }

        if let rawSize = Self.intValue(imported["appearanceSize"]) {
            next.thumbnailSize = Self.thumbnailSize(forAltTabValue: rawSize)
            importedKeys.append("appearanceSize")
        }

        if let rawShowScreen = Self.intValue(imported["showOnScreen"]) {
            next.screenScope = Self.screenScope(forAltTabValue: rawShowScreen)
            importedKeys.append("showOnScreen")
        }

        if let rawOrder = Self.intValue(imported["windowOrder"]) {
            next.ordering = Self.ordering(forAltTabValue: rawOrder)
            importedKeys.append("windowOrder")
        }

        if let hideWindowlessApps = Self.boolValue(imported["hideWindowlessApps"]) {
            next.filters.includesWindowlessApps = !hideWindowlessApps
            importedKeys.append("hideWindowlessApps")
        }

        if let previewFocusedWindow = Self.boolValue(imported["previewFocusedWindow"]) {
            if previewFocusedWindow {
                next.filters.includesFocusedWindow = true
                importedKeys.append("previewFocusedWindow")
            }
        }

        if let shortcutCount = Self.intValue(imported["shortcutCount"]) {
            next.shortcuts = WindowSwitcherShortcutSuggestions.expandedShortcuts(
                next.shortcuts,
                targetCount: shortcutCount
            )
            importedKeys.append("shortcutCount")
        }

        guard !importedKeys.isEmpty else {
            return nil
        }

        next.replacesAltTab = true
        next.terminatesAltTabAfterRegistration = true
        let summary = AltTabPreferenceImportSummary(sourceVersion: sourceVersion, importedKeys: importedKeys)
        next.importedAltTabPreferences = summary

        return AltTabPreferenceImportResult(settings: next.normalized(), summary: summary)
    }

    @MainActor
    func runningAltTabApplications() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier)
    }

    @MainActor
    func terminateRunningAltTab() -> Bool {
        let applications = runningAltTabApplications()
        guard !applications.isEmpty else {
            return false
        }

        var didRequestTermination = false
        for application in applications {
            if application.terminate() {
                didRequestTermination = true
            }
        }

        Self.logger.info("Requested AltTab termination for \(applications.count, privacy: .public) running instance(s)")
        return didRequestTermination
    }

}
