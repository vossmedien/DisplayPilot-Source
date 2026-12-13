import Foundation

extension WindowLayoutStore {
    func importMoomPreferences(_ result: MoomPreferenceImportResult) {
        clearStatus()

        guard !result.isEmpty else {
            lastError = L10n.string("migration.moom.empty", "Keine importierbaren Moom-Layouts gefunden.")
            return
        }

        let importedSnapshots = migrationSnapshots(from: result.layoutSnapshots)
        if !importedSnapshots.isEmpty {
            snapshots.append(contentsOf: importedSnapshots)
            selectedSnapshotID = importedSnapshots.first?.id ?? selectedSnapshotID
        }

        if !result.snapPresets.isEmpty {
            var windowManagement = settingsStore.settings.windowManagement
            windowManagement.customSnapPresets = customSnapPresets + result.snapPresets
            settingsStore.setWindowManagementSettings(windowManagement)
            customSnapPresets = settingsStore.settings.windowManagement.customSnapPresets
        }

        persist()
        lastMessage = L10n.format(
            "migration.moom.imported",
            "%d Position(en) und %d Fensterlayout(s) importiert.",
            result.snapPresets.count,
            importedSnapshots.count
        )
        if result.skippedWindowCount > 0 {
            lastMessage = L10n.format(
                "migration.moom.importedWithSkipped",
                "%d Position(en), %d Fensterlayout(s) importiert. %d Fenster wurden übersprungen.",
                result.snapPresets.count,
                importedSnapshots.count,
                result.skippedWindowCount
            )
        }
        lastError = nil
    }

    private func migrationSnapshots(from imported: [WindowLayoutSnapshot]) -> [WindowLayoutSnapshot] {
        var existingIDs = Set(snapshots.map(\.id))

        return imported.map { snapshot in
            var snapshot = snapshot
            if existingIDs.contains(snapshot.id) {
                snapshot.id = UUID().uuidString
                snapshot.name = L10n.format("windows.layout.importedCopyName", "%@ Import", snapshot.name)
                snapshot.isProtected = false
            }
            snapshot.name = normalizedName(snapshot.name)
            existingIDs.insert(snapshot.id)
            return snapshot
        }
    }
}
