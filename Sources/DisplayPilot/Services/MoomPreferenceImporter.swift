import Foundation

struct MoomPreferenceImportResult: Equatable, Sendable {
    var snapPresets: [WindowSnapPreset]
    var layoutSnapshots: [WindowLayoutSnapshot]
    var skippedWindowCount: Int
    var sourceVersion: String?

    var isEmpty: Bool {
        snapPresets.isEmpty && layoutSnapshots.isEmpty
    }
}

struct MoomRuntimeStatus: Equatable, Sendable {
    var isInstalled: Bool
    var installedVersion: String?
    var hasImportablePreferences: Bool
}

struct MoomPreferenceImporter: Sendable {
    static let bundleIdentifier = "com.manytricks.Moom"

    func importFromInstalledPreferences() -> MoomPreferenceImportResult? {
        guard let domain = UserDefaults.standard.persistentDomain(forName: Self.bundleIdentifier) else {
            return nil
        }

        return importFromDomain(domain, sourceVersion: Self.installedVersion())
    }

    func importFromDomain(
        _ domain: [String: Any],
        sourceVersion: String? = Self.installedVersion()
    ) -> MoomPreferenceImportResult? {
        let controls = Self.customControls(in: domain)
        guard !controls.isEmpty else {
            return nil
        }

        let snapPresets = Self.snapPresets(from: controls)
        let snapshotResult = Self.layoutSnapshots(from: controls)
        let result = MoomPreferenceImportResult(
            snapPresets: snapPresets,
            layoutSnapshots: snapshotResult.snapshots,
            skippedWindowCount: snapshotResult.skippedWindowCount,
            sourceVersion: sourceVersion
        )

        return result.isEmpty ? nil : result
    }

    func runtimeStatus() -> MoomRuntimeStatus {
        let domain = UserDefaults.standard.persistentDomain(forName: Self.bundleIdentifier) ?? [:]
        let version = Self.installedVersion()

        return MoomRuntimeStatus(
            isInstalled: version != nil,
            installedVersion: version,
            hasImportablePreferences: Self.hasImportablePreferences(in: domain)
        )
    }

    static func hasImportablePreferences(in domain: [String: Any]) -> Bool {
        let controls = customControls(in: domain)
        return controls.contains { control in
            parseRect(control["Relative Frame"]).map(isUsableRelativeRect) == true ||
                !snapshotWindows(in: control).isEmpty
        }
    }
}
