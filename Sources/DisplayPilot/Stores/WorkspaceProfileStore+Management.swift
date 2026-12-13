import Foundation

extension WorkspaceProfileStore {
    @discardableResult
    func addProfile(kind: WorkspaceProfileDeviceKind = .computer) -> WorkspaceProfile {
        createProfile(
            kind: kind,
            name: nil,
            displayPresetID: DisplayPreset.extendedWorkspace.id,
            inputRouteProfileID: settingsStore.settings.input.routingProfiles.first?.id
        )
    }

    @discardableResult
    func createProfile(
        kind: WorkspaceProfileDeviceKind,
        name: String?,
        displayPresetID: String?,
        inputRouteProfileID: String?,
        alwaysAwakeEnabled: Bool? = nil
    ) -> WorkspaceProfile {
        let profile = WorkspaceProfile(
            name: normalizedName(name ?? defaultName(for: kind)),
            systemImage: defaultSymbolName(for: kind),
            deviceKind: kind,
            displayPresetID: displayPresetID,
            inputRouteProfileID: inputRouteProfileID,
            alwaysAwakeEnabled: alwaysAwakeEnabled
        )
        profiles.append(profile)
        selectedProfileID = profile.id
        lastMessage = L10n.format("workspace.created", "%@ angelegt.", profile.name)
        lastError = nil
        persist()
        return profile
    }

    func duplicateSelectedProfile() {
        guard var profile = selectedProfile else {
            return
        }

        profile.id = UUID().uuidString
        profile.name = L10n.format("workspace.copyName", "%@ Kopie", profile.name)
        profile.isProtected = false
        profiles.append(profile)
        selectedProfileID = profile.id
        persist()
    }

    func removeSelectedProfile() {
        guard let selectedProfile,
              !selectedProfile.isProtected,
              profiles.count > 1
        else {
            return
        }

        profiles.removeAll { $0.id == selectedProfile.id }
        if activeProfileID == selectedProfile.id {
            activeProfileID = nil
        }
        selectedProfileID = profiles.first?.id
        persist()
    }

    func updateSelectedProfile(_ update: (inout WorkspaceProfile) -> Void) {
        guard let selectedID = selectedProfile?.id,
              let index = profiles.firstIndex(where: { $0.id == selectedID })
        else {
            return
        }

        update(&profiles[index])
        profiles[index].name = normalizedName(profiles[index].name)
        persist()
    }

    private func defaultName(for kind: WorkspaceProfileDeviceKind) -> String {
        switch kind {
        case .thisMac:
            return localDevice.name
        case .secondMac:
            return L10n.string("workspace.default.newSecondMac", "Neuer zweiter Mac")
        case .gamingPC:
            return L10n.string("workspace.default.newGamingPC", "Neuer Gaming-PC")
        case .computer:
            return L10n.string("workspace.default.newComputer", "Neuer Computer")
        case .console:
            return L10n.string("workspace.default.newConsole", "Neue Konsole")
        case .mediaDevice:
            return L10n.string("workspace.default.newMedia", "Neues Media Device")
        case .custom:
            return L10n.string("workspace.default.newCustom", "Neues Profil")
        }
    }

    private func defaultSymbolName(for kind: WorkspaceProfileDeviceKind) -> String {
        kind.defaultSymbolName
    }

    private func normalizedName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty
            ? L10n.string("workspace.unnamed", "Unbenanntes Profil")
            : trimmed
    }
}
