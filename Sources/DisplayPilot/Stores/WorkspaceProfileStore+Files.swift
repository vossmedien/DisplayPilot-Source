import Foundation

extension WorkspaceProfileStore {
    func exportProfiles(to url: URL) {
        do {
            try fileService.export(profiles, to: url)
            lastMessage = L10n.plural(
                "workspace.exported",
                count: profiles.count,
                zero: "Keine Profile exportiert.",
                one: "Ein Profil exportiert.",
                other: "%d Profile exportiert."
            )
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func importProfiles(from url: URL) {
        do {
            let imported = try fileService.importProfiles(from: url)
            guard !imported.isEmpty else {
                lastError = L10n.string("workspace.import.empty", "Die Datei enthält keine Profile.")
                return
            }

            let importedProfiles = deduplicatedImportedProfiles(imported)
            profiles.append(contentsOf: importedProfiles)
            selectedProfileID = importedProfiles.first?.id ?? selectedProfileID
            persist()
            lastMessage = L10n.plural(
                "workspace.imported",
                count: importedProfiles.count,
                zero: "Keine Profile importiert.",
                one: "Ein Profil importiert.",
                other: "%d Profile importiert."
            )
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func deduplicatedImportedProfiles(_ imported: [WorkspaceProfile]) -> [WorkspaceProfile] {
        var existingIDs = Set(profiles.map(\.id))
        return imported.map { profile in
            var next = profile
            if existingIDs.contains(next.id) {
                next.id = UUID().uuidString
            }
            next.isProtected = false
            existingIDs.insert(next.id)
            return next
        }
    }
}
