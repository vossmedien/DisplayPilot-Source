import Foundation

extension InputSwitchStore {
    func exportRoutingProfiles(to url: URL) {
        do {
            try fileService.export(routingProfiles, to: url)
            lastMessage = L10n.format("input.profile.exported", "%d Input-Profile exportiert.", routingProfiles.count)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func importRoutingProfiles(from url: URL) {
        do {
            let imported = try fileService.importProfiles(from: url)
            guard !imported.isEmpty else {
                lastError = L10n.string("input.profile.import.empty", "Die Datei enthält keine Input-Profile.")
                return
            }

            let importedProfiles = deduplicatedImportedProfiles(imported)
            routingProfiles.append(contentsOf: importedProfiles)
            saveRoutingProfiles()
            lastMessage = L10n.format("input.profile.imported", "%d Input-Profile importiert.", importedProfiles.count)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func deduplicatedImportedProfiles(_ imported: [InputRoutingProfile]) -> [InputRoutingProfile] {
        var existingIDs = Set(routingProfiles.map(\.id))
        return imported.map { profile in
            var next = profile
            if existingIDs.contains(next.id) {
                next = InputRoutingProfile(
                    id: "profile-\(UUID().uuidString)",
                    name: L10n.format("input.profile.importedCopyName", "%@ Import", next.name),
                    systemImage: next.systemImage,
                    deviceKind: next.deviceKind,
                    sourceIDByDeviceID: next.sourceIDByDeviceID,
                    isProtected: false
                )
            }
            next.name = normalizedProfileName(next.name)
            if next.systemImage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                next.systemImage = next.deviceKind.defaultSymbolName
            }
            next.isProtected = false
            existingIDs.insert(next.id)
            return next
        }
    }
}
