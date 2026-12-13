import Foundation

extension WindowLayoutStore {
    func exportLayouts(to url: URL) {
        do {
            try fileService.export(snapshots, to: url)
            lastMessage = L10n.plural(
                "windows.layout.exported",
                count: snapshots.count,
                zero: "Keine Fensterlayouts exportiert.",
                one: "Ein Fensterlayout exportiert.",
                other: "%d Fensterlayouts exportiert."
            )
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func importLayouts(from url: URL) {
        do {
            let imported = try fileService.importSnapshots(from: url)
            guard !imported.isEmpty else {
                lastError = L10n.string("windows.layout.import.empty", "Die Datei enthält keine Fensterlayouts.")
                return
            }

            let importedSnapshots = deduplicatedImportedSnapshots(imported)
            snapshots.append(contentsOf: importedSnapshots)
            selectedSnapshotID = importedSnapshots.first?.id ?? selectedSnapshotID
            persist()
            lastMessage = L10n.plural(
                "windows.layout.imported",
                count: importedSnapshots.count,
                zero: "Keine Fensterlayouts importiert.",
                one: "Ein Fensterlayout importiert.",
                other: "%d Fensterlayouts importiert."
            )
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func deduplicatedImportedSnapshots(_ imported: [WindowLayoutSnapshot]) -> [WindowLayoutSnapshot] {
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
