import Foundation

extension InputSwitchStore {
    @discardableResult
    func addRoutingProfile(
        kind: WorkspaceProfileDeviceKind = .custom,
        name: String? = nil
    ) -> InputRoutingProfile {
        let template = routingProfiles.last ?? primaryRoutingProfile
        let sourceIDs = kind == .custom
            ? template.sourceIDByDeviceID
            : InputRoutingProfile.defaultSourceIDs(kind: kind)
        let defaultName = kind == .custom
            ? L10n.string("input.profile.new", "Neues Profil")
            : kind.title
        let profile = InputRoutingProfile(
            id: "profile-\(UUID().uuidString)",
            name: normalizedProfileName(name ?? defaultName),
            systemImage: kind.defaultSymbolName,
            deviceKind: kind,
            sourceIDByDeviceID: sourceIDs,
            isProtected: false
        )
        routingProfiles.append(profile)
        saveRoutingProfiles()
        return profile
    }

    @discardableResult
    func addStandardDeviceProfiles() -> Int {
        let standardKinds: [WorkspaceProfileDeviceKind] = [.secondMac, .gamingPC, .console]
        var addedCount = 0

        for kind in standardKinds where !routingProfiles.contains(where: { $0.deviceKind == kind }) {
            _ = addRoutingProfile(kind: kind)
            addedCount += 1
        }

        if addedCount == 0 {
            lastMessage = L10n.string(
                "input.profile.standard.alreadyAdded",
                "Standard-Geräteprofile sind bereits vorhanden."
            )
        } else {
            lastMessage = L10n.format(
                "input.profile.standard.added",
                "%d Standard-Geräteprofil(e) hinzugefügt.",
                addedCount
            )
        }
        lastError = nil
        return addedCount
    }

    func removeRoutingProfile(_ profile: InputRoutingProfile) {
        guard !profile.isProtected, routingProfiles.count > 1 else {
            return
        }

        routingProfiles.removeAll { $0.id == profile.id }
        saveRoutingProfiles()
    }

    func setProfileName(_ name: String, for profile: InputRoutingProfile) {
        guard let index = routingProfiles.firstIndex(where: { $0.id == profile.id }) else {
            return
        }

        routingProfiles[index].name = normalizedProfileName(name)
        saveRoutingProfiles()
    }

    func setProfileSymbolName(_ symbolName: String, for profile: InputRoutingProfile) {
        guard let index = routingProfiles.firstIndex(where: { $0.id == profile.id }) else {
            return
        }

        routingProfiles[index].systemImage = symbolName
        saveRoutingProfiles()
    }

    func setProfileDeviceKind(_ deviceKind: WorkspaceProfileDeviceKind, for profile: InputRoutingProfile) {
        guard let index = routingProfiles.firstIndex(where: { $0.id == profile.id }) else {
            return
        }

        routingProfiles[index].deviceKind = deviceKind
        routingProfiles[index].systemImage = deviceKind.defaultSymbolName
        saveRoutingProfiles()
    }
}
